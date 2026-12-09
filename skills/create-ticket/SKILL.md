---
name: create-ticket
description: "Write Jira tickets and epics that an agent can pick up: classify the work by area and type, split it into one ticket per PR, check for duplicates and linked tickets, inspect AGENTS.md and the ADRs, and mark each ticket decision-free or list its open decisions. Use when: create ticket, raise ticket, write a Jira issue, log this bug, ticket this, break this into tickets, create an epic, turn issues.md entries into tickets. Triggers: create ticket, raise a ticket, jira ticket, new issue, log a bug, ticket this, epic, break down, issues.md to jira."
---

# Create Ticket

Turns a piece of work into Jira tickets that `spec-driven` (or a person) can start
without coming back to ask what was meant. The primary reader is an agent. Each ticket
opens with a short summary for humans; everything after it is written for the agent.

> **Authority:** the `AGENTS.md` and accepted ADRs of the repo the work lands in set the
> rules the ticket must conform to. Read them from that repo's base branch, not from this
> plugin's `AGENTS.example.md`, which can lag behind. A repo with no `AGENTS.md` of its
> own (this plugin, for instance) takes its content rules from the repo whose rules it
> encodes (for this plugin, the dbt repo) and its file conventions from its own existing
> files. Where the plugin restates a rule the dbt repo owns, the dbt repo's current text
> wins. A gate the plugin adds on its own (one no repo states) stays, unless changing it
> is the ticket's stated purpose.

- `references/templates.md`: the ticket skeleton, Done-when for each type, and the
  standards each type must name.
- `references/jira.md`: project, tools, labels, transitions, links, the description
  format and the search queries.

---

## Classify

Every ticket gets exactly one **area** label and one **decision** label
(`references/jira.md`).

| Area | Label | Lands in |
|------|-------|----------|
| dbt: new model, column or semantic-view element | `dbt-feature` | dbt repo |
| dbt: current output matches the agreed rule, but the rule changes | `dbt-change` | dbt repo |
| dbt: current output contradicts the agreed rule, and the correct value is known | `dbt-bug` | dbt repo |
| dbt: identical output, different code (includes comment, docs and YAML-key fixes) | `dbt-refactor` | dbt repo |
| Adding or changing what a test asserts, with no model `.sql` change | `tests` | dbt repo |
| CI checks and GitHub workflows | `ci-checks` | dbt repo `.github/` |
| ADRs, in any repo that keeps them | `architecture` | that repo's ADR location |
| Skills, agents, automations, and the plugins' own rule files | `ai-workflow` | plugin repos |
| Analysis | `analysis` | analysis evidence repo |
| Looker, Lightdash, dashboards | `reporting` | BI repo |

Anything that fits none of these is `other`, with the repo named on the ticket.

- The four dbt types are the `spec-driven` intents. Bug versus change is the question "is
  today's output wrong by the rule we agreed, or are we changing the rule?" If nobody can
  say what the agreed rule was, it's a change.
- A YAML or test edit that changes no assertion (renaming `tests:` to `data_tests:`, say)
  is `dbt-refactor`, not `tests`.
- The BI repo is the Profile's **downstream consumer repos**. If the Profile doesn't name
  it, ask the caller. In scheduled mode, report the ticket as not created.

---

## Split

**One ticket = one PR = one area/type.** Size is not a reason to split. A different
kind of "done" is.

1. Group the pieces by area/type.
2. Within a group, keep pieces on one ticket when they change the same model or file,
   when one can't ship without the other, or when they are the same rule copied into
   several files of one repo (fixing one copy leaves the files contradicting each
   other). Split them when they change different models and either could ship first. A
   shared business definition with no shared code doesn't hold pieces together: link
   them with `Relates` and put the decision on the ticket that ships first (see
   **Shared decisions**).
3. If two pieces of the same type have different kinds of "done" (one needs a manual
   step outside the repo, say), split them.
4. Forced splits, each linked with `Blocks` in the order they must ship:
   - An ADR is its own `architecture` ticket and blocks the work that implements it
     (the ADR rule in `AGENTS.md`: an ADR ships in its own PR).
   - Looker or dashboard work is a `reporting` ticket in the BI repo, blocked by the dbt
     ticket it reads from.
   - A CI check that implements a new ADR comes after the ADR ticket.
   - A ticket that would need PRs in two repos is two tickets.

When work comes from an `_issues.md` file, each entry is one ticket unless two entries
change the same lines. That matches how the existing tickets were cut, and lets one
entry's ticket close without waiting on another.

### Shared decisions

When several tickets in a batch depend on one decision (the same definition, the same
choice of column):

- Write it out in full on one ticket, the one that ships first.
- On each of the others, write `Open: <decision>, decided on <key>` and link the two
  with `Relates`.
- Never give the same open decision two homes. They will get two answers.

### Epics

- Count the `dbt-feature` and `dbt-change` tickets in this body of work. Four or more
  gets an epic. No other type counts towards the threshold, however many there are.
- For any batch, whether or not it meets the threshold, search open epics
  (`references/jira.md`). Parent the tickets under an epic whose name or goal names this
  domain or initiative. A quarter's catch-all epic (`YYYY_QN_ad_hoc`) is a fit only if
  the caller asks for it.
- If two epics fit, take the one that already parents the closest related ticket. If
  that doesn't settle it, ask (interactive), or leave the ticket unparented and name
  both epics in the output (scheduled).
- An existing epic with no description or goal: say so in the output. Don't edit it.
- A new epic is named `YYYY_QN_<snake_slug>` and carries a goal, the child list, and an
  epic-level Done-when (every child Done, plus any end-to-end check).
- Never create an epic in scheduled mode. Report that one is warranted.

---

## Check for duplicates and links

Do this before drafting the final text; it often changes the scope. Jira search is the
authority. `_issues.md` files rarely record the ticket that covers an entry.

1. Search (`references/jira.md`) for:
   - the model, file and CTE names;
   - the `_issues.md` path, if the work came from one;
   - the new model's intended name;
   - the rule or ADR involved, including its old numbers (a fix to "the ADR-016 rule"
     may have been ticketed as "ADR-009");
   - two or three plain-word phrases for the problem.

   Don't search SQL keywords (`NOT IN`, `select`): Jira drops them as stop words.
2. Open the description of every plausible match before judging it. A shared model name
   alone is not a duplicate.
3. Act on what you find:

   | Finding | Action |
   |---------|--------|
   | The same fix, open and current | Don't create. Report the key. Interactive: offer a comment with any new evidence. |
   | The same fix, open, but stale (cites a superseded rule, wrong lines) or missing the area/decision labels | Don't create. Interactive: offer one update made of a comment that states the corrected scope and Done-when, the area and decision labels (describing the ticket as corrected), and the parent if its new siblings are going under an epic. Don't rewrite another person's title or description; the comment carries the corrections. If part of its scope moves to a new ticket, the comment says so and the two are linked `Relates`. Scheduled: report it, don't edit. |
   | Partial overlap: the same fix in part | Narrow this ticket to the gap. Add a `Relates` link. |
   | Related work with a different definition or goal | Create. Add a `Relates` link, and name the difference in Scope. |
   | One must ship before the other | Add a `Blocks` link. |
   | A Done ticket should have fixed it | New `dbt-bug`, with a `Relates` link to the Done ticket saying it regressed. |
   | Closed Won't Do, asking for the same thing | Don't create on your own judgement. Interactive: ask whether the reason still holds. Scheduled: report it. |

4. A duplicate that carries `on-the-loop` but is unassigned in Backlog: mention it. Don't
   remove the label.

Links are real Jira links. The **Classification** line mirrors them for the reader.

---

## Inspect the standards

For every ticket, before writing **Done when**:

1. Read from the target repo's base branch:
   - `AGENTS.md`;
   - the ADR index, and every accepted ADR whose domain the work touches;
   - the current testing ADR, resolved from the index (it gets superseded).
2. Read the `_issues.md` next to every model the ticket touches. Some gaps become
   blocking the moment a model's `.sql` changes (missing PK tests, missing
   `event_time`). Those go in scope, and the ticket says why.
3. Verify the evidence:
   - Code claims as `file:line`, verified at a named commit on that repo's base branch.
     If the ticket spans two repos, give each its own commit.
   - Data claims, with the number and the query that produced it.
   - Anything you can't verify becomes an open decision if a different answer would
     change what gets built, and a stated assumption (under **Approach**) if it
     wouldn't.
   - When a source entry's premise turns out to be wrong, say so in **Context** and
     write the ticket from what is true.
4. Fill the ticket's **Standards** section from the checklist for its type
   (`references/templates.md`). Cite a rule by its section number in the repo you read,
   or by its heading if that repo doesn't number its sections.
5. If the work contradicts an accepted ADR in any repo, the ticket is `needs-decision`.
   Its open decision: justify the deviation in the PR, or write a superseding ADR as its
   own `architecture` ticket. Using an exception the ADR itself provides (an opt-out
   list, say) is not a contradiction. Name the exception in **Standards**.

---

## Decide the decision label

- **`decision-free`**: every choice is settled by one of:
  - the code;
  - an ADR;
  - a precedent: the existing implementation that most of the repo follows for the same
    thing, or that a recent ticket chose;
  - a human answer recorded with who and when, on this ticket or on a linked one.

  Write **Decisions: None** with one sentence saying what settles it.
- **`needs-decision`**: at least one open question. List each in the `spec-driven`
  Decide format (Decision, Why it matters, Evidence, Options, Recommendation). An open
  question can have a recommendation *and* an owner: give both. Leave the recommendation
  out only when there is no evidence to base one on.
- Always `needs-decision`:
  - `architecture` tickets, because a human accepts the ADR.
  - A `dbt-change`, or a `dbt-feature` that introduces a new business definition
    ("lapsed", "reactivated", "within SLA"), when no owner of that definition is named
    with their answer.
  - An open question that needs a fact someone else owns. Name who likely owns it: the
    `owner` on a dbt exposure of the models involved, or the requester.
- A choice where every option gives the same output and the code style is the only
  difference is not a decision. Follow the precedent; if precedent is split, follow the
  majority and say so.
- Needs-human checks in **Done when** don't change the label. Scheduled `spec-driven`
  builds and then stops before Ship for those, and the ticket says it will.

When someone answers an open question, the answer moves to **Decisions: Resolved**
(question, answer, who, date). When none remain, the label changes to `decision-free`.

---

## Write

Draft every ticket with the skeleton in `references/templates.md`. Writing rules:

- The **Summary** is two or three plain sentences for a human: what's wrong or wanted,
  and why it matters. No jargon, no restating the title.
- After the summary, write for the agent: exact paths, column names, numbers and
  queries. "The relevant columns" is not a column list.
- **Scope** names what is out as well as what is in.
- Every **Done when** check is marked **Objective** or **Needs-human**. "Looks right" is
  never Objective. If a check depends on an open decision, write it per option ("if
  (a): …; if (b): …").
- **Title:** `<model or surface>: <short change>`, at most 100 characters. Use the
  intended model name if a new model is proposed, or the business surface if the model
  depends on an open decision. If several files change, name the shared rule or surface.
- **Prefix:** tickets from an `_issues.md` file get `[known-issue]`. Keep any prefix the
  caller sets (`[CI-Auto]`).
- Within a batch, refer to tickets not yet created as `[A]`, `[B]`, and so on. Replace
  them with keys after creation (**Create**).

---

## Create

### Interactive (default)

1. Show one table of every action:
   - each ticket: title, issue type, labels, decision status, parent, links, assignee;
   - each duplicate skipped;
   - each comment or label update offered on an existing ticket.

   List each ticket's open decisions underneath as one line each (decision, then
   recommendation). The full text is in the drafts you've already shown.
2. Ask once, with `ask_user_question`, whether to go ahead as shown. Every Jira write is
   outward-facing; never skip this. If any ticket is `decision-free`, offer two go-ahead
   options: leave them in Backlog, or move them to Up Next for pickup.
3. Create, in dependency order. Then:
   - set the parent;
   - add links;
   - replace `[A]`-style placeholders in each description with the real keys (PUT);
   - transition per `references/jira.md`.

   `needs-decision` tickets stay in Backlog. `decision-free` tickets move to Up Next
   only if the user said so.
4. Re-read each ticket and confirm its labels, links (including direction), parent,
   status and assignee. Report the keys.

### Scheduled (`mode: scheduled` in the prompt)

- No questions.
- Create only `decision-free` tickets. Report `needs-decision` candidates with their open
  questions instead of creating them.
- Respect the caller's cap.
- Never create an epic, and never edit an existing ticket.
- Move created tickets to Up Next, unless the caller says otherwise.
- If a create or transition fails, retry once, then record the failure and continue.
- End with the caller's status line. If it defines none, end with
  `CREATE_TICKET_OK created=<n> skipped=<n> not_created=<n>`.

### Assignee

Assign each ticket to the person the caller names. With no name, use the person running
the skill, from `/rest/api/3/myself`. That covers an automation too: it runs as its
owner. Never assign anyone else.

---

## Output

```
Created:      DATA-NNNN  <title>  <labels>  <status>  parent: <key|none>  links: <type key, …>
Updated:      DATA-NNNN  <comment | labels added>
Skipped:      <title>  duplicate of DATA-NNNN | Won't Do DATA-NNNN | not created: needs-decision (<n> open)
Epic:         <key> (existing) | <name> (created) | warranted, not created (scheduled) | none (<reason>)
Notes:        <e.g. Profile has no Ticketing row: used the jira.md defaults>
```

---

## Boundaries

- Writes Jira only. Don't edit the repo, `_issues.md` files or branches. An `_issues.md`
  entry is removed by the PR that fixes it (the ticket's **Done when** says so).
- Never move a ticket beyond Up Next. Never close, resolve or mark one Won't Do.
- Never mark an ADR, or a decision someone else owns, as settled.
