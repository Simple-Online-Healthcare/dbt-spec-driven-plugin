# On-the-Loop Automation — Setup Guide

## Overview

The on-the-loop automation runs every weekday at 9am. It scans Jira for any
ticket in "Backlog", "Up Next" or "AI Executing", triages each one against
the eligibility criteria below, and runs the spec-driven workflow in scheduled
mode on the ones it can fix: it opens a PR and reports back on the ticket.

CI-failure tickets, created by the CI failure automation at 8am, are
processed first. At most 3 tickets are attempted per run.

## Prerequisites

The on-the-loop automation shares the same prerequisites as the CI failure
automation:

- **GitHub PAT** — stored as a Snowflake secret
- **Jira API token** — stored in workspace stage as an env file
- **dbt Cloud token** — stored in workspace stage as an env file

If you have already set up the CI failure automation, no additional secrets
are needed. See [`automations/ci-failure/set_up.md`](../ci-failure/set_up.md)
for detailed instructions on setting up these prerequisites.

## Registration

Once prerequisites are in place, register the automation:

```bash
bash automations/on-the-loop/register.sh
```

Or with a specific Snowflake connection:

```bash
bash automations/on-the-loop/register.sh -c my-connection
```

The script will:
1. Detect your Snowflake user
2. Show the configuration for confirmation
3. Update the existing `on_the_loop_responder` automation in place, or
   recreate it if it predates GitHub-fetched prompts or you pass `--recreate`
4. Resume it on a weekday 9am Europe/London schedule

## Changing what the automation does

The prompt is **not** stored in Snowflake. Each run clones this repo's default
branch and follows `automations/on-the-loop/on-the-loop-prompt.md`, with the
values from `config.env` filled in. To change the automation's behaviour,
open a PR against that file; it takes effect on the next run after merge,
with no re-registration.

Re-run `register.sh` only to change the schedule, the GitHub secret, or the
pre-run hook. The automation still runs as the person who registered it, so
only they can suspend, resume, or view its run history.

## Management

```bash
# Check the automation status
cortex automation describe on_the_loop_responder

# View recent run logs
cortex automation logs on_the_loop_responder

# Temporarily suspend
cortex automation suspend on_the_loop_responder

# Resume
cortex automation resume on_the_loop_responder

# Remove entirely
cortex automation drop on_the_loop_responder
```

## How it works

```
CI Failure Check (8am daily)
  └─ Checks the latest run of each scheduled job; if it failed, creates a
     Jira bug labelled ci-failure + <code_test|data|infra> + <schedule>

On-the-Loop (9am weekdays)
  └─ Pass 1: ci-failure tickets in Backlog / Up Next / AI Executing
  └─ Pass 2: every other ticket in those statuses
  └─ Triages each candidate (skips anything that isn't eligible)
  └─ For each eligible ticket (max 3 per run):
      ├─ Adds the on-the-loop label, transitions to "AI Executing"
      ├─ Runs spec-driven workflow (mode: scheduled)
      ├─ On success: comments PR link, transitions to "In Review"
      └─ On hard-stop: comments failure summary, swaps on-the-loop for
         ai-hard-stop, returns the ticket to its starting status
```

The pre-run hook clones the plugin and the dbt project into `/tmp`, because
`/workspace` is a stage mount git can't write to. The GitHub PAT is passed
with both `--github` (network access) and `--secret-env` as `GH_TOKEN`
(git authentication).

## Ticket eligibility

Any issue type in "Backlog" or "Up Next" is a candidate, unless it's labelled
`ai-hard-stop`. The agent attempts a candidate only if all of these hold:

| # | Criterion | Why |
|---|-----------|-----|
| 1 | **Fixable by code** — CI tickets labelled `data` or `infra` are skipped | Those need a human to look at the source or the platform |
| 2 | **Objective validation** — the outcome can be checked mechanically | The agent has to validate its own work |
| 3 | **Clear requirements** — says what should happen, not only what's wrong | Vague tickets produce vague fixes |
| 4 | **Bounded scope** — a known, finite set of models or files | Open-ended changes need human judgment |
| 5 | **No design authority needed** — no trade-offs, new patterns or unagreed schema decisions | Design decisions are a human call |

Tickets in "AI Executing" that carry the `on-the-loop` label skip triage,
because an earlier run claimed them. One in "AI Executing" without the label
is triaged like any other. See [`guard-rails.md`](../../skills/spec-driven/references/guard-rails.md)
for the full criteria with examples.

## Labels

| Label | Set by | Meaning |
|-------|--------|---------|
| `ci-failure` | CI failure automation | Ticket came from a failed scheduled run; processed first |
| `code_test` / `data` / `infra` | CI failure automation | Failure classification; only `code_test` is attempted |
| `on-the-loop` | On-the-loop automation | An agent has claimed the ticket. Filter the board on this |
| `ai-hard-stop` | On-the-loop automation | The agent gave up (3 failed attempts on the same problem, or it needed a human). Remove it to let the agent try again |
