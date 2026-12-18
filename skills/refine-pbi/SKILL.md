---
name: refine-pbi
description: >-
  Prepares one existing Azure DevOps Product Backlog Item so an implementation agent can fulfill
  its requirements and match its acceptance criteria. Investigates the
  owning product code, its docs and ADRs, and Hexcie policy, then files the PBI's child Tasks: one per implementation slice,
  each with a description that carries the architecture and coding detail for
  the acceptance criteria it covers, using the Azure DevOps Dev template. Drafts
  a human QA Task only when explicitly requested. Shows the
  Tasks for review and creates them only on the user's yes. Asks pickable
  questions only when a choice would change the implementation. Posts no
  Discussion comment. Does not change PBI fields or state, or existing Tasks.
  Use when the user says refine-pbi, refine a PBI, or names a PBI ID to
  implement from (for example PBI 1234).
---

> `${PLUGIN_ROOT}` below is the Hexcie plugin folder: the folder that holds `plugin.json`, two levels above this file. In PowerShell, set `$env:PLUGIN_ROOT` to it before running a Hexcie script.

# Refine PBI

The purpose of this skill is to give the **implementation agent** the technical architecture and coding details it needs to fulfill this PBI's requirements and match its acceptance criteria.

The only write is the PBI's new child Tasks. Each implementation Task's description is the implementation agent's plan for that slice, so it does not need a second architecture pass. This skill posts **no** Discussion comment and does **not** create PBIs.

Announce **Hexcie**, then adopt **architecture-agent** for the analysis (the `architecture-agent` custom agent, defined in `${PLUGIN_ROOT}/com.github.copilot/agents/architecture-agent.agent.md`; routing from `${PLUGIN_ROOT}/policy/orchestration/routing.md` at use time). Name the repo-type primary the implementer should adopt.

## When to use

The user names a PBI ID (or a work-item URL containing it) and wants that PBI made implementable. Do **not** create a Feature or PBI. Do **not** open a PR. Do **not** change product code.

## Hard rules

- Write for the implementation agent. Every acceptance criterion gets the architecture and the coding detail that make its THEN true, in the Task that covers it, or an explicit unknown that blocks it.
- Coding detail cites inspected files, types, endpoints, and patterns. Do not invent class names, routes, or migrations. Where a seam exists, name it. Where it does not, name the repo and the capability, and mark the new file or type `unknown`.
- Do not invent product or design facts. Unevidenced items are `unknown` plus a follow-up (`GLB-012`).
- **New Tasks only.** Do not post a Discussion comment. Do not change the PBI's Title, Description, Acceptance Criteria, any custom text field, state, assignment, area, or iteration. Do not edit, re-parent, re-state or delete an existing Task.
- **Every Task this skill creates has a Description.** Never call `New-Task.ps1` without `-Description`. The description is HTML from the templates in [reference.md](reference.md#task-descriptions) and is enough to implement the slice without any other document.
- **QA Tasks are opt-in.** Draft a human `QA:` Task only when the user explicitly asks for one. Approval of implementation Tasks alone is not a QA request. Leave existing QA Tasks unchanged. Every implementation slice still states how to verify its acceptance criteria.
- **Dev template.** Use the target team's Azure DevOps `Dev` Task template for every new implementation Task, including Activity and all other applicable field defaults, not just the description. Resolve the defaults before review and stop if they cannot be verified. See [Dev template](reference.md#dev-template).
- **Tasks are created only after the user reviews them.** Show the full list of Tasks to be created and wait for an explicit yes. No Task is created before that answer, and a yes covers only the list that was shown.
- **Config.** Read the Hexcie config (`Get-HexcieConfigValue` in `${PLUGIN_ROOT}/tooling/shared/HexcieConfig.psm1`) before the first ADO call. A missing or placeholder value stops the skill with the key named.
- **Coding standards.** For each owning product repository, resolve any configured profile with `Get-HexcieCodingStandardsProfile` before drafting or creating Tasks. Save its pinned snapshot as `coding-standards-<repository-index>.md` under the PBI's `.hexcie/refine-pbi/<PBIId>/inputs/` run folder, and map each index to its repository and revision in the review file. Cite the applicable revision and document paths in the Task descriptions. A configured profile that is unreadable or incomplete blocks Task creation; no profile preserves current behavior. See `${PLUGIN_ROOT}/policy/guidelines/coding-standards.md`.
- **Product evidence `[GLB-071]`.** Use the bundled Hexcie policy. Before inspecting product docs and source, refresh the branch used for each repository's evidence: the configured default branch, or a separately established POC branch. Record the fetched commit and inspect that revision, not an unrelated or dirty worktree. See [Product repository freshness](../build-pbi/reference.md#product-repository-freshness).
- Decide from evidence when the answer is clear. Ask only when the unanswered choice would make the implementer build the wrong thing or miss an acceptance criterion.
- Never log, echo, or store secrets, tokens or personal data `[GLB-040]`.
- Do not conflate two services or modules because their names are alike; confirm the owner from source.
- Resolve `ado/*` script names from `${PLUGIN_ROOT}/tooling/README.md` at use time. Prefer those scripts.
- If the PBI was discovered as someone else's item and the user did not name that ID, do not file Tasks (`ADO-012`). Naming the PBI ID counts as naming it.

## Inputs

Required: PBI ID or URL. If it is missing, or the work item is not a Product Backlog Item, stop and ask.

Load, in order:

1. The PBI requirements: title, description, acceptance criteria, any custom text fields the process adds (scope, assumptions, technical notes), parent, area and iteration. `Get-WorkItem.ps1` prints a short summary and strips Description HTML. Read AC, custom text fields and parent from `az boards work-item show` JSON when the summary omits them. See [reference.md](reference.md).
2. Parent **Feature**, then parent **Epic**, including POC branch constraints. Sibling PBIs under that Feature (do not implement their scope here).
3. Existing child Tasks (`Get-WorkItemChildren.ps1`), with their descriptions. A slice an existing Task covers is not filed again. Note whether a `QA:` Task exists.
4. Existing Discussion comments, read-only. An earlier `refine-pbi` comment (older runs posted one) is evidence of decisions already taken; cite it, do not edit it. If that read fails, say so and continue without it.
5. Product docs: the target repositories' `README.md`, `AGENTS.md`, `docs/` (plans, ADRs, specs) and any architecture notes they link. Search them for the PBI id, the Feature id and distinctive title words.
6. Hexcie policy: the role definitions, the repo-type guideline for each target repository, the concern guidelines it lists, and `${PLUGIN_ROOT}/policy/adr/`. Repository names, types and default branches come from the config (`workspace.repositories`).
7. Any configured product coding-standards profile at its pinned local revision; include the applicable requirements and source paths in the implementation Task. Do not treat it as authority to change Hexcie gates or established product contracts.
8. Source in the target repositories. This is where coding details come from: the existing seam the implementer extends. No guessed APIs or file paths.

Authority when sources disagree: an accepted ADR (product or Hexcie) outranks a note or a draft. Inspected code outranks a draft. Record the conflict instead of silently picking.

When a configured standards snapshot conflicts with an existing product contract
or another mandatory rule, show both sources, keep the existing contract
unchanged, and ask the owner before filing Tasks that depend on the choice. If a
slice requires React/TypeScript, do not route it to a .NET primary; hold it back
and identify the frontend owner needed.

## Workflow

```
refine-pbi:
- [ ] Load PBI requirements and AC, Feature, Epic, siblings, child Tasks, prior comments
- [ ] Investigate product docs, ADRs, Hexcie policy, and the code the implementer will change
- [ ] Resolve configured standards profiles and surface conflicts or unsupported frontend slices
- [ ] Map every AC to architecture + coding detail; ask only if that map would fork
- [ ] Resolve the Dev template; draft one Task per unfiled implementation slice in build order
- [ ] Draft a human QA Task only if explicitly requested and not already filed
- [ ] Show the Tasks for review; create them only on the user's yes
- [ ] Return PBI URL, Task ids, verdict, decisions, unknowns
```

### Decide, or ask

**Decide and cite** when any of these settles it:

- An accepted ADR or an architecture page in the product repository states it.
- Inspected source implements one behavior and the PBI does not contradict it.
- A product doc recommends one default and no ADR or source contradicts it. Cite it as that default, not as a decision.
- The PBI, Feature, or Epic text states it and nothing above contradicts it.

**Ask** (a pickable question, recommended option first) only when the implementer would otherwise miss an acceptance criterion or build the wrong behavior:

- Two sources disagree on what an acceptance criterion requires, or on the owning repo or boundary.
- A product or design choice has no evidenced default, and the coding detail would have to pick it (which repo persists, which existing endpoint or check to extend, which channel is in scope).
- Personal data, secrets or inter-service auth are in scope and the boundary is not in the docs or code. Include "leave unknown" as a choice. Do not invent the boundary.

A missing class name for code that does not exist yet is **not** a question. Name the repo and the capability, and put the new type under Unknowns.

One question round. After the picks, fold them into the coding detail and go on to the Task drafts in the same turn.

Verdict `Ready` means every acceptance criterion has enough architecture and coding detail to implement and to show the THEN. `Near Ready` means a leftover unknown does not change that approach. `Needs Decision` or `Blocked` means at least one acceptance criterion cannot be met accurately until the named follow-up is resolved.

### Draft the Tasks

1. **Slices.** Split the work into slices in build order. Every acceptance criterion is covered by at least one slice. Drop every slice an existing child Task already covers. When the verdict is `Needs Decision` or `Blocked`, hold back every slice that depends on a blocked acceptance criterion, and say which and why.
2. **Implementation Task.** Title is the slice's imperative intent, without the PBI id. The description, from the implementation template, carries: the goal, the repo and primary agent, the architecture that constrains the slice, and for each acceptance criterion it covers the criterion text, the coding detail with its evidenced seam, and the test or check that shows the THEN. Then what it depends on, what it leaves alone, the decisions taken with their citations, and the unknowns. Architecture shared by several slices is repeated in each, briefly: a Task is read on its own.
3. **QA Task (on explicit request only).** If no child Task's title starts with `QA:`, draft one: `QA: <PBI title>`. Its description, from the QA template, lists **every** acceptance criterion as a numbered check with steps, expected results, environment and test data. Use repository fixtures, never real personal data or secrets.
4. **Review file.** Write the drafts to the review file ([reference.md](reference.md#review-file)): verdict, then each Task in creation order with its title, full description and resolved field values, any requested human QA Task last, then held-back slices.

### Review, then create

Show in chat the verdict, a table (number, title, acceptance criteria covered) and the review file link, then ask once (a pickable question): create these Tasks, or change the list first. Wait.

- **Yes:** create exactly the drafts shown.
- **Changes asked for:** apply them, show the changed list, and ask again. Every Task must retain its description.
- **No:** create nothing. Report that no Tasks were filed and where the drafts are.

Create with `${PLUGIN_ROOT}/tooling/ado/New-Task.ps1`; confirm its parameters with `Get-Help` first.

1. Refresh the product branches used as evidence. If a required refresh fails, stop and report the repository and ref. If a branch moved, verify the draft still matches the source; show any revised Tasks and get approval again before creating them.
2. Create the implementation Tasks in build order, one call at a time, so their ids ascend in that order: `build-pbi` builds in Task id order. If a human QA Task was requested and approved, create it last.
3. Each call: `-Title`, `-ParentId <PBIId>`, `-AreaPath` and `-IterationPath` copied from the PBI, `-Description` taken from the review file. For every implementation Task, also pass the reviewed Dev template defaults via `-Fields`.
4. Leave the Tasks unassigned in their initial state. If the Dev template conflicts with these constraints, stop and report the conflict rather than dropping fields silently.
5. Confirm with `Get-WorkItemChildren.ps1 -Id <PBIId>` that each new Task is under the PBI. If a create fails, stop; report the Tasks already created and the slices left. Do not retry with a hand-rolled call.

A later run files only slices that no existing Task covers, and never a second `QA:` Task. It does not rewrite the description of a Task an earlier run created; if the new analysis changes a slice already filed, say so in the output and leave the Task as it is.

## Output to the user

- PBI id and URL (`<ado.orgUrl>/<ado.project>/_workitems/edit/<id>`, from the config).
- Verdict: whether the implementation agent can meet every acceptance criterion from the Tasks.
- Tasks created: id, title, and the acceptance criteria each covers. Mention the `QA:` Task id only if one exists or was created.
- Slices held back and why. Decisions applied, and any acceptance criterion still blocked.
- Existing Tasks with an empty description, if any: listed, not edited.
- If the user declined: no Tasks were filed, and the review file's path.
- Explicitly: no comment was posted; PBI fields and state, and existing Tasks, were left unchanged.
- **Hand-off.** When Tasks were created, end by proposing `build-pbi <PBIId>` in a **fresh session**, with a brief that names the PBI, the Task ids in build order, the repositories and the run-folder path. The build runs for hours, owns its branch and PRs, and must not inherit the refinement context, so it is never started in this session, even if the user says `build-pbi <id>` right after: explain this and offer the fresh session. Suggest a smaller model for the build than the one that refined.

## Additional resources

- Task description templates, review file, field read, comment list: [reference.md](reference.md)
