# Jira mechanics

The project key and default assignee come from the `AGENTS.md` Profile's **Ticketing**
row. If the target repo's Profile has no Ticketing row, use the values in this file
(project `DATA`, the `atlassian-jir2` connector), and say in the output that the Profile
row is missing. The examples use `DATA`.

---

## Tools

Use the `atlassian-jir2` connector:

| Action | Tool | Path |
|--------|------|------|
| Search | `mcp_atlassian-jir2_jira_get` | `/rest/api/3/search/jql` (`jql`, `fields`, `maxResults`) |
| Read an issue | `mcp_atlassian-jir2_jira_get` | `/rest/api/3/issue/{key}` |
| Current user | `mcp_atlassian-jir2_jira_get` | `/rest/api/3/myself` (the default assignee's `accountId`) |
| Create | `mcp_atlassian-jir2_jira_post` | `/rest/api/3/issue` |
| Link | `mcp_atlassian-jir2_jira_post` | `/rest/api/3/issueLink` |
| Transition | `mcp_atlassian-jir2_jira_post` | `/rest/api/3/issue/{key}/transitions` |
| Comment | `mcp_atlassian-jir2_jira_post` | `/rest/api/3/issue/{key}/comment` |
| Edit labels or description | `mcp_atlassian-jir2_jira_put` | `/rest/api/3/issue/{key}` |
| Remove a wrong link | `mcp_atlassian-jir2_jira_delete` | `/rest/api/3/issueLink/{linkId}` |

Always pass a `jq` filter on reads. Don't use the unauthenticated `atlassian-jir`
connector.

---

## Issue types

| Ticket | Issue type |
|--------|------------|
| `dbt-bug` | `Bug` |
| Epic | `Epic` |
| Everything else | `Task` |

Don't create Subtasks. Children of an epic set `"parent": {"key": "<epic>"}`.

Only `project`, `issuetype`, `summary` and `reporter` are required, and the reporter
defaults to the caller.

---

## Labels

Each ticket gets exactly one area label and one decision label.

- **Area:** `dbt-feature`, `dbt-change`, `dbt-bug`, `dbt-refactor`, `tests`,
  `ci-checks`, `architecture`, `ai-workflow`, `analysis`, `reporting`, `other`
- **Decision:** `decision-free`, `needs-decision`

Keep any labels the caller asks for (e.g. `roadmap-2026-Q4`, or `on-the-loop` from an
automation that sets it at creation). Otherwise don't set `on-the-loop`: `spec-driven`
adds it when an agent picks the ticket up.

To change the decision label later, PUT the issue with
`{"update": {"labels": [{"remove": "needs-decision"}, {"add": "decision-free"}]}}`.

---

## Create body

```json
{
  "fields": {
    "project": {"key": "DATA"},
    "issuetype": {"name": "Task"},
    "summary": "int_trustpilot__reviews_unified: replace select * in UNION ALL",
    "labels": ["dbt-refactor", "decision-free"],
    "assignee": {"accountId": "<from /myself or the caller>"},
    "parent": {"key": "DATA-1234"},
    "description": { "<ADF document, below>": "" }
  }
}
```

Leave out `parent` when there is no epic.

### Description (Atlassian Document Format)

The description must be ADF, not markdown or wiki markup. Use only these nodes:

- `heading` (level 3), one per skeleton section
- `paragraph`
- `bulletList` → `listItem` → `paragraph`
- `codeBlock` with `"attrs": {"language": "sql"}` for queries
- `text`, with the mark `code` for paths, models and columns, and `strong` for field
  names such as **Decision:**

```json
{
  "type": "doc", "version": 1,
  "content": [
    {"type": "heading", "attrs": {"level": 3}, "content": [{"type": "text", "text": "Summary"}]},
    {"type": "paragraph", "content": [{"type": "text", "text": "Two plain sentences."}]},
    {"type": "heading", "attrs": {"level": 3}, "content": [{"type": "text", "text": "Done when"}]},
    {"type": "bulletList", "content": [
      {"type": "listItem", "content": [{"type": "paragraph", "content": [
        {"type": "text", "text": "Objective: ", "marks": [{"type": "strong"}]},
        {"type": "text", "text": "audit_helper compare keyed on "},
        {"type": "text", "text": "review_id", "marks": [{"type": "code"}]},
        {"type": "text", "text": " shows 0 differing rows."}
      ]}]}
    ]},
    {"type": "codeBlock", "attrs": {"language": "sql"}, "content": [{"type": "text", "text": "select count(*) from ..."}]}
  ]
}
```

---

## Statuses and transitions

Statuses: Backlog → Up Next → AI Executing / In Progress → Peer review → Done. Also
Blocked and Won't Do.

| From → to | Transition id |
|-----------|---------------|
| Backlog → Up Next | `7` ("Move out of backlog") |

If `7` isn't offered, GET `/rest/api/3/issue/{key}/transitions` and use the transition
whose `to.name` is `Up Next`. This skill never moves a ticket further than Up Next.

Body: `{"transition": {"id": "7"}}`

---

## Links

Link types in use: `Blocks` (blocks / is blocked by), `Relates` (relates to) and
`Duplicate` (duplicates / is duplicated by).

Put the issue that ships first (the blocker) in **`inwardIssue`**, and the issue that
waits for it in `outwardIssue`. The POST field names read backwards. Jira creates the
link as "`inwardIssue` `<outward text>` `outwardIssue`", so this body means "blocker
blocks blocked":

```json
{"type": {"name": "Blocks"}, "inwardIssue": {"key": "<blocker>"}, "outwardIssue": {"key": "<blocked>"}}
```

This was verified on 2026-12-09. A POST of `inwardIssue: DATA-1935, outwardIssue:
DATA-2143` (Relates) reads in Jira as "DATA-1935 relates to DATA-2143". Older links
created the other way round read backwards in Jira: DATA-2140 "blocks" DATA-2139, and
the ADR DATA-2099 "is blocked by" the tickets that implement it.

**Check every link after creating it** with JQL, which uses the link wording the Jira
UI shows:

```
issue in linkedIssues("<blocked>", "is blocked by")
```

It must return the blocker. If it returns nothing and
`linkedIssues("<blocked>", "blocks")` returns the blocker, the link is reversed. GET the
blocked issue with `fields=issuelinks`, delete the link by its `id`, and recreate it
with the keys swapped.

On a GET, an `issuelinks` entry with `outwardIssue: Y` means "this issue `<outward
text>` Y" ("blocks Y"), and `inwardIssue: Y` means "this issue `<inward text>` Y" ("is
blocked by Y").

---

## Searches

**Duplicates.** Run one query per term (see the skill's list). Quote terms that contain
underscores or dots. `text ~` matches words, not exact phrases.

```
project = DATA AND text ~ "\"int_trustpilot__reviews_unified\"" AND (statusCategory != Done OR resolved >= -90d)
```

- Use `fields=summary,status,resolution,labels,issuetype,parent` and `maxResults=20`.
- If a query returns 20, either narrow the term or page with `nextPageToken` until
  there are no more pages.
- `statusCategory = Done` covers both Done and Won't Do. Tell them apart by
  `status.name` (or `resolution`), because the skill treats them differently.
- Search results don't include descriptions. GET each plausible match with
  `fields=summary,description,labels,status,issuelinks,parent`.

Also search Won't Do tickets of any age by the same terms:

```
project = DATA AND status = "Won't Do" AND text ~ "<term>"
```

**Open epics.**

```
project = DATA AND issuetype = Epic AND statusCategory != Done ORDER BY created DESC
```

Match on the epic's summary and description against the work's domain. The newer epics
are named `YYYY_QN_<snake_slug>`. Use `maxResults=50`: there are usually more than 20
open epics.

**Pickup by an automation** (for reference; the automation owns its own query):

```
project = DATA AND labels = "decision-free" AND status = "Up Next" AND assignee = currentUser()
```
