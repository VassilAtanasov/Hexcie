# refine-pbi reference

Load from SKILL.md when reading the PBI, drafting the Tasks, or creating them.

The Task descriptions are the implementation agent's technical plan for this PBI. They exist so that agent can fulfill the requirements and match the acceptance criteria. Do not post a Discussion comment, and do not also write `docs/plans/<PBI-id>.md`.

## Fields the summary printer drops

`Get-WorkItem.ps1` prints type, title, state, assignee, area, iteration, and the first 20 lines of Description with tags removed. It does not print acceptance criteria, custom text fields, or parent.

Read those from the same verb the script uses:

```powershell
az boards work-item show --id <id> --org <ado.orgUrl> --output json
```

| Need | Field |
|---|---|
| Description | `System.Description` |
| Acceptance criteria | `ado.fields.acceptanceCriteria` in the config (default `Microsoft.VSTS.Common.AcceptanceCriteria`) |
| Custom text fields | any `Custom.*` field with HTML content: read them all, cite them by display name |
| Area, iteration | `System.AreaPath`, `System.IterationPath` |
| Parent | `System.Parent` when present, otherwise the Hierarchy-Reverse relation |

If parent is absent from the payload, parent is `unknown`. Stop and ask which Feature owns the PBI. Do not update the work item to find out.

## Prior comments

Read-only. Older runs of this skill posted a Discussion comment; it is evidence of decisions already taken.

Re-read `${PLUGIN_ROOT}/tooling/README.md` first. If it still has no list script, list Discussion comments with the `wit/comments` resource:

```powershell
az devops invoke --area wit --resource comments --route-parameters project=<ado.project> workItemId=<id> --http-method GET --api-version 7.1-preview --org <ado.orgUrl> --output json
```

Use whichever array the payload actually has (`comments` is the documented one). A prior refine-pbi comment is one whose `text` contains `refine-pbi`; the latest by `createdDate` is the one to cite, by its `id`. Do not invent a comment deep link.

If this call fails, say so in the output and continue without prior comments. Do not claim there were none.

## Dev template

Identify the team that owns the PBI and inspect its `Dev` template for work-item
type `Task` in Azure DevOps. Use the team's saved template or ask the user for
its template link or complete field/default mapping. Opening an unsaved form
from a template link is read-only: do not save it to discover its fields. Use
the template's values, not values copied from an existing Task or inferred from
the template name. In particular, resolve `Microsoft.VSTS.Common.Activity`
and every other template-supplied ancillary field (for example, tags or custom
fields if the template sets them). Do not invent values for fields it leaves blank.

Record the source and the resolved values by field reference name in the review
file. Use the approved slice title and HTML description, and the parent PBI's
link, area and iteration. Pass the remaining defaults via `-Fields`; do not
duplicate the first-class parameters in that map. If the template or its fields
cannot be verified or applied, stop before creating Tasks and report what is
missing or conflicts. Do not substitute a plain Task.

```powershell
$desc = @'
<p><b>Goal:</b> …</p>
'@
& "$env:PLUGIN_ROOT/tooling/ado/New-Task.ps1" -Title '<imperative intent>' -ParentId <PBIId> `
    -AreaPath '<PBI area path>' -IterationPath '<PBI iteration path>' -Description $desc `
    -Fields $reviewedDevFields
```

## Task descriptions

Task descriptions are HTML, passed to `New-Task.ps1 -Description`. Escape `&`, `<`, and `>` in titles and evidence quotes. No Markdown headings, no fences. Coding names only files, types, endpoints, and patterns found in source. A new type that does not exist yet is `unknown`, with the repo and the capability named. No secrets, tokens or personal data.

### Implementation Task

Repeat the acceptance-criterion block once per criterion the slice covers. Pair each one with the requirement line it fulfills.

```html
<p><b>Goal:</b> {what this slice delivers, one or two sentences}. Parent PBI {id}: {title}.</p>
<p><b>Implement in:</b> {repo} ({repositoryType}). Primary agent: {from routing.md}. {branch constraint from the Epic, or none.}</p>

<h3>Architecture</h3>
<ul>
  <li><b>Persist:</b> {owner}. {evidence}</li>
  <li><b>Enforce:</b> {owner}. {evidence}</li>
  <li><b>UI:</b> {app or library, or none}. {evidence}</li>
  <li><b>Peers:</b> {services called, and how they are resolved, or none}</li>
  <li><b>Sensitive data:</b> {boundary, or not in scope}</li>
  <li><b>Contracts:</b> {only names evidenced in source or an accepted ADR}</li>
  <li><b>Security review:</b> {not required | required for the Task PR, because …; human approvals on the final PBI PR: qualified engineer sign-off and, if business access rules change, Product Owner confirmation}</li>
</ul>

<p><b>Coding standards:</b> {configured pinned revision and applicable source paths, or none}. {Requirements affecting this slice and any unresolved conflict; do not silently change existing contracts or frameworks.}</p>

<h3>Acceptance criteria covered</h3>

<h4>AC {n} — {short name}</h4>
<p><b>Requirement:</b> {description or scope line}.</p>
<p><b>Acceptance criterion:</b> GIVEN {context} WHEN {action} THEN {result}.</p>
<p><b>Coding:</b> Extend {evidenced file, type, endpoint, or pattern}. Implement {the behavior that makes the THEN true}.</p>
<p><b>Show the criterion:</b> {the repository's unit, integration, end-to-end or manual check that proves the THEN; name any needed fixture, isolated dependency or prerequisite. Distinguish an existing check from one this Task must add}.</p>
<p><b>Blocked by:</b> {unknown, or None.}</p>

<h3>Boundaries</h3>
<p><b>Depends on:</b> {earlier slice by title, or None}.</p>
<p><b>Leave alone:</b> {sibling slice or sibling PBI scope}.</p>

<h3>Decisions taken</h3>
<ul>
  <li>{decision} — {citation: ADR, doc, architecture page, or file}</li>
</ul>

<h3>Unknowns</h3>
<ul>
  <li>{unknown} — {which acceptance criterion it affects, and the follow-up}</li>
</ul>

<h3>Evidence</h3>
<ul>
  <li>{doc path, ADR, policy path, or repo file} — {which criterion it settles}</li>
</ul>
```

Keep only the Architecture lines that constrain this slice. When Decisions taken or Unknowns is empty, one item: `None.`
If the slice changes a generated contract or invalidates existing architecture,
schema or test-traceability docs, name the regeneration/check or doc update in
the Coding detail.


### QA Task (only on explicit request)

Title `QA: {PBI title}`.

```html
<p><b>Goal:</b> A person confirms by hand that PBI {id} meets every acceptance criterion. Not for an agent: build-pbi does not implement or close this Task.</p>
<p><b>When:</b> after the implementation Tasks are merged to the PBI branch and it is deployed to {environment, or unknown}.</p>
<p><b>Needs:</b> {environment, accounts or roles, test data}. No real personal data; use {named test fixture}.</p>
<ol>
  <li><b>AC 1 — {short name}.</b> GIVEN {context} WHEN {action} THEN {result}.<br>Steps: {what to do, where}. Expected: {what to see}.</li>
  <li><b>AC 2 — {short name}.</b> …</li>
</ol>
<p><b>Record:</b> PASS or FAIL per criterion as a comment on this Task; a FAIL becomes a Bug linked to PBI {id}.</p>
```

Every acceptance criterion on the PBI appears once in the list. Steps name only screens, endpoints and data that exist in source or in the product docs; a step that cannot be evidenced is written `unknown` with what is missing.

## Review file

`<workspace root>/.hexcie/refine-pbi/<PBIId>/tasks-draft.md`, outside every repository clone:

```markdown
# refine-pbi · PBI {id} · {yyyy-mm-dd}

Verdict: {Ready | Near Ready | Needs Decision | Blocked}. {one sentence}
Existing Tasks: {ids and titles, or none}. Earlier refine-pbi comment: {#id, or none}.

## 1. {Task title}
Covers: AC {n, n}
Dev template: {team and source}
Fields to apply: {field reference names and values}
{the HTML description, exactly as it will be created}

## {last}. QA: {PBI title} — omit this section unless explicitly requested
{the HTML description}

## Held back
{slice — the blocked criterion and the follow-up; or None}

## Coding standards
{per repository index and name: configured source revision, snapshot path, applicable documents; unsupported React/TypeScript slices and their required owner; or none}
```

Create the Tasks from this file after the user's yes, so what is created is what was shown. If the user asks for changes, rewrite the file before asking again.

## Example

User: `refine-pbi 1234`

Load PBI 1234, its acceptance criteria, its Feature and Epic, sibling PBIs, child Tasks, and earlier refinement comments. Use the product docs and code to locate the implementation seam for each criterion. Draft one Task per uncovered slice with its description and the target team's verified Dev template field values. Do not draft a `QA:` Task for this request. Show the drafts and ask; create them on a yes. Post no comment and leave the PBI and existing Tasks unchanged.
