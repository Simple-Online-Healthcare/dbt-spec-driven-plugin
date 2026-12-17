# AGENTS.md — Mandatory Rules

> **Authority:** This is the highest-authority file in the repository. Every agent,
> skill, and sub-agent MUST obey these rules. They are **blocking**: if a change
> violates a rule below, do not proceed — fix it or stop and surface it to the user.
>
> - **AGENTS.md (this file)** = mandatory, blocking rules.
> - **`spec-driven` skill** = the workflow that orchestrates *how* work happens.
> - **Sub-agents** (`/agents`) = isolated steps that run within that workflow.
>
> Subjective quality (clarity, naming taste, performance polish) is **not** enforced
> here — that is the `peer-reviewer` sub-agent's job. This file is only the
> objective, checkable rules that block a merge.
>
> **Adopting this plugin?** Copy this file to the **root of your dbt repository** as
> `AGENTS.md` and edit **only the Project Profile block below** to match your team. The
> numbered rules reference the Profile by name, so they need no changes. This is the
> contribute-not-fork boundary: you own your Profile; the rules + skills + agents stay
> generic and update from upstream. The values shown are an example configuration.

---

## Project Profile (team-specific configuration)

> **⬇️ This block is the only part you edit.** Every numbered rule below references these
> values by name. Replace the example values with your team's.

| Parameter | Value (example) |
|-----------|-----------------|
| Layers (upstream → downstream) | `staging → intermediate → marts` |
| Layer prefixes | staging `stg_`, intermediate `int_`, marts (none) |
| Model naming pattern | `[brand]_[region]__[entity]` — brand/region/source codes in `dbt/README.md` |
| Surrogate-key macro | `dbt_utils.generate_surrogate_key` |
| Materialization defaults | staging `view`, intermediate `view`, marts `table` |
| Incremental runtime threshold | ~10 min |
| Reusable-logic location | `/macros` |
| Models location | `dbt/models/` (also where `<model>_issues.md` review ledgers are written) |
| Lint config | `dbt/.sqlfluff` (SQLFluff) |
| Base branch | `master` |
| Ticketing | Jira project `DATA`, via the `atlassian-jir2` MCP connector (`mcp_atlassian-jir2_jira_get` / `_post` / `_put`). Default assignee: the person or automation creating the ticket. Labels: one area label (`dbt-feature`, `dbt-change`, `dbt-bug`, `dbt-refactor`, `tests`, `ci-checks`, `architecture`, `ai-workflow`, `analysis`, `reporting`, `other`) and one decision label (`decision-free` / `needs-decision`); see `skills/create-ticket/references/jira.md` |
| CI system | dbt Cloud + Deep Hub; results surface as GitHub checks, polled via `gh` |
| dbt Cloud API | Base URL `https://cloud.getdbt.com` (see [regional endpoints](agents/dbt-cloud-parser.md)), account ID `<your-account-id>`, secret `dbt_cloud_token` |
| Data-diff tool | `audit_helper` (`compare_relations` / `compare_queries`) |
| Output-validation baseline | production/main relations (diffed with the data-diff tool) |
| CI build relations | `<ci_database>.DBT_CLOUD_PR_<ci_job_id>_<pr_number>[_<schema>].<model>` (exact name: `relation_name` in the CI run's manifest). CI job ID `<your-ci-job-id>`. Read the CI and prod relations with role `<ci-read-role>` on warehouse `<ci-warehouse>`. Trust them only while the PR is open and its CI run matches the PR head; dbt Cloud may drop them after the PR closes. |
| Hash validation (refactors) | `HASH(*)` + `BIT_XOR_AGG`; clone baseline; exclude columns listed as hash-exclude in the agreed plan |
| PR template | `.github/pull_request_template.md` |
| Context ledger | `docs/data-team-context.md` (durable glossary in the **dbt repo**, not this plugin). Read it before planning any change. |
| Downstream consumer repos | the BI/semantic-layer repo and any pipeline repo reading these models |
| Dashboards repo | Lightdash dashboards-as-code repo (example: `Simple-Online-Healthcare/lightdash-dashboards`). Its `AGENTS.md` holds the Lightdash rules; its models are generated from the semantic views (see `references/lightdash.md`) |
| Handoff location | `docs/model-context-handoffs/` |
| Max file size | ~1000 lines (structural review threshold) |
| ADR location | `architecture/decisions/` — index and governance rules in its README |

---

## 1. Layer architecture (blocking)

The layers and their order are defined in the Project Profile
(example: **staging → intermediate → marts**).

- Every model belongs to exactly one layer. Do not mix layer responsibilities.
- Dependency direction is fixed (generalize to your Profile's layer order):
  - **Staging** may reference **sources only** (`source()`).
  - **Intermediate** may reference **staging or intermediate** (`ref()`).
  - **Marts** may reference **intermediate** (and staging only if necessary).
- **Fail if:** a downstream layer is referenced by an upstream one, or any layer boundary
  is crossed in the wrong direction.

*Why: a one-directional graph keeps lineage predictable and prevents cycles.*

---

## 2. Naming (blocking)

- All identifiers use `snake_case`.
- Models follow the **model naming pattern** and **layer prefixes** in the Project Profile.
- Column conventions:
  - Booleans → `is_` / `has_` / `was_`
  - Timestamps → `*_at`
  - Event tables (one row per tracked or logged event) may use `*_tstamp` instead. The
    time the event happened is `event_tstamp`; collection and load times keep the
    source's own names (e.g. Snowplow `collector_tstamp`, `dvce_created_tstamp`,
    `load_tstamp`). Applies to new or changed event-table columns; existing event-time
    columns elsewhere (`occurred_at`, Snowplow `derived_tstamp`) are not renamed
    retrospectively.
  - Dates → `*_date`
  - Surrogate keys → `*_sk`
  - Foreign keys → match the parent key name

**Fail if:** naming does not follow the Project Profile's pattern/prefixes, or the column
conventions above.

---

## 3. References (blocking)

- Use `ref()` for models and `source()` for raw data.
- **Fail if:** any database or schema name is hardcoded.

*Why: hardcoded references break environment promotion and lineage resolution.*

---

## 4. Documentation & YAML (blocking)

Every model MUST have:
- A corresponding `.yml` file.
- A model description that explains **why the model exists** (its business purpose),
  not just what columns it has.
- Column-level descriptions that add meaning beyond restating the column name.
- Tests defined in YAML (see §5). Generic column tests (e.g. `unique`, `not_null`,
  `relationships`, `accepted_values`) sit with their column in `<model>.yml`.
- Unit tests, if any, in `<model>.unit_tests.yml` in the same directory, holding only
  `version: 2` and a `unit_tests:` block of tests for that model
  (e.g. `orders.sql` → `orders.unit_tests.yml`). No shared unit-test files.

**Fail if:** the YAML file is missing, the model or its columns lack descriptions,
no tests are defined, or a unit test is defined anywhere other than
`<model>.unit_tests.yml` for the model it tests.

---

## 5. Primary keys & required tests (blocking)

- Every **intermediate** and **mart** model MUST define a primary key.
  - If no natural key exists, use the surrogate-key macro named in the Project Profile.
- The primary key MUST have both a `unique` and a `not_null` test.
- All **sources** MUST define freshness tests.

**Exemption:** Models with `materialized: semantic_view` are exempt from PK tests.
They MUST instead have a singular queryability test validating the semantic view is
structurally valid (the query executes without error).

**Fail if:** an intermediate/mart model has no primary key, the primary key is not
tested with both `unique` and `not_null`, or a source lacks freshness configuration.

### 5a. Test strategy (blocking)

The full standard lives in the project's testing ADR (dbt-pipelines: ADR-016). Summary:

- **Test type.** Column contracts (PK, nulls, FK, enums) → YAML generic tests in
  `<model>.yml`. Transformation logic → dbt `unit_tests:` with fixtures, in
  `<model>.unit_tests.yml` (§4). Cross-row/cross-model
  invariants on real data → singular test at
  `tests/models/<layer>/<domain>/assert_<model>__<invariant>.sql` with a
  `-- <ticket-id>: <invariant in plain English>` header.
- **No tautological tests.** A test must be derived from the requirement or an upstream
  contract, not from the implementation. `not_null` on a `coalesce`d column,
  `accepted_values` copied from the model's own `case`, unit-test expectations generated
  by running the model — all rejected.
- **Structural tests** (PK unique/not_null, freshness) are mandatory but never count as
  coverage of a business requirement.
- **Falsification.** Every new or changed non-structural test must be seen to fail once
  against a broken input (unit fixture, model mutation, or injected violating row) before
  it is accepted. Mutate the model, inject a violating row, or for unit tests break the
  logic under test; confirm the failure, then revert. Record test, method and result in
  the PR body. A test that cannot be made to fail is tautological.
- **Tautology patterns** (also rejected): `unique` on a key the model generates itself
  (other than the structural PK test), a singular test that re-derives the model's logic,
  a `where:` filter that excludes the rows that could violate the rule.
- **Coverage floor.** Every intermediate/mart model with non-trivial logic has at least
  one non-structural test. Every requirement maps to a test or is listed as a Gap with a
  reason.
- **Severity.** `error` by default; `warn` requires `meta.warn_reason`.

**Fail if:** a test is tautological, a new non-structural test has no recorded
falsification, a logic-bearing model has only structural tests, or a requirement is
neither tested nor listed as a Gap.

### 5b. `event_time` config (blocking)

- Every new or changed model MUST set `config: event_time:` when its output has a column
  recording when the row came into being: the event or creation time (`created_at`,
  `ordered_at`, `event_tstamp`, `occurred_at`…). For aggregate tables, use the period
  column (`date`, `month`).
- **Never** use a column that changes when the row is edited or reloaded: `updated_at`,
  `last_login`, `_loaded_at`, `_sdc_received_at`, `_fivetran_synced` and similar. If an
  edit can move the value, a row changed in prod after the CI build falls outside the
  compared window on one side only and shows as added or deleted. The one exception is a
  column that only looks like an update column but is written once and never changed
  (e.g. `updated_at` on an append-only status log): keep it and say why in
  `event_time_exempt_reason`.
- **Exempt:** models with no such column (e.g. lookup or current-state dimensions): record
  the reason in the model YAML as `config: meta: event_time_exempt_reason:`. Semantic views
  and ephemeral models are out of scope and need no reason. Peer review judges whether a
  recorded reason holds.
- A changed model whose existing `event_time` uses an update or load column must be moved
  to the creation/event column in the same PR.

**Fail if:** a new or changed model has a suitable column but no `event_time` and no
`event_time_exempt_reason`; uses an update or load column as `event_time` without an
exempt reason; or names a column the model does not have.

*Why: dbt Cloud compare changes uses `event_time` to compare CI and prod over the same
time window only. Without it, the diff is dominated by rows that are newer on one side,
and real changes are hard to see.*

---

## 6. Staging rules (blocking)

Staging models are the clean interface to raw data. They MUST:
- Use `source()`.
- Be materialized as `view`.
- Maintain a 1:1 mapping to their source table.
- Select columns explicitly.

**Fail if:** a staging model contains business logic, joins across domains, or uses
`select *`.

Allowed in staging: renaming, type casting, deduplication, basic normalization.

---

## 7. Materializations (blocking)

Materialization defaults and the incremental runtime threshold are defined in the Project
Profile.

Incremental models are allowed **only** when:
- Data volume justifies it (beyond the Project Profile's runtime threshold), and
- The data is append-heavy or time-based, and
- A unique key is defined.

**Fail if:** an incremental model has no unique key, or incremental is used without
justification.

---

## 8. Reusable logic (blocking)

- Logic reused across models MUST be implemented as a macro in the reusable-logic location
  named in the Project Profile.
- Macros must be documented and perform a single responsibility.

**Fail if:** the same logic is duplicated across models instead of being a macro.

---

## 9. Pull request gate (blocking)

Before a PR can merge:
- All models build successfully.
- All tests pass.
- Documentation is complete (§4).
- SQL passes **SQLFluff** linting (config path in the Project Profile).
- Outputs are validated against the agreed plan's Done-when checks — Objective checks
  pass, and any Needs-human checks have explicit human sign-off.
- The CI build's diff against prod matches the PR's **Expected data impact**: every
  planned change is present, no must-not-change model changed, and every unexpected
  change has a verdict in the PR.

**Fail if:** any of the above is not met.

*CI (the Project Profile's CI system) is the safety net that confirms this, not the first
place outputs are checked.*

---

## 10. Inline comments for non-obvious logic (blocking)

SQL that is **intentional but not self-evident** MUST carry a brief inline comment
stating the intent — *why*, not a restatement of the syntax. At minimum, comment these
constructs whenever the choice is deliberate:

- **`UNION` vs `UNION ALL`** — why duplicates are (or are not) being removed.
- **`CASE` ordering / precedence** — when first-match-wins is load-bearing and reordering
  branches would change results.
- **Join type chosen to control rows** — `LEFT` / `INNER` / anti-join picked for a
  reason, and **NULL handling on join keys** (e.g. a key that can be NULL on one side).
- **Filters that encode a business rule** — a `WHERE`/`QUALIFY` clause that silently
  drops or includes rows for a non-obvious reason.
- **Window dedup** — e.g. `QUALIFY row_number() = 1`: the partition/order rationale.
- **`COALESCE` / NULL substitution** that changes downstream semantics.
- **Intentional fan-out** (one-to-many joins that deliberately multiply rows).

**Decision comments.** Where code is shaped by a decision made with the user (or accepted
unattended in scheduled mode), the comment names the ticket and the rejected option:
`-- DATA-123: <what was chosen>; not <alternative> because <reason>`. No date or branch:
`git blame` gives the date and the commit links to the PR. Only line-local decisions go
in code. Model-level decisions (grain, purpose) go in the model YAML `description`;
scope goes in the PR body.

**Fail if:** any construct above is present with deliberate-but-implicit intent and no
explanatory comment. (The `peer-reviewer` judges whether the comment is *meaningful* —
this rule only requires that one exists.)

*Why: these are the constructs that silently produce wrong results when a later editor
misreads the original intent.*

---

## 11. Explicitly forbidden

- Business logic in staging.
- Untested intermediate or mart models.
- Hardcoded database/schema references.
- Duplicated logic across models.
- Violating layer dependency direction (§1).
- Hand-written SQL that reimplements an available macro (§13) — e.g. a manual
  `UNION ALL` chain where `dbt_utils.union_relations` applies.

---

## 12. Semantic views (recommended, non-blocking)

- Semantic views MUST reference dbt models via `ref()`.
- Semantic views MUST include a top-level `COMMENT` explaining business purpose.
- All metrics MUST have a `COMMENT` explaining the business definition.
- Synonyms MUST be unique across the entire semantic model.
- Recommend VQRs for top 5 queries per domain.
- Recommend `SAMPLE_VALUES` + `IS_ENUM` for all categorical dimensions.
- All business logic MUST live in upstream mart columns (thin views).

---

## 13. Solution ladder (blocking)

Before writing SQL, stop at the **first rung that holds** and use it. Do not descend a
rung you have not ruled out. When a change adds more than a trivial amount of SQL, state
in the PR body which rung you landed on and why the ones above it did not apply.

1. **Does this need to exist?** If existing models already satisfy the request, skip it.
2. **Does an existing model already produce this?** `ref()` it.
3. **Does a repo macro already do this?** Reuse it from the reusable-logic location
   named in the Project Profile (§8).
4. **Does dbt or Jinja do this natively?** Use the built-in.
5. **Does an installed package do this?** Use the package macro. In particular:
   - unioning relations with differing columns → `dbt_utils.union_relations`
   - surrogate keys → `dbt_utils.generate_surrogate_key`
   - date spines → `dbt_utils.date_spine`
   - deduplication → `dbt_utils.deduplicate`
   Check `packages.yml` and `dbt_packages/` before concluding nothing exists.
6. **Only then:** write the minimum SQL that satisfies the requirement.

**Fail if:** SQL is written at a lower rung while a higher rung applied, or
the PR body does not say which rung was chosen when the change adds more than a
trivial amount of SQL.

**This rule never overrides a blocking rule above it.** Economising on SQL is not
licence to skip §4 documentation, §5 primary keys and tests, §10 intent comments, or
the §9 PR gate.

*Why: the most expensive code is code that did not need to be written. A hand-rolled
union is more lines to review and silently diverges from the package when a source
column changes.*

---

## 14. Architecture Decision Records (discovery mandatory; ADR PRs blocking)

- ADRs live in the location named in the Project Profile.
- Agents and contributors MUST consult the ADR index during discovery for any
  work that touches a domain with existing ADRs.
- Design decisions that contradict an accepted ADR MUST either:
  - Justify the deviation in the PR body, OR
  - Propose a new ADR that supersedes the existing one.
- ADRs are immutable once Accepted. To change a decision, write a new ADR
  with status `Accepted` and update the old one's status to
  `Superseded by ADR-NNN`.
- Feature-scoped decisions stay in decision comments and the PR body (§10). Only decisions that
  generalise across the project belong in the ADR registry.
- **An ADR ships in its own PR (blocking).** Because ADRs set rules for every later
  change, a human must read each one in full before it merges. The PR contains only
  ADR changes: the new ADR, the superseded ADR's status line, and the ADR index.
  Code, tests, CI and AGENTS.md changes that implement or depend on the ADR go in a
  later PR, opened after the ADR PR merges.
  - Agents may open an ADR PR but MUST NOT merge it, and MUST NOT mark an ADR
    `Accepted` without explicit human sign-off. Draft it as `Proposed`; the human
    who reads it sets `Accepted`.
  - **Fail if:** a PR adds or changes an ADR alongside any non-ADR file, or an ADR
    PR is merged without a human approval.
