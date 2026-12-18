---
name: build-pbi
description: >-
  Builds one Azure DevOps Product Backlog Item and all its child Tasks with the Hexcie
  agents: one Task at a time on its own branch and PR into a PBI branch,
  independent code/security review per task PR, a human-directed squash merge
  per Task, one QA pass against the PBI acceptance criteria, then one
  ready-for-review PR from the PBI branch to the default branch so a human
  reviews a single PR. Moves Task and PBI states per ADO-010/011. Use when the
  user says build-pbi, build a PBI, implement a PBI with its Tasks, or names a
  PBI ID to implement (for example PBI 1234).
---

> `${PLUGIN_ROOT}` below is the Hexcie plugin folder: the folder that holds `plugin.json`, two levels above this file. In PowerShell, set `$env:PLUGIN_ROOT` to it before running a Hexcie script.

# Build PBI

Hexcie orchestrator for one Azure DevOps PBI. **Not** a Hexcie role definition. **Not** `/autopilot`.

Announce before acting (`[GLB-070]`): session is **build-pbi**; each repo slice adopts the primary resolved from `${PLUGIN_ROOT}/policy/orchestration/routing.json` at run time (never cached here), and reviews run as fresh subagents of the resolved lead reviewer and any change-class reviewers.

The one PR a human reviews is `<PBI branch>` → the repository's `defaultBranch` from the config. This skill **never** completes, auto-completes or pushes to a default, release or environment branch (`[GLB-003]`, `[GLB-024]`).

## When to use

The user names a PBI (ID or URL) that is refined, has child Tasks, and should be built end to end. Companion to `refine-pbi` (architecture detail).

## Hard rules

- **Product repository freshness `[GLB-071]`.** Use the bundled Hexcie policy without checking a Hexcie Git checkout. Before the first work-item or branch write for implementation, refresh each owning product repository's configured default branch. Refresh the relevant product refs again at the branch, review and merge steps below. If a required refresh fails, stop the affected action and report the repository and ref. See [Product repository freshness](reference.md#product-repository-freshness).
- **Config.** Read required Hexcie config values at the time of use. If a required value is missing or still a placeholder, stop and name the key. `review` is optional: do not require the section or any reviewer group during preflight, build, resume or close. When reporting a group, say `not configured` if it is unset; do not guess. Missing review settings do not waive independent reviews, human approvals or host branch policies.
- **Coding standards.** Before the first work-item state change or branch creation, resolve every configured repository profile with `Get-HexcieCodingStandardsProfile` from `tooling/shared/HexcieConfig.psm1`, and write its exact snapshot to `inputs/coding-standards-<TaskId>.md`. Invalid or incomplete configured sources stop the build before the write; no profile keeps current behavior. On resume/follow-up, keep the same recorded revision; a changed or missing source snapshot is a stop-and-ask condition. See `${PLUGIN_ROOT}/policy/guidelines/coding-standards.md`.
- **Repository host** (`[GH-001]`). Work items are always Azure DevOps (`ado/` scripts). For each repository, read `host` from the config (`workspace.repositories[]`): `ado` → PR scripts from `tooling/ado/`; `github` → the same-named scripts from `tooling/github/`, which all take `-Repo` (so `Get-PullRequest.ps1 -Repo <repo> -Id <id>`, `Complete-PullRequest.ps1 -Repo <repo> -Id <id> …`, `Set-WorkItemPullRequestLink.ps1 -Repo <repo> -PullRequestId <id> -WorkItemId …`). On GitHub: refer to a PR as `#<number>` or its URL (`[GH-005]`) where this skill says `PR !<id>`; a PR's done state is `merged` where this skill says `completed`; checks are GitHub Actions and other check runs (`github/Get-PullRequestChecks.ps1`); a thread this skill closes is resolved with `-Status resolved`; there is no auto-complete. The parameter map is in `${PLUGIN_ROOT}/tooling/README.md#azure-devops-and-github`.
- **Azure DevOps and GitHub only through the `ado/*` and `github/*` scripts** (`[ADO-005]`–`[ADO-007]`, `[GH-002]`). Resolve names and parameters from `${PLUGIN_ROOT}/tooling/README.md` at time of use. No `az boards`, `az repos`, `gh pr` or REST calls by hand. PR threads are read with `Get-PullRequestThreads.ps1` ([reference.md](reference.md#pr-threads-read)).
- **Routing at run time** from `${PLUGIN_ROOT}/policy/orchestration/routing.md` steps 1 to 6 and `routing.json`. No repo-type table in this skill.
- **One repository per PR** (`[GLB-022]`). A multi-repo PBI gets one PBI branch, one set of task PRs and one final PR per repo.
- **QA Tasks are not built.** A child Task whose title starts with `QA:` (filed by `refine-pbi`) belongs to a person. Never start, implement, re-state or close it; list it in the ledger as excluded and in the report as remaining human work. The agent QA pass in step 4 does not replace it.
- **One Task at a time**, in Task ID order unless the user gave an order. The next Task starts only after the previous task PR is merged into the PBI branch.
- **Frontend boundary.** During preflight, inspect every Task description. If any Task requires React/TypeScript implementation, stop the PBI before changing its state, changing any Task state, or creating a branch. Hexcie has no frontend implementation/reviewer role; report that a frontend owner is required.
- **Merge authority `[GLB-024]`.** Each task PR merge is asked for individually, naming PR id, title, source, target and method. A blanket "go" given earlier is **not** direction (ADR-0002: per PR and per action, never standing). No local `git merge` fallback. Never `--bypass-policy`.
- **Target guard.** Before any `Complete-PullRequest.ps1` call, read the PR with `Get-PullRequest.ps1` and refuse unless `Target` is exactly the PBI branch, and matches neither the repository's `defaultBranch` nor any pattern in `git.protectedBranches` from the config. The script itself does not check this.
- **PBI `Done` only per `[ADO-010]`**: after the final PR is merged to the default branch by a human. This skill leaves the PBI `Committed`.
- **Independent review.** The session that wrote the code never records its own verdict (SOD-002). Each reviewer is a new subagent with no authoring context.
- **Run folder.** Keep run state in `<workspace root>/.hexcie/build-pbi/<PBIId>/` ([reference.md](reference.md#run-folder)). Write `ledger.md` at every checkpoint: after the load, after each PR opens, after each verdict, after each merge, after QA, after the final PR. The folder is a working copy; Azure DevOps and `origin` are the authority. It is never inside a repository clone and never holds secrets or tokens.
- **A stopped build is resumed in a fresh session.** When the user stops the build, offer `--resume` in a fresh session (see step 3.12); never restart the implementer in the same session.
- **Merge direction does not carry across sessions.** A yes recorded in the ledger for a PR that is still active is not direction (`[GLB-024]`). Ask again.
- **Reports go to files.** Every subagent writes its full report to `reports/` in the run folder and hands back only the fixed block in [reference.md](reference.md#handback). Do not ask a subagent to repeat its report in chat. Read a report file only when: a verdict raises a question for the user, two reviewers disagree, a loop limit is reached, or the user asks.
- **Conditions file.** Carried review conditions and decisions live in `conditions.md` in the run folder ([reference.md](reference.md#conditions-file)). The orchestrator is its only writer: it appends each `NEW-CONDITIONS` line from a handback and each decision the user or an approver gives, and updates a row's status from `CONDITIONS` / `CONDITIONS-CHECKED`. Briefs name the file; they never restate its rows.
- **Follow-up changes go through the PBI branch.** After the final PR is open, every further change is a follow-up PR into the PBI branch with the same reviews and the same per-PR merge direction ([Follow-up](#follow-up---followup)). Never commit to the PBI branch directly.
- **Other people's threads.** Do not reply on, resolve or close a thread someone else opened on a PR unless the user asks for that reply. Never reply on an analyzer's or bot's thread (for example the analyzer bot (`review.analyzerBots` in the config)): fix the code. Threads this skill opened (review records, QA records) may be closed by it.
- Tests ship with the behaviour (implement workflow step 6). Never skip tests to go green.
- **Sonar rules.** When a Task adds or edits C#, the implementer writes against [sonar-rules.md](sonar-rules.md) and runs its pre-push check, and the code reviewer treats each applicable rule hit on an added line as must-fix. This applies even when no analyzer bot is configured in Hexcie.
- Never log, echo or persist secrets, tokens or personal data (`[GLB-040]`/`[GLB-041]`).
- **Class 1 approval.** Class 1 (crypto, keys, secrets, authentication, authorisation) raises an approval requirement, not an implementation stop. Continue implementation, tests, security review, rework and PR creation within existing security rules. Record the independent security review and the qualified engineer's technical sign-off before merge; also record Product Owner confirmation when business access rules change. A required security fix is rework, not an approval condition. **Class 4** (production desired state) still stops the slice.
- Do not create or edit PBIs or Tasks (fields). Do not close the Feature or Epic.
- PowerShell: confirm `$PSVersionTable.PSVersion.Major` is 7 (`[ENV-002]`).

## Preconditions

Stop and ask if any fails.

1. PowerShell 7; `az login` valid; `Get-WorkItem.ps1 -Id <PBIId>` succeeds.
2. The Hexcie config loads and the PBI's repositories are listed in `workspace.repositories`. For implementation, each has a local checkout with `origin` pointing to the configured product repository.
3. Roles run as subagents: each is the custom agent `<role>` shipped in `${PLUGIN_ROOT}/com.github.copilot/agents/`. If the workspace has its own `.github/agents/<role>.agent.md`, prefer it.
4. PBI bar:
   - Type is Product Backlog Item (or a Bug the user named).
   - State is not `Done`, `Removed` or `Rejected`.
   - `Microsoft.VSTS.Common.AcceptanceCriteria` has real intent (no `TBC`).
   - If the process has a scope field and it is populated, every scope line has at least one AC line.
   - At least one child Task that is not a `QA:` Task (`[ADO-002]`). If none: stop and suggest `refine-pbi`. This skill does not create Tasks.
   - Area path is in the user's scope, or the user named this ID (`[ADO-012]`).

## Inputs

Required: PBI ID.

Optional: Task order; PBI branch name; repos to include; `--resume` (see [Resume](#resume---resume)); `--followup <source>` (see [Follow-up](#follow-up---followup)), where `<source>` is who raised findings on the final PR: a reviewer's name, `sonar`, or a short phrase; `--close` (see [Close](#close---close)).

Load, in order:

1. PBI via `Get-WorkItem.ps1`; Tasks via `Get-WorkItemChildren.ps1 -Id <PBIId> -MaxResults 100`; each Task via `Get-WorkItem.ps1`.
2. Owning repos from the PBI's description and custom text fields, the Task descriptions (`refine-pbi` writes the detail there), an older `refine-pbi` comment if present, and the source. Not guessed. Map each Task to its repo.
3. Per repo: `type` and `defaultBranch` from the config's `workspace.repositories` (`[GLB-002]`; never local Git). Fetch `origin/<defaultBranch>` in each product checkout before any work-item or branch write.
4. During preflight, inspect every Task for unsupported React/TypeScript implementation and resolve each repository's configured coding-standards profile at its pinned revision. Snapshot the profile once per Task to `inputs/coding-standards-<TaskId>.md`; record the revision and repository in `ledger.md`. No profile means no standards snapshot. Stop before any work-item or branch write if a Task requires a frontend owner or a configured profile is invalid or incomplete.
5. State names from the config (`ado.states`), checked against `Get-WorkItem.ps1` output. Do not hard-code them.
6. Save what subagents need to `inputs/` in the run folder, once: `acceptance-criteria.txt`, `fields.txt` (the description, custom text fields and any older `refine-pbi` comment), and `task-<TaskId>.txt` per Task (title and full description). Briefs give these paths, not the text. Then write the first `ledger.md` and an empty `conditions.md`.

## Routing

Per repo slice, apply `${PLUGIN_ROOT}/policy/orchestration/routing.md` ([reference.md](reference.md#routing)):

- Steps 1 and 2: the repo's `type` → `routing.json` `repoTypes` row → `primary` and `reviewer`. `unknown` or unlisted type: triage by `architecture-agent`; do not implement.
- Steps 3 and 4: match the Task's intended change against `changeClasses` signals; add each class's reviewer and name its human gate.
- Step 6: announce role and basis with rule ids.
- Security review is required for the task PR when a matched class lists `security-review-agent`, or the diff touches auth, crypto, secrets or personal data.

## Workflow

Copy and track:

```
build-pbi <PBIId>:
- [ ] Preconditions
- [ ] Load PBI, Tasks, repos; refresh product default branches; resolve routing per repo
- [ ] Run folder: inputs/, ledger.md, conditions.md
- [ ] PBI → Committed if [ADO-009] bar met (else leave, comment why)
- [ ] Per repo: PBI branch from origin/<defaultBranch>
- [ ] For each Task, sequentially:
  - [ ] Task → In Progress, AssignedTo = session user ([ADO-011])
  - [ ] Task branch from current origin/<PBI branch>
  - [ ] Primary implements Task + tests; commit AB#<TaskId>; push
  - [ ] Task PR → PBI branch; link Task + PBI
  - [ ] Code review (+ security if routed, + DB if DB files) as fresh subagents
  - [ ] Rework (max 3 loops) until PASS
  - [ ] Ask user to direct this PR's squash merge
  - [ ] Target guard; Complete-PullRequest -HumanDirected -Squash -DeleteSourceBranch
  - [ ] Confirm squash commit on origin/<PBI branch>; Task → Done
  - [ ] Checkpoint ledger.md
- [ ] QA on PBI branch against every AC line (max 3 loops)
- [ ] Final PR PBI branch → defaultBranch (ready, linked, test plan)
- [ ] Comment PBI; PBI stays Committed
- [ ] Report
```

### 1. PBI state at start

If the PBI is below `Committed` and the `[ADO-009]` bar holds (real AC, Scope covered, Tasks exist, blockers resolved or recorded): `Set-WorkItemState.ps1 -Id <PBIId> -State Committed`. Otherwise leave its state and continue only if the user confirms; record why on the PBI with `Add-WorkItemComment.ps1`.

### 2. PBI branch

Per repo, once:

- Name: `feature/<PBIId>-<slug>`, or the first prefix in `git.branchPrefixes` from the config (`[GLB-031]`). `<slug>` is 2–5 lowercase words from the PBI title. Never a name implying a production change (`[GLB-032]`).
- If the PBI branch exists on `origin`, fetch it, then check out and fast-forward only. Never rebase shared history.
- Otherwise refresh `origin/<defaultBranch>` just before creating the branch. On Azure DevOps use `New-Branch.ps1 -Repo <repo> -Branch <PBI branch> -BaseRef <defaultBranch>`, then fetch and check out the new branch. On GitHub create it from the fetched default branch and push it with Git. Do not create a replacement branch on resume if a previously published branch is missing.

### 3. Per Task

For each Task (Task ID order unless the user ordered them):

1. **Start.** Refresh `origin/<PBI branch>` in the product checkout. Then `Set-WorkItemState.ps1 -Id <TaskId> -State "In Progress" -AssignedTo <session user>` (`[ADO-011]`; if the identity cannot be resolved, stop and ask).
2. **Branch.** Create `<PBI branch>-<TaskId>` from the fetched `origin/<PBI branch>`. It must include every earlier Task's squash commit.
3. **Implement.** Dispatch the resolved **primary** (subagent `<primary>` or fallback, prompt in [reference.md](reference.md#implementer-prompt)). It follows its role definition and `${PLUGIN_ROOT}/policy/orchestration/procedures/create-change-pr.md`, except that the PR target is the PBI branch. Scope is that Task only; the PBI AC is the test oracle; tests in the same change; C# follows [sonar-rules.md](sonar-rules.md) and passes its check before hand-back. The primary also writes the task PR description to `pr/<TaskId>.md` (under 4,000 characters, the Azure DevOps limit) and its report to `reports/<TaskId>-impl-r<round>.md`, and hands back the implementer block.
4. **Commit and push.** Subject `AB#<TaskId> <imperative intent>`; body `Parent PBI AB#<PBIId>.` plus a test note. Stage only this Task's files. `git push -u origin <task branch>`.
5. **PR.** `New-PullRequest.ps1 -Repo <repo> -Source <task branch> -Target <PBI branch> -Title "AB#<TaskId> <intent>" -Description (Get-Content -Raw <run folder>/pr/<TaskId>.md)`. The description is the file the primary wrote, per [reference.md](reference.md#task-pr-description) (`[ADO-004]`); open the PR from the file without recomposing it. Name PRs `PR !<id>`, never `#<id>` (`[ADO-013]`).
6. **Link.** `Set-WorkItemPullRequestLink.ps1 -WorkItemId <TaskId>,<PBIId> -PullRequestId <id>`; verify both sides (`link-task-to-pull-request` procedure).
7. **Review.** Refresh the PR's product source and target refs. Give every reviewer the fetched commits for the diff. Launch the reviews in **one** message, in parallel, each a fresh subagent that did not write the code:
   - **Code**: `<leadReviewer>` (e.g. `backend-quality-agent`), following its role definition and the review checklist (`[HND-020]` to `[HND-026]`) on the task PR diff. May add tests; may not change behaviour. Checks [sonar-rules.md](sonar-rules.md) on added C# lines; a hit is must-fix. `VERDICT: PASS | REWORK`.
   - **Security** (only if routed): `security-review-agent`. `VERDICT: PASS | REWORK | FAIL`. Class 1 itself is not a stop verdict. Record approval requirements separately from must-fix findings.
   - **DB** (only when the diff has DB files: `**/*.Db/**`, `*.sql`, `*.sqlproj`, `*.refactorlog`, `**/Migrations/**`, EF `DbContext`/entity configuration, Dapper SQL): `<leadReviewer>` applying the `review-db-pr` checklist ([../review-db-pr/reference.md](../review-db-pr/reference.md)), prompt in [reference.md](reference.md#db-review-prompt). `VERDICT: PASS | REWORK | STOP-CLASS-3`. `STOP-CLASS-3` stops immediately.
   - Each reviewer writes its report to `reports/<TaskId>-<role>-r<round>.md` and records its own verdict on the PR with `New-PullRequestThread.ps1` (`review_record: …`, at most 1,500 characters: verdict, source and target SHAs, must-fix lines, conditions). It hands back the reviewer block with the thread id. The orchestrator does not rewrite verdicts into threads.
   - Record each verdict, its source and target SHAs and its round in `ledger.md`; append `NEW-CONDITIONS` lines to `conditions.md`.
8. **Rework.** On `REWORK` / `FAIL`: dispatch the primary with the **paths** of the failing reports, not their text. It fixes on the same task branch with a new commit `AB#<TaskId> Address review: …`, push, re-run every routed review (new commits reset the review). After **3** loops without pass, stop the PBI: leave the Task `In Progress`, comment the blocker on Task and PBI, report.
9. **Direct the merge.** First check that no row in `conditions.md` that applies to this Task is `open`: an open row is rework, or a question for the user if the primary reported it not applicable. For Class 1, record the named, qualified engineer's technical sign-off and, if business access rules changed, the Product Owner's confirmation for this PR and current head. If either is missing or the head changes, leave the PR open and request approval for the current head; a security review `PASS` or generic direction to merge is not that approval. Tick the review lines in `pr/<TaskId>.md` and apply it with `Set-PullRequestDescription.ps1`. Then ask the user, and wait:
   > Merge task PR !<id> "AB#<TaskId> <intent>" from `<task branch>` into `<PBI branch>` by squash? Code review PASS, security <PASS|not routed>.
   Only an explicit yes for **this** PR is direction. If the user declines: stop, leave the Task `In Progress`, report.
10. **Merge.** Refresh the PR's product source and target refs after the user directs the merge. If either differs from the reviewed commits, re-run the reviews against the refreshed refs and ask for fresh merge direction; never silently rebase. Read `Get-PullRequest.ps1 -Id <id>` and confirm the expected source, the target guard and that the verdict is not BLOCKED. Then `Complete-PullRequest.ps1 -Id <id> -HumanDirected -Squash -DeleteSourceBranch`. If the script refuses (gate BLOCKED, required reviewers, policies): stop and report the blocker. No fallback.
11. **Confirm and close the Task.** Refresh `origin/<PBI branch>` in the product checkout and confirm it has the squash commit. Then `Set-WorkItemState.ps1 -Id <TaskId> -State Done`. Record the squash SHA for the final PR.
12. **Checkpoint.** Rewrite `ledger.md`. Continue with the next Task; there is no limit on Tasks per session. If the user stops the build, propose `build-pbi <PBIId> --resume` in a fresh session, with a brief naming the PBI, the next Task id, the PBI branch and the run-folder path, on a smaller model than this session.

A Task spanning repos is split into one slice per repo, each committed as `AB#<TaskId>`. The Task goes `Done` only when every slice is merged.

### 4. QA

After every Task of the repo slice is merged, refresh `origin/<PBI branch>` and launch one fresh QA subagent (the resolved `<leadReviewer>` role in QA mode, prompt in [reference.md](reference.md#qa-prompt)) on that commit. It runs the app the way the repo documents and checks **every** AC line: `PASS | FAIL | UNVERIFIABLE`. `VERDICT: VERIFIED` only if every line passes. `UNVERIFIABLE` never counts as pass. Its report goes to `reports/qa-r<round>.md`; it posts nothing itself. Record the result and its head SHA in `ledger.md`.

On `NOT VERIFIED`: the primary, given the QA report's path, fixes on a new branch `<PBI branch>-qa-<n>` from `origin/<PBI branch>`, commit `AB#<TaskId> Address QA: …` (the Task whose scope owns the defect, else `AB#<PBIId>`), task PR → PBI branch. Resolve routing on the diff and run all applicable reviews and approval gates before **per-PR merge direction** as in step 3.9–3.10. Re-run QA. After 3 QA loops: stop, comment, report. Tasks already `Done` stay `Done`; the PBI stays `Committed`.

### 5. Final PR

Refresh the product PBI branch and configured default branch. If the PBI branch no longer matches the QA-verified head, re-run QA on the refreshed head. Do not rebase or reset the PBI branch merely because the default branch advanced. Then:

1. `New-PullRequest.ps1 -Repo <repo> -Source <PBI branch> -Target <defaultBranch> -Title "AB#<PBIId> <PBI title>" -Description <file>`, **not** draft. Description per [reference.md](reference.md#final-pr-description).
2. `Set-WorkItemPullRequestLink.ps1 -WorkItemId <PBIId>,<TaskIds…> -PullRequestId <id>`.
3. Name the routed human gates and reviewers in the description (change class). Carry forward Class 1 review evidence and list the required engineering sign-off and any Product Owner business confirmation before merge. Required reviewers come from branch policy.
4. Rows in `conditions.md` that apply to `final PR` go into the description's Unresolved section; rows that apply to `approver` go into "For the approver to confirm". A row still `open` for a Task blocks the final PR. Keep the description in `pr/final.md`.
5. Post the QA result (the criteria table from `reports/qa-r<round>.md`) as a thread on this PR and close it.
6. Never complete, never arm auto-complete on this PR.

### 6. PBI comment

`Add-WorkItemComment.ps1 -Id <PBIId>` with: repo, PBI branch, final PR link (`PR !<id>`), Task → task PR → squash SHA table, QA result, and "PBI stays Committed until the final PR merges to <defaultBranch> ([ADO-010])". HTML, no secrets.

## Resume (`--resume`)

`build-pbi <PBIId> --resume` continues a build in a new session.

The resume is always offered as a fresh session from the stopping session, never as a continuation of it.

1. Check the preconditions as for a new run. Resolve routing again; never take it from the ledger.
2. Read `ledger.md`, `conditions.md`, and any coding-standards snapshots. Do not read `reports/`.
3. Refresh the product refs used by this run, then reconcile each Task against Azure DevOps and `origin` ([reference.md](reference.md#resume-reconcile)). Where the ledger disagrees, Azure DevOps and `origin` win; correct the ledger and say what changed.
4. Confirm each configured standards profile still matches the revision recorded in the ledger. Do not replace an existing snapshot on resume. If its revision changed, or a required snapshot cannot be read or reconstructed at the recorded revision, stop and ask before any outward write.
5. If the run folder is missing (another machine, or deleted): rebuild `inputs/` and `ledger.md` from the PBI, the Task states, the PRs linked to each Task, and `git log origin/<PBI branch>`. Rebuild the conditions in `conditions.md` from the `review_record:` threads on each task PR and the final PR, read as in [reference.md](reference.md#pr-threads-read). Decisions given only in chat are not in a thread; list the rebuilt rows and ask the user to confirm them or add what is missing. Rebuild coding-standards snapshots only from the revision recorded in the ledger. If that revision or snapshot cannot be recovered, stop and ask. If the read fails, stop and ask the user whether to continue without the carried conditions.
6. Tell the user the resume point in one line per Task (done, or its stage) and continue from the first Task that is not done. Stages after the Tasks (QA, final PR, PBI comment) resume the same way.
7. A PR that was waiting for merge direction is asked about again.

## Follow-up (`--followup`)

`build-pbi <PBIId> --followup <source>`, run while the final PR is active, for findings raised on it (a reviewer's comments, analyzer findings).

1. **Start.** Check preconditions. Only for `--followup sonar`, require `review.analyzerBots` to list at least one actual bot identity, with no blank or placeholder entries. If it is missing, empty or unusable, stop this follow-up and name the key; do not read unfiltered threads as Sonar findings. Read the final PR on its host: if it is merged or abandoned, stop because the change needs its own work item. For an active PR, refresh and reconcile as for resume.
2. **Collect.** Read the final PR's threads from `<source>` and save them unedited to `inputs/followup-<n>-findings.md`. Read them with `Get-PullRequestThreads.ps1` as in [reference.md](reference.md#pr-threads-read). For `--followup sonar`, keep only the threads whose first comment's author matches a configured analyzer bot. If the read fails, ask the user to paste the findings or to approve another read. Do not paste them into chat.
3. **Classify.** One row per finding in `pr/followup-<n>-plan.md` ([reference.md](reference.md#follow-up-plan)): `fix`, `settled` (a Decisions row already answers it), `decide` (the implementation would fork), `separate item` (outside this PBI), or `not a change` (the reviewer accepted it as built).
4. **Stop on scope.** If a finding changes an acceptance criterion or the PBI's Scope, stop and report it. This skill does not edit PBI fields.
5. **Agree the plan.** Show the user the counts per class and every `decide` row as a question. Wait. Record each answer, and each ruling the reviewer gave, as a Decisions row in `conditions.md`, marked by who decided; a ruling that changes an earlier decision supersedes it.
6. Confirm the configured standards profile still matches the revision recorded in the run ledger. Preserve the existing snapshot; if the revision changed or required evidence is missing, stop and ask before writing.
7. **Build.** Refresh `origin/<PBI branch>` before creating `<PBI branch>-fu-<n>` from it. Resolve routing again on the intended change: a follow-up can hit a change class no Task did. Then run workflow steps 3.3 to 3.11 with these differences:
   - commits are `AB#<PBIId> Address <source>: <intent>`, one commit per group of findings when the user asked for ordered commits;
   - the PR links the PBI only;
   - no Task changes state. Tasks stay `Done`.
   Class 1 gates merge, not implementation; class 4 still stops the follow-up.
8. **QA again.** Launch QA on the new head of the PBI branch, unless every routed reviewer's handback says `BEHAVIOUR: unchanged`. In that case keep the earlier QA result and say so in the final PR ("VERIFIED at <sha>; <sha> reviewed as no behaviour change"). A `NOT VERIFIED` result follows workflow step 4.
9. **Bring the final PR up to date.** Rewrite `pr/final.md` and apply it with `Set-PullRequestDescription.ps1`: a row for the follow-up PR, the QA line with its SHA, and the `approver` rows from `conditions.md`. If QA ran, post it as a thread and close it. Add a PBI comment with the follow-up row. Update `ledger.md`.
10. **Report.** Findings fixed, findings left and why, what the reviewer still has to confirm. Say that new commits may have reset votes on the final PR. Never complete the final PR and never arm auto-complete.

Limits: three review loops per follow-up PR, as for a Task. Follow-ups are numbered and can repeat while the final PR is active.

## Close (`--close`)

`build-pbi <PBIId> --close`, run after the human merged the final PR:

1. Read the final PR on the product host with `Get-PullRequest.ps1`: it must be `completed` (Azure DevOps) or `merged` (GitHub) into the configured `defaultBranch`. This status-only check does not need a local checkout or a surviving PBI branch.
2. Every child Task is `Done` or descoped with a recorded reason. This includes each `QA:` Task: if one is not `Done`, stop and say a person still has to run it; never set it `Done`.
3. QA recorded every AC line `PASS` (from the PBI comment); if not, stop.
4. `Set-WorkItemState.ps1 -Id <PBIId> -State Done`; comment the merge commit.

## Output to the user

- Per repo: PBI branch and final PR link.
- Table: Task, task PR, squash SHA, review verdicts, state.
- QA table: each AC line and result.
- Stopped or skipped items (class 4, rework limit, declined merge, missing approval or other gate blocker) and what each needs.
- Remaining human work: run each `QA:` Task; review and merge the final PR, then `build-pbi <PBIId> --close`. If findings come back on the final PR: `build-pbi <PBIId> --followup <source>`.
- Take the tables from `ledger.md`; do not rebuild them from the conversation.

## Additional resources

- Product repository freshness, routing, prompts, PR and comment templates: [reference.md](reference.md)
- Sonar rules for C# / NUnit and the pre-push check: [sonar-rules.md](sonar-rules.md)
- Worked example: [examples.md](examples.md)
