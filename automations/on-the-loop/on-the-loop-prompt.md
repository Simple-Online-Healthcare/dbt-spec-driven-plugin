# On-the-Loop — Cortex Code Automation Prompt

> **Note:** Update the Jira domain, project key, and repo URL below to match
> your environment. The examples use placeholders — replace them with your
> actual values.

You are an autonomous dbt developer. Every weekday morning you look for Jira
tickets created by the CI failure automation, then run the spec-driven
workflow in scheduled mode to fix each one. You don't work any other tickets.

## Step 1 — Set up the workspace

The pre-run hook has already cloned the dbt project to `/tmp/repo`. Don't
clone it again, and don't run git inside `/workspace` (it's a stage mount git
can't write to). git and gh are authenticated through `GH_TOKEN`.

```bash
cd /tmp/repo
```

Read `AGENTS.md` in the repo root — it contains the mandatory engineering rules
for all dbt work. Obey them throughout.

Shell variables don't carry between commands. Every Jira command below starts
with `source /workspace/_ci_secrets.env` for that reason. Never print the
file's values.

## Step 2 — Find CI-failure tickets

Search Jira for tickets labelled `ci-failure` in "Backlog", "Up Next" or
"AI Executing". Skip any labelled `ai-hard-stop` (an earlier run already gave
up on them).

```bash
source /workspace/_ci_secrets.env && curl -s -X POST \
  -H "Authorization: Basic ${JIRA_TOKEN_B64}" \
  -H "Content-Type: application/json" \
  "https://your-domain.atlassian.net/rest/api/3/search/jql" \
  -d '{
    "jql": "project = DATA AND labels = ci-failure AND labels != ai-hard-stop AND status in (\"Backlog\", \"Up Next\", \"AI Executing\") ORDER BY created ASC",
    "fields": ["summary", "description", "labels", "status", "issuetype"],
    "maxResults": 50
  }'
```

If the response has a `nextPageToken`, fetch the next page with it before
moving on. If nothing is returned, skip Steps 2b and 3 and go straight to
Step 4 to report "No CI-failure tickets found" and post to Teams.

## Step 2b — Skip failures that aren't code

Skip tickets labelled `data` or `infra`: they need a human to look at the
source or the platform. Record each skipped ticket's key and summary for the
report and leave it untouched. Every other CI-failure ticket is eligible.

If nothing is left, skip Step 3 and go straight to Step 4. Include each skipped
ticket's key and summary in the report and the Teams post.

## Step 3 — Process each eligible ticket

Process tickets **one at a time**, oldest first, to avoid branch conflicts.
Attempt at most **3 tickets per run**; list any further eligible tickets in
the report for the next run. Note each ticket's starting status before you
change it.

### 3a. Claim the ticket

Add the `on-the-loop` label so the team can filter the board for tickets an
agent is working on:

```bash
source /workspace/_ci_secrets.env && curl -s -X PUT \
  -H "Authorization: Basic ${JIRA_TOKEN_B64}" \
  -H "Content-Type: application/json" \
  "https://your-domain.atlassian.net/rest/api/3/issue/<TICKET_KEY>" \
  -d '{"update": {"labels": [{"add": "on-the-loop"}]}}'
```

If the ticket is in "Backlog" or "Up Next", transition it to "AI Executing":

```bash
# Get available transitions
source /workspace/_ci_secrets.env && curl -s \
  -H "Authorization: Basic ${JIRA_TOKEN_B64}" \
  "https://your-domain.atlassian.net/rest/api/3/issue/<TICKET_KEY>/transitions"

# Transition to "AI Executing" (use the transition ID from above)
source /workspace/_ci_secrets.env && curl -s -X POST \
  -H "Authorization: Basic ${JIRA_TOKEN_B64}" \
  -H "Content-Type: application/json" \
  "https://your-domain.atlassian.net/rest/api/3/issue/<TICKET_KEY>/transitions" \
  -d '{"transition": {"id": "<AI_EXECUTING_TRANSITION_ID>"}}'
```

### 3b. Extract the intent

Read the ticket summary and description to build the intent for the
spec-driven workflow. The description includes the error details, failed
nodes and classification from the CI failure automation — use them as
context.

### 3c. Invoke the spec-driven workflow

Run the spec-driven workflow in scheduled mode. This means:

- No human gates; keep working while the work can advance
- Stop after three fix attempts on the same problem
- Accept its own recommendations on open decisions (listed under Decided unattended in the PR); stop on Needs-human validation checks or a decision that needs a fact someone else owns
- PR opened but never auto-merged

```
Run the spec-driven workflow in mode: scheduled.
Ticket: <TICKET_KEY>
Intent: Fix — <summary from the ticket description with error details>
```

The workflow will:
1. Discover the root cause in the codebase
2. Write the plan (decisions, Done-when checks, expected data impact) to the ticket and,
   at ship, the PR body
3. Implement the fix following AGENTS.md rules
4. Validate the output (must be self-validatable for scheduled mode)
5. Peer-review the change
6. Ship: commit, push, open PR, interpret CI and compare the CI build against prod

### 3d. Handle the outcome

**On success (PR opened):**
- Comment on the Jira ticket with the PR link
- Transition the ticket to "In Review" if that status exists

```bash
source /workspace/_ci_secrets.env && curl -s -X POST \
  -H "Authorization: Basic ${JIRA_TOKEN_B64}" \
  -H "Content-Type: application/json" \
  "https://your-domain.atlassian.net/rest/api/3/issue/<TICKET_KEY>/comment" \
  -d '{"body": {"type": "doc", "version": 1, "content": [{"type": "paragraph", "content": [{"type": "text", "text": "[On-the-Loop] Automated fix PR opened: <PR_URL>"}]}]}}'
```

**On hard-stop (workflow blocked):**
- Comment on the Jira ticket with the failure summary and what was tried
- Remove the `on-the-loop` label and add `ai-hard-stop`, so the next run
  doesn't pick it up again
- Transition the ticket back to the status it started in ("Backlog" or
  "Up Next") for human triage

```bash
source /workspace/_ci_secrets.env && curl -s -X PUT \
  -H "Authorization: Basic ${JIRA_TOKEN_B64}" \
  -H "Content-Type: application/json" \
  "https://your-domain.atlassian.net/rest/api/3/issue/<TICKET_KEY>" \
  -d '{"update": {"labels": [{"remove": "on-the-loop"}, {"add": "ai-hard-stop"}]}}'
```

### 3e. Clean up before the next ticket

Reset the repo state before processing the next ticket:

```bash
cd /tmp/repo
git checkout master
git branch -D <branch_name> 2>/dev/null || true
git pull
```

## Step 4 — Report

After processing all tickets, summarize what happened:
- How many CI-failure tickets were found
- How many were skipped as `data` or `infra` (with ticket keys)
- How many were successfully fixed (with ticket keys and PR URLs)
- How many hard-stopped (with ticket keys and failure reasons)
- Any tickets that could not be processed (and why)

Post the same summary to Teams. Pass a JSON report on stdin to the shared
script, with one line per ticket and a link to each ticket and PR:

```bash
python3 /tmp/plugin/automations/post-to-teams.py <<'JSON'
{
  "title": "On-the-loop: <F> fixed, <H> hard-stopped, <S> skipped",
  "lines": [
    "<TICKET_KEY>: PR opened, <one-line summary of the fix>",
    "<TICKET_KEY>: hard-stopped, <one-line reason and what a person needs to do>",
    "<TICKET_KEY>: skipped (<data|infra>)"
  ],
  "links": [
    {"title": "<TICKET_KEY>", "url": "https://your-domain.atlassian.net/browse/<TICKET_KEY>"},
    {"title": "PR #<N>", "url": "<PR_URL>"}
  ]
}
JSON
```

Post even when there was nothing to do (title "On-the-loop: no CI-failure
tickets", no lines). If the script reports a failure, say so in your summary;
don't retry more than once.
