# Reviewer Guide — AI-Generated PRs

How to review PRs produced by the "on the loop" autonomous workflow. The process is the
same as reviewing any PR, with a few additional artifacts to help you.

---

## What You'll See in an AI PR

AI-generated PRs include artifacts that human PRs typically don't:

| Artifact | Location | Purpose |
|----------|----------|---------|
| **Agreed plan** | PR body (also on the ticket) | Decisions with their answers, Done-when checks, schema change, expected data impact |
| **Decided unattended** | PR body, scheduled runs only | Recommendations the agent accepted with no human asked. Read these first |
| **Decision comments** | `-- <ticket-id>:` next to the code they explain | Why a line is the way it is, and what was rejected |
| **Validation summary** | PR body | Data correctness evidence from `output-validator` |
| **CI data compare** | PR body | The CI build diffed against prod by `ci-interpreter`, sorted against the expected data impact, with a verdict on each unexpected change |
| **Issues log** (`_issues.md`) | `dbt/models/<folder>/`; plugin-only: nearest changed-path `_issues.md`, or skip if there is no models tree | Unimplemented peer-review suggestions and unacted-on Introduced architecture findings (not Context) |
| **Verbose commit messages** | Git log | Reference ticket ID |

---

## What to Check

### 1. Does it match the plan?

Read the agreed plan in the PR body. Every decision should be reflected in the code and
every Done-when check should have a result. In scheduled runs, check each **Decided
unattended** item is one you'd have chosen; if not, reject with the answer you want.

### 2. Do tests pass?

- CI checks should be green.
- The validation summary in the PR body confirms data correctness — and says which
  criteria were checked against data versus by reading the SQL.
- The CI data compare shows the expected data impact landed: no planned change missing,
  no must-not-change model changed, and a verdict on every unexpected change.
- If CI is red, do not approve — even if the code looks fine.

### 3. AGENTS.md compliance?

Spot-check against the blocking rules:
- Layer architecture respected (§1)?
- Naming conventions followed (§2)?
- No hardcoded references (§3)?
- Documentation present (§4)?
- Primary key tests exist (§5)?
- `event_time` set to a creation/event column, or an exempt reason that holds (§5b)?
- Non-obvious logic commented (§10)?

You don't need to verify every rule — the agent and peer-reviewer sub-agent already
checked. But confirm the high-signal ones.

### 4. Is the logic correct?

- Does the SQL do what the plan says?
- Are joins correct (type, keys, NULL handling)?
- Are filters dropping the right rows?
- Is the grain correct (no unintended fan-out or dedup)?

### 5. Is it safe to merge?

- No unintended changes to existing models.
- No accidental breaking changes to downstream consumers.
- No sensitive data exposed.

---

## When to Approve

All of these must be true:

- [ ] CI checks pass (green).
- [ ] The plan's decisions and Done-when checks are satisfied.
- [ ] Data validation is clean.
- [ ] The CI data compare matches the expected data impact.
- [ ] Code is correct and safe.
- [ ] No AGENTS.md violations visible.

If all true → **Approve and merge.**

---

## When to Reject

Reject if **any** of these apply:

| Reason | How to communicate |
|--------|-------------------|
| Logic error (wrong join, bad filter, incorrect grain) | Comment on the specific line with what's wrong and what's expected |
| Plan not met, or a wrong unattended decision | Quote the decision or check: "Decided unattended: account creation is the wrong definition, use first order" |
| AGENTS.md violation | Reference the section: "Violates §2 naming — should be `is_active` not `active_flag`" |
| Test failure | "CI is red: [test name] fails. Fix before re-review." |
| Safety concern | Explain the risk: "This LEFT JOIN could expose NULL patient_ids downstream" |
| Unclear intent | "I can't tell why this CASE ordering matters. Needs a comment (§10)." |

### How rejection works

1. You add review comments explaining what's wrong.
2. Transition the ticket back to "AI Executing" (or let automation do it).
3. The agent reads your comments and attempts a fix (up to 2 re-attempts).
4. If still wrong after 2 re-attempts → ticket moves to "In Progress" for manual human
   execution. You or a teammate takes over.

**Be specific in rejection comments.** "This is wrong" doesn't help the agent. "The join
on `order_id` should be `patient_id` because the grain of this model is per-patient" does.

---

## How AI PRs Differ from Human PRs

| Aspect | Human PR | AI PR |
|--------|----------|-------|
| Commit messages | Varies | Always references the ticket ID |
| Plan | Sometimes in the ticket | Always in the PR body; no spec files in the repo |
| Validation result | Rarely | Always — summarised in the PR body (the report itself isn't committed) |
| Issues log | No | Yes — documents things the peer-reviewer flagged but didn't fix |
| Code style | Personal style | Consistent with AGENTS.md + SQLFluff |
| PR body | Varies | Structured: summary, agreed plan, validation status |

---

## Review SLA

**Target: 24 hours from PR opened.**

If no review within 24h, the PR is at risk of blocking other work. If you can't review in
time, flag it in the team channel so someone else picks it up.

---

## Tips

- **Read the validation result in the PR body first.** If the data is provably correct (objective
  checks all pass), your review can focus on code quality and safety rather than
  correctness.
- **Check `_issues.md`** — this contains things the peer-reviewer flagged as suggestions
  or low-priority items. If any concern you, raise them in your review.
- **Don't over-review.** The agent already ran through AGENTS.md compliance, SQLFluff, and
  a peer-review sub-agent. Your job is the human judgment layer: "Is this actually right
  and safe?" — not re-running every mechanical check.
- **Architecture section is advisory.** It flags only what this PR introduced
  (duplicate, unused helper, wrong layer/repo, extra abstraction, missing impact).
  **Context** rows are pre-existing debt — do not reject the PR for those unless the
  change made them worse. Only unacted-on **Introduced** items are logged to
  `_issues.md`; raise a Context item in your review if you want it followed up.
- **Feedback loops matter.** If you notice a pattern in agent mistakes, raise it so we can
  adjust the workflow or rules. This process improves with feedback.
