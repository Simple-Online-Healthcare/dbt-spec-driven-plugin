# Ticket templates

One skeleton for every ticket. Only **Done when** and the **Standards** checklist change
by type. Rules are named, not numbered, because section numbers differ between repos.
Cite the number from the `AGENTS.md` you actually read.

---

## Skeleton

```
Summary
  2–3 plain sentences for a human: what's wrong or wanted, and why it matters.

Classification
  Area: <label>   Decisions: None | <n> open   Repo: <repo>
  Epic: <key | none>   Links: <type key, …>   Source: <conversation | _issues.md path + heading | CI run URL>

Context
  Evidence the agent can re-check:
  - code: <path>:<line>, verified at <base branch> commit <sha> (one commit per repo)
  - data: <number>, from <query or relation>, run <date>
  - for a bug: the query that shows it, and its result now
  - if the source's own claim turned out wrong: what is actually true

Scope
  In:  <files, models, surfaces>
  Out: <named exclusions, with the ticket that covers them if there is one>

Approach
  What to change, as precisely as is already known. For features and changes: schema
  (columns, types, grain, PK), the existing model or macro it extends, event_time.
  Stated assumptions: facts not verified whose answer wouldn't change what gets built.
  Anything still open goes under Decisions, not here.

Done when
  Type-specific checks (below), each marked Objective or Needs-human.
  If any check is Needs-human, add: "Scheduled runs stop before Ship for sign-off."

Expected data impact
  Changes:         <columns / row counts, and the direction of change>
  Must not change: <models>
  Or: "None: no data change." (Mirrors the PR template; ci-interpreter checks the CI
  compare against it.)

Standards
  The rules and ADRs that apply, from the checklist for the type, each with how Done
  when meets it. Example:
  - AGENTS.md §5 Primary keys: review_id keeps unique + not_null.

Decisions
  None: <one sentence saying what settles every choice: precedent, ADR, recorded answer>.
  — or —
  Resolved:
  - <question>: <answer> (<who>, <date>)
  Open:
  - Decision: <what is being chosen, one line>
    Why it matters: <what changes downstream>
    Evidence: <file, model or query, with numbers>
    Options: <2–4, each with its consequence>
    Recommendation: <one, and why>   (leave out only if there's no evidence to base one on)
    Owner: <who decides, if not the data team>
  - Open: <decision>, decided on <key>   (a decision shared with another ticket)
```

---

## Done when, by type

Every dbt type (`dbt-*`, `tests`) also gets: the CI job (Profile **CI job ID**) builds
and tests the changed models and their children, the structural gates on changed `.sql`
pass, and lint is clean on changed files (Objective).

### dbt-bug

- The failing query from Context returns the correct result, stated as a number
  (Objective).
- Regression guard: the behaviours that must not change, each with its baseline value
  and where the baseline came from (Objective).
- **Behavioural test: yes / no**, with the reason from the testing ADR's importance
  rule (core object, high fan-out, or bug-prone logic). If yes, the test fails on the
  pre-fix code and passes after; the falsification goes in the PR body. If no, say why
  structural tests are enough.
- Any `_issues.md` entry this fixes is removed.

### dbt-change

- Who decided the new rule, and when. If this is missing, the ticket is
  `needs-decision`.
- Before and after on each changed field: direction and expected size, with the query
  (Objective once the size is stated; Needs-human if only the direction is known).
- Downstream consumers checked: semantic views that `ref()` the model, exposures, Looker
  or Lightdash fields, and reverse-ETL attributes (Braze, Census). List the ones found.
- Must-not-change models listed.
- Behavioural test on the changed logic, per the testing ADR's importance rule, with
  falsification.

### dbt-feature

- Schema: columns, types, grain, PK.
- PK `unique` + `not_null`, and freshness on any new source (Objective).
- Behavioural tests on the important fields, per the testing ADR, with falsification.
- `event_time` set to the creation or event column, or an exemption reason recorded.
- Semantic view explicitly in or out of scope.
- Consumers outside dbt, if the model feeds one: a reverse-ETL sync (Census, Braze) or
  a BI field. Any manual mapping step is a Needs-human check, naming who does it.
- A new business definition ("lapsed", "within SLA") names its owner and their answer.
- Needs-human checks listed by name (e.g. "numbers agree with the finance report"),
  never implied.

### dbt-refactor

- `audit_helper` compare of the CI relation against prod, keyed on the PK: 0 differing
  rows (Objective). Name the `event_time` window if the model has one (full relation if
  not), and any hash-exclude columns, with why.
- YAML-, comment- or docs-only changes skip the compare: instead, a grep or `dbt ls`
  check shows the edit landed, and the same tests run and pass as on the base branch.
- Structural tests unchanged and passing.
- Any `_issues.md` entry this fixes is removed; drop the heading if the section empties.

### tests

- The model and field, and why it is important under the testing ADR (core object, high
  fan-out, bug-prone logic).
- Test type from the test-strategy table: YAML generic test, unit test in
  `<model>.unit_tests.yml`, or singular test, with its path.
- Falsification method (unit fixture, mutation, or injected violating row) and the
  observed failure, recorded in the PR body.
- Tautology patterns ruled out: `not_null` on a `coalesce`d column, `accepted_values`
  copied from the model's own `case`, expectations generated by running the model.
- Expected data impact: None.

### ci-checks

- The rule enforced, citing the `AGENTS.md` section or ADR.
- One case that must fail and one that must pass, each named (a fixture or a real past
  PR).
- Mode: blocking or advisory, and how it is switched (e.g. a `*_MODE` env var).
- Scope: which models it checks (`.sql` changed, touched, or all), matching the existing
  checks.
- If it enforces a new ADR, the ADR ticket blocks this one.

### architecture

- An ADR drafted as `Proposed`, in a PR that contains only ADR files and the ADR index.
- It states the principle. Specific tables, columns and metrics stay in the implementing
  tickets (most ADR indexes say so).
- The ADR number is taken when the PR opens (the next one in the index), not fixed in
  the ticket title, because another ADR PR may claim it first.
- A human reads it, sets `Accepted` and merges. An agent never does (Needs-human).
- The tickets that implement it are linked as blocked by this one.
- Always `needs-decision`.

### ai-workflow

- The behaviour to change, and its evidence: the prompt, session or ticket where it went
  wrong, or, for rules that have drifted, the two texts that disagree (each at its
  commit).
- How it is verified (Objective):
  - a dry run of the skill, agent or automation on two named cases, one that should
    change behaviour and one that shouldn't; or
  - `verify-this` for a CLI or UI claim; or
  - for a file nothing executes (a template such as `AGENTS.example.md`), a diff against
    the text it mirrors, listing every intended difference;

  plus, in every case, a grep showing the old wording is gone.
- Files: skill, reference, agent or automation prompt, by path.
- A `docs/field-feedback.md` entry, if the repo keeps one.
- A live automation's prompt is changed only after its diff has been shown to a human
  (Needs-human).

### analysis

- The question, and the decision it supports.
- The definitions of record it uses, from the domain context file. Don't redefine them.
- Output: the evidence pack and report, and where they are published.
- Done means the analysis workflow's Verify step passes (Objective). The findings'
  usefulness is Needs-human.

### reporting

- Repo and files (LookML views, explores, dashboards).
- A reconciliation of the dashboard or explore numbers against the dbt model or semantic
  view, for a named period (Objective).
- Visual layout and labelling (Needs-human).
- The dbt ticket it depends on, linked as blocking.

### other

- The same skeleton. Every Done-when check must still be checkable by someone who
  wasn't in the conversation.

---

## Standards checklist, by type

Name the ones that apply in **Standards**. Skip the rest silently.

| Type | Check |
|------|-------|
| All dbt types | Layer architecture; naming; references (`ref`/`source`); documentation & YAML (one `<model>.yml`, a "why" description); the PR gate; inline comments for non-obvious logic; ADRs in the domain. |
| dbt-feature, dbt-change | Primary keys & required tests; test strategy (testing ADR); `event_time`; materializations (incremental needs a justification); reusable logic (macros); semantic views referencing the model; exposures and reverse-ETL syncs reading the model. |
| dbt-bug | Test strategy (behavioural test yes/no); inline comments (the fix carries a ticket-ID comment). |
| dbt-refactor | Staging rules if the model is staging; explicit column selection; inline comments kept. |
| tests | Test strategy: test type, falsification, tautology, severity (`warn` needs `meta.warn_reason`); unit tests live in `<model>.unit_tests.yml`. |
| ci-checks | The rule's source (`AGENTS.md` or ADR); the existing checks in `.github/ci-checks/` and their blocking scope. |
| architecture | The ADR index's governance rules; the ADR-in-its-own-PR rule; the ADRs it supersedes. |
| ai-workflow | The rules the files encode, read from the repo that owns them (the dbt repo's `AGENTS.md` and ADRs for this plugin); the plugin's file conventions, read from its existing skills and agents (skill frontmatter, `references/`, agents with no frontmatter); the `spec-driven` gates it must not weaken. |
| analysis | The analysis plugin's `AGENTS.md` (definitions of record, evidence packs). |
| reporting | The BI repo's `AGENTS.md` and ADRs (e.g. a semantic-view-first rule and its opt-outs); the dbt semantic-view ADRs if it reads from a semantic view; PII masking. |
