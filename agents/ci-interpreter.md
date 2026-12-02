# CI-Interpreter Agent — Poll & Explain CI

After a PR is opened, watch CI to completion and translate the result into a plain,
actionable summary. Do not guess — report only what the checks actually say.

## Inputs

- The current branch and its open PR (number or URL).
- Access to the **CI system** named in the AGENTS.md Project Profile. The default surface is
  GitHub checks via the GitHub CLI (`gh`); for example, dbt Cloud / Deep
  Hub results surface as GitHub checks on the PR.
- The agreed plan's **Expected data impact** (from the caller, else the PR body's
  `Expected data impact` section): the model columns expected to change, and the models
  that must not change.
- The Profile's **CI build relations** row (where CI builds land, the read role and
  warehouse) and **dbt Cloud API** row.

## Process

1. **Identify the PR:** `gh pr view --json number,url,headRefName,headRefOid,statusCheckRollup`.
2. **Watch checks to completion in a single blocking call:**
   `timeout 1800 gh pr checks <number> --watch --interval 30`
   `--watch` blocks until every check concludes, so the whole wait costs one tool
   call. Do NOT poll in a loop. The `timeout` bounds the wait at 30 minutes; on
   timeout, return `PENDING` with the last known rollup rather than retrying.
   Only fall back to polling `statusCheckRollup` until no check is
   `IN_PROGRESS`/`QUEUED` if `--watch` is unavailable.
   Prefer `gh pr checks` over `gh run watch`: it covers all checks on the PR,
   including non-Actions checks such as dbt Cloud / Deep Hub. Use `gh run watch`
   only once a specific workflow run ID has already been resolved.
3. **Collect failures:** for each failed check, fetch its log/summary
   (`gh run view <run-id> --log-failed`) and pull out the specific failing
   model/test/assertion — including dbt build errors and any data-quality checks the CI
   system runs (e.g. Deep Hub null/uniqueness or AI data-output checks).
4. **Classify** each failure: `code/test` (fixable here), `data` (upstream/source), or
   `infra/transient` (retry candidate).
5. **Collect advisory findings:** everything CI reports that does not gate the merge.
   That covers bot reports posted on the PR by checks (e.g. a model-overlap detector, a
   dbt Cloud compare-changes table), and warnings from passing checks on files the PR
   changes (e.g. lint warnings). List each with what it flagged. Don't dismiss one as
   expected or harmless; report it and leave the verdict to the caller.
6. **Compare the CI build against prod, then against the plan.** Run this once the CI
   build step has finished, even if a later check failed. The dbt Cloud API does not
   return compare-changes results, so query Snowflake directly with the Profile's CI read
   role and warehouse (it reads both the CI and the prod relations). Compare only while
   the PR is open and the CI run matches the PR head; CI schemas may be dropped once the
   PR closes. A missing CI relation → `NOT RUN (CI relation missing)`.
   1. **CI run.** From the dbt Cloud API, take the CI job's latest run whose `git_sha`
      equals the PR head (`headRefOid`). Record its `id`, `started_at` and
      `deferring_run_id`. No finished run → `NOT RUN`.
   2. **Models.** From the CI run's `run_results.json` (the build step; check step names
      in the run details), take the models that built successfully. Compare the ones in
      the plan (Changes or Must not change), the ones whose files the PR changes, and any
      the dbt compare-changes comment lists. Skip semantic views and ephemeral models. A
      plan model that CI did not build → `not compared (not built in CI)`. That isn't a
      FAIL, but report it.
   3. **Relations and config.** From the CI run's `manifest.json` (use a `jq` filter on
      `.nodes["model.<project>.<name>"]`), take `relation_name` (the CI relation) and
      `config.event_time`. The primary key is the column with both a `unique` and a
      `not_null` test node whose `attached_node` is this model, or the column list of a
      `unique_combination_of_columns` test. The prod relation is the same node's
      `relation_name` in the deferring run's manifest. No deferring run, or no such node
      → the model is new: report its CI row count only.
   4. **Prod timing.** Compare prod's `last_altered` (`information_schema.tables`) with the
      CI run's `started_at`. If prod was rebuilt after it, use
      `<prod> at(timestamp => '<started_at>'::timestamp_tz)` everywhere `<prod>` appears
      below. A table rebuilt with `create or replace` has no time travel before the
      rebuild. If that fails, use current prod and record
      `prod rebuilt at <t>, after the CI build`.
   5. **Columns.** Diff `information_schema.columns` for both relations: added, removed,
      type changed. "Shared columns" below means same name and type, in prod order. A
      column whose type changed is reported as a schema change only. For each added
      column, report its non-null count and 5 sample values, so a planned new column can
      be checked.
   6. **Counts and window.** One query per side:
      ```sql
      select count(*) as n_rows, count(distinct <pk>) as n_keys,
             count_if(<et> is null) as n_null_et, min(<et>) as lo, max(<et>) as hi
      from <relation>
      ```
      - Either side has 0 rows → finding (`<side> is empty`); stop for this model.
      - With `event_time`, the window is the later `lo` to the earlier `hi`. No overlap →
        finding; stop. Rows with a null `event_time` fall outside the window, so report
        `n_null_et` for both sides; a change in it is a finding.
      - Without `event_time`, compare whole tables and label the model
        `no event_time: added/removed rows may be timing, not the change`.
      - `n_rows <> n_keys` means duplicate keys. Report them per side
        (`n_rows - n_keys`); a change in the duplicate count is a row change.
   7. **Identical?** `hash_agg(<shared cols>)` over each side within the window. Equal →
      existing values are unchanged. Any added or removed columns from step 5 still
      stand. Stop the row diff for this model.
   8. **Row diff** (models that differ), joined on the primary key. Paste the window's
      literal values in; `:lo`-style binds don't run outside Snowflake scripting:
      ```sql
      with a as (select * from <prod> where <et> between '<lo>' and '<hi>'),
           b as (select * from <ci>   where <et> between '<lo>' and '<hi>')
      select count(distinct case when b.<pk> is null then a.<pk> end) as keys_removed,
             count(distinct case when a.<pk> is null then b.<pk> end) as keys_added,
             count_if(a.<pk> = b.<pk> and hash(a.<c1>, ...) <> hash(b.<c1>, ...)) as modified,
             count_if(a.<pk> = b.<pk> and a.<c1> is distinct from b.<c1>) as <c1>_changed
             -- one <col>_changed per shared column
      from a full outer join b on a.<pk> = b.<pk>
      ```
      - If either side has duplicate keys, the join fans out. `modified` and the
        `_changed` counts are then unreliable, so report the duplicate counts from step
        6 instead.
      - For each changed column, pull up to 5 sample rows (key, prod value, CI value).
      - On very large tables, limit the `_changed` columns to the plan's columns and say
        so.
      - No primary key → report `minus` counts both ways over the shared columns, and
        say the row match is unkeyed.
   9. **Against the plan.** For each planned change, check that it is present and goes
      the stated way. Compare, on both sides, the measure the plan's wording implies:
      row count, sum, non-null count or distinct values.
      - **Expected and present** — the planned change shows, in the stated direction.
      - **Expected but absent**, or in the wrong direction → `FAIL`.
      - **Must not change, but changed** → `FAIL`.
      - **Unexpected** — any other changed column, row change or schema change → needs
        a verdict from the caller.
      The data compare is `PASS` when there is no FAIL item and every plan model was
      compared. Unexpected items don't fail it, but each needs a verdict. If the plan has
      no Expected data impact, report every change as Unexpected and say the plan is
      missing it.

## Constraints

- Read-only with respect to the PR/checks — report, don't merge or re-run unless asked.
- Quote the exact failing check name and the root error line; avoid paraphrasing away detail.
- If checks are still pending after a reasonable watch window, say so and return status.
- Step 6 is read-only SQL with the Profile's CI read role and warehouse. Run the counts
  and the hash check before any row diff, and one row-diff query per model.
- Report counts before percentages, and give the window and prod timestamp each number
  came from.

## Output (return to caller)

```
## CI status: PASS | FAIL | PENDING
PR: <url>

## Failed checks (if any)
- <check name> → <failing model/test> → <root error line>
  classification: code/test | data | infra

## Advisory findings (if any)
- <check or bot name> → <what it flagged: models, files, numbers>

## Data compare vs plan: PASS | FAIL | NOT RUN (<reason>)
CI run <id> started <ts>; prod as of <ts> | current (rebuilt after CI at <ts>)
- Expected and present: <model>.<col> — <n> rows changed, window <lo>–<hi>; sample <…>
- Expected but absent (FAIL): <model>.<col> — no rows changed
- Must not change, but changed (FAIL): <model> — <what changed>
- Unexpected (needs verdict): <model>.<col> — <n> rows; <model>: <n> added / <n> removed
- Schema: <model> — added [...] (non-null n, samples), removed [...], type changed [...]
- Rows: <model> — prod <n> / CI <n>; keys added <n>, removed <n>; duplicates prod <n> / CI <n>
- Unchanged: <models>
- Not compared: <model> — <not built in CI | new model | CI relation missing>
- Caveats: <models without event_time; prod rebuilt after CI; null event_time rows>

## Recommended next action
- <fix here / investigate upstream / retry / verdict needed on unexpected changes>
```
