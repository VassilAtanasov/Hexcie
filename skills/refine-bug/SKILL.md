---
name: refine-bug
description: >-
  Refines or creates an Azure DevOps Bug with implementation-ready technical
  detail for human QA. Investigates codebase evidence, captures reproduction
  steps and session artifacts, asks clarifying pickable questions, then creates
  a new Bug linked to the correct parent PBI or updates an existing Bug
  Description in ADO. Use when the user says refine-bug, enrich a bug, file a
  QA bug, triage bug <id>, or wants an implementer-ready bug without
  re-triage (for example Bug 1234).
---

> `${PLUGIN_ROOT}` below is the Hexcie plugin folder: the folder that holds `plugin.json`, two levels above this file. In PowerShell, set `$env:PLUGIN_ROOT` to it before running a Hexcie script.

# Refine Bug

QA refinement for a **Bug** on the Azure DevOps board: gather evidence from session context and source, ask the engineer running this session pickable questions, then **create or update** the ADO work item with a full HTML Description an implementer can execute without re-triaging.

This is **not** `fix-bug` (implementation). Do **not** open a PR or change product code unless the user explicitly asks to fix the bug in the same turn.

State the role before proceeding: **QA triage / ADO authoring** (investigation + work-item write).

## When to use

- Human QA found a defect and wants it filed or enriched for an implementer.
- User names a Bug ID to enrich (`refine-bug 1234`).
- User describes a defect with no Bug yet (`refine-bug` + repro context).
- After local testing (UI, APIs, screenshots) when technical root cause is partially known.

## Hard rules

- Do not invent APIs, file paths, root causes, or environments. Unevidenced items are `unknown` + follow-up (`GLB-012`).
- **Stop before any ADO write.** Ask pickable questions; **recommended option first**. After answers, rewrite the bug pack from those choices.
- **Description is HTML** in ADO — not Markdown. On **Bug**, the Details form does **not** show `System.Description`. Put the full pack in **`Microsoft.VSTS.TCM.ReproSteps`** (UI: Repro Steps). Also fill **`Microsoft.VSTS.TCM.SystemInfo`** (environment) and **`Microsoft.VSTS.Common.AcceptanceCriteria`** (verification checkboxes). Still set `System.Description` if create tooling requires it, but never treat that as visible. Comments may be plain text or simple HTML.
- Never log, echo, persist, or attach secrets, tokens, or personal data `[GLB-040]`. Redact from logs and screenshots in write-ups.
- Resolve current `ado/*` script names from `${PLUGIN_ROOT}/tooling/README.md` at time of use and write only through them (`[ADO-006]`). A read-only Azure DevOps MCP server may be used for reads.
- Link every new Bug to a **parent PBI** (`-ParentId`). Do not create orphan Bugs. If the parent PBI is unclear, stop at Gate A and ask.
- Do not set Bug `Done` or move to `In Progress` unless the user directs that separately.
- After discovering a work item is another team's `AreaPath`, do not keep writing it unless the user named that ID (`ADO-012`).
- **Artifacts:** cite screenshot/file paths from the session; tell QA to attach images to the Bug **Discussion** panel in ADO (agents cannot upload attachments via sanctioned CLI today).

## Inputs

At least one of:

| Input | Use |
|---|---|
| Bug work-item ID or URL | Enrich existing item |
| Repro narrative + screenshot(s) | Create or match existing |
| Parent PBI / Feature ID | Resolve hierarchy |
| Session context (local URLs, branches, builds) | Environment + technical detail |

Load when available:

1. Existing Bug (if ID given): `Get-WorkItem.ps1 -Id <id>`.
2. Parent PBI and Feature: `Get-WorkItem.ps1`, `Get-WorkItemChildren.ps1`.
3. Conversation artifacts: screenshots, terminal output, URLs, correlation IDs.
4. Inspected source in affected repos — grep/read, not guesses.
5. The repository list in the Hexcie config (`workspace.repositories`), the product repositories' docs and ADRs, and parent Feature/Epic constraints.

If the ID exists but is not type **Bug**, stop and ask (may be a PBI mislabeled in chat).

## Workflow

Copy and track:

```
refine-bug:
- [ ] Load Bug (if any), parent PBI/Feature, session artifacts, source evidence
- [ ] Investigate: localize repo, files, root cause (evidenced)
- [ ] Gate A — QA clarifying questions — STOP for picks
- [ ] Draft bug pack (HTML Description) — no ADO writes
- [ ] Gate B — approve bug pack — STOP for picks
- [ ] Create Bug (New-Task.ps1 -Type Bug) OR update existing Description
- [ ] Add discussion comment with artifact checklist for QA
- [ ] Return Bug ID/URL, parent PBI, implementer prompt snippet
```

### Investigate (before Gate A)

From context + source, determine:

- **Symptom** (what the user sees).
- **Expected vs actual** (testable).
- **Environment** (app URL and port, API base, branch, Docker vs local run, linked local packages).
- **Repro steps** (numbered, minimal).
- **Affected bounded context / repo(s)** from the config's repository list + routing.
- **Root cause** with **file paths and line refs** only when evidenced in source.
- **Suggested fix** (concrete, minimal scope).
- **Regression?** Compare with sibling feature (e.g. the same control works on a sibling page).
- **Out of scope / unknowns.**

Do not skip investigation when a Bug ID already exists — enrich with new evidence.

### Gate A — QA clarifying questions (no ADO writes)

Use a pickable question. **Recommended option first.** Minimum topics:

1. **Parent PBI** — which PBI owns this UI/API slice? (list candidates from Feature children if known)
2. **Severity** — `1 - Critical` / `2 - High` / `3 - Medium` / `4 - Low`
3. **Environment** — local dev / shared QA / other
4. **Regression** — never worked vs worked before
5. **Create vs update** — new Bug vs enrich existing ID
6. **Artifacts** — screenshot attached to ADO? (yes/no — remind to attach manually)

Add feature-specific picks only when genuinely unresolved.

**Stop.** Do not draft the final Description until picks are answered.

### Draft bug pack (no ADO writes)

Use the HTML template in [reference.md](reference.md). Sections required:

| Section | Content |
|---|---|
| Summary | One paragraph |
| Environment | URLs, branches, ports, package link mode |
| Steps to reproduce | Ordered list |
| Expected / Actual | Testable |
| Artifacts | Screenshot paths, logs (redacted), URLs |
| Technical analysis | Root cause, files, suggested fix, repos, branches |
| Verification | How implementer/QA confirms fix |
| Unknowns | Explicit gaps |

Title pattern: `[Area] Short symptom` — e.g. `[Orders] Export dialog shows raw keys instead of labels`.

### Gate B — approve bug pack (no ADO writes)

Show:

- Proposed **Title**
- Parent **PBI ID** (+ Feature if known)
- **Severity**, **Area**, **Iteration** (inherit from parent PBI unless QA picked otherwise)
- Full **Description** preview (HTML)
- **Implementer prompt** one-liner (see reference.md)

Ask:

1. Approve as drafted vs edit title/severity (recommended: approve)
2. Create new vs update existing Bug ID
3. Proceed to ADO write now vs draft-only

**Stop.** After picks, apply edits.

### Create or update ADO (only after Gate B)

**New Bug** — `New-Task.ps1`. Pass the HTML pack as `-Description` **and** the same HTML (or the Summary+repro+analysis pack) via `-Fields` `'Microsoft.VSTS.TCM.ReproSteps'` so it appears on the Bug Details form. Also set SystemInfo and AcceptanceCriteria:

```powershell
& "$env:PLUGIN_ROOT/tooling/ado/New-Task.ps1" `
  -Type Bug `
  -Title "<title>" `
  -ParentId <pbiId> `
  -AreaPath "<from parent PBI>" `
  -IterationPath "<from parent PBI or Gate B>" `
  -Description "<html pack>" `
  -Fields @{
    'Microsoft.VSTS.Common.Severity' = '<severity>'
    'Microsoft.VSTS.TCM.ReproSteps' = '<html pack>'
    'Microsoft.VSTS.TCM.SystemInfo' = '<html environment>'
    'Microsoft.VSTS.Common.AcceptanceCriteria' = '<checkbox html verification>'
  }
```

Multi-line HTML in `-Fields` is safe: `New-AdoWorkItem` sends every value inside one JSON patch.

If create fails on a field value, the error lists the allowed values; pick from those, do not guess.

**Existing Bug** — update the **visible** Bug fields (Repro Steps on the standard Bug form, not Description) with `Update-AdoWorkItem`, which sends one JSON patch through `az rest`, so multi-line HTML and any Unicode arrive intact:

```powershell
Import-Module (Join-Path $env:PLUGIN_ROOT 'tooling/shared/Ado.psm1') -Force
$current = Invoke-AzCli @('boards', 'work-item', 'show', '--id', '<bugId>', '--org', (Get-AdoDefaultOrganization), '--output', 'json') | ConvertFrom-Json
Update-AdoWorkItem -Id <bugId> -ExpectedRev $current.rev -Fields @{
  'Microsoft.VSTS.TCM.ReproSteps'            = $htmlPack
  'Microsoft.VSTS.TCM.SystemInfo'            = $htmlEnvironment
  'Microsoft.VSTS.Common.AcceptanceCriteria' = $htmlVerification
}
```

`-ExpectedRev` refuses the write if someone changed the Bug since it was read. Title and severity can go in the same `-Fields` table. Run once with `-DryRun` first and show the user the preview.

Prefer a single Repro Steps replace that merges prior useful content with new technical detail. Add a **Discussion** comment via `Add-WorkItemComment.ps1` noting what changed and reminding QA to attach screenshots.

Do not implement the fix in this skill unless the user explicitly requests it in the same message.

## Output to the user

- Bug **ID and URL**
- Parent **PBI ID/URL**
- Summary of evidence added (root cause, files, fix hint)
- **Implementer prompt** (copy-paste ready)
- Reminder to attach screenshots in ADO Discussion if not yet attached
- Remaining `unknown` items

## Additional resources

- HTML Description template, implementer prompt template, example invoke: [reference.md](reference.md)
