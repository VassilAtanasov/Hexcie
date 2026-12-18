# Build PBI — reference

## Paths

`${PLUGIN_ROOT}` is the installed Hexcie plugin: the folder that holds `plugin.json`, two levels above this file. In PowerShell set `$env:PLUGIN_ROOT` to it before running a script.

- Policy: `${PLUGIN_ROOT}/policy/`
- Routing: `${PLUGIN_ROOT}/policy/orchestration/routing.json` (readable view `routing.md`)
- Repositories, default branches, state names and optional review settings: the Hexcie config (`~/.hexcie/config.json` or `HEXCIE_CONFIG`).
- Scripts: `${PLUGIN_ROOT}/tooling/ado/` (confirm names in `${PLUGIN_ROOT}/tooling/README.md`)
- Skills: `${PLUGIN_ROOT}/skills/`; the DB checklist is `${PLUGIN_ROOT}/skills/review-db-pr/reference.md`; the Sonar rules are `${PLUGIN_ROOT}/skills/build-pbi/sonar-rules.md` ([sonar-rules.md](sonar-rules.md))
- Workspace root: `workspace.root` in the config; the run folder sits under it, outside every clone.

## Run folder

```
<workspace root>/.hexcie/build-pbi/<PBIId>/
  ledger.md            run state, rewritten at each checkpoint
  conditions.md        carried conditions and decisions
  inputs/              saved once: acceptance-criteria.txt, scope.txt, tid.txt, task-<TaskId>.txt,
                       followup-<n>-findings.md
  reports/             <TaskId>-<role>-r<round>.md, fu<n>-<role>-r<round>.md, qa-r<round>.md
  pr/                  <TaskId>.md, followup-<n>.md, followup-<n>-plan.md, final.md
```

- It is a working copy, not authority. Azure DevOps and `origin` decide; the folder is corrected to match them.
- No secrets, tokens or personal data (`[GLB-040]`/`[GLB-041]`). Reports quote file and line, not secret values.
- It is never committed and never placed inside a repository clone.
- Routing is not stored as a decision. It is resolved again in every session; the ledger only notes what was resolved, for the report.

Ledger shape (rewrite the whole file at each checkpoint):

```markdown
# build-pbi <PBIId>: ledger

Updated: <UTC time>   Hexcie plugin: <version from plugin.json>
Repo: <repo>   Default branch: <defaultBranch>   PBI branch: <PBI_BRANCH> @ <sha>
Routing (resolved this session, for the report only): primary <role>, lead <role>, classes <list>
Order: <TaskId>, <TaskId>, …   Excluded: <TaskIds and why>
Coding standards: <none | repository → source revision, once per configured repository>

| Task | State | Branch | PR | Head | Reviewed target | Code | Other reviews | Round | Squash | Stage |
|---|---|---|---|---|---|---|---|---|---|---|
| <TaskId> | Done | (deleted) | !<id> | <sha> | <sha> | PASS | security PASS | 2 | <sha> | merged |
| <TaskId> | In Progress | …-<TaskId> | !<id> | <sha> | PASS | security REWORK | 1 | - | rework |

QA: <not run | VERIFIED n/m @ sha | NOT VERIFIED @ sha, round n>
Final PR: <none | !id, status>
Follow-up PRs into the PBI branch: <none | n: source, !id, squash sha>
Waiting on the user: <question, or none>
```

`Stage` is one of: `not started`, `implementing`, `pr open`, `in review`, `rework`, `awaiting merge direction`, `merged`.

## Resume reconcile

| Azure DevOps and origin show | Stage | Next action |
|---|---|---|
| Task `Done`, PR completed, `AB#<TaskId>` commit on `origin/<PBI branch>` | merged | skip |
| PR completed, commit on the PBI branch, Task not `Done` | merged | set the Task `Done` |
| PR active, a verdict from every routed reviewer for the current source and target commits, all PASS | awaiting merge direction | ask again |
| PR active, any verdict REWORK or FAIL for the current source and target commits | rework | dispatch the primary with the report paths |
| PR active, a verdict missing or recorded against different or unknown commits | in review | run the missing or stale reviews |
| Task `In Progress`, task branch on origin, no PR | implementing | inspect the branch; finish, or open the PR |
| Task `In Progress`, no branch | not started | create the branch |
| Task `To Do` | not started | start the Task |
| PR abandoned | (stop) | ask the user |

A verdict counts only if the ledger records both commits it used and those
commits still match the PR's source and target.

## Handback

Every subagent ends with exactly the block for its role, at most 200 words, and nothing after it. The full report is in the file named in `REPORT`.

Implementer:

```text
RESULT: DONE | BLOCKED | STOP-CLASS-<n>
HEAD: <commit sha>
TESTS: <project>: <passed>/<failed>; …
REPORT: <path>
PR-DESCRIPTION: <path>
CONDITIONS: <id> met | <id> not applicable: <reason> | none
DEVIATIONS: <one line each, or none>
QUESTIONS: <only what a human must decide, one line each, or none>
```

Reviewer (code, security, any change-class reviewer):

```text
VERDICT: PASS | REWORK | FAIL
HEAD: <sha reviewed>
REPORT: <path>
THREAD: <review_record thread id>
MUST-FIX: <n>. <file:line> <one line>   (or none)
NEW-CONDITIONS: <applies to: TaskId | all | final PR | approver> <one line>   (or none)
CONDITIONS-CHECKED: <id> met | <id> not met   (or none)
BEHAVIOUR: unchanged | changed: <one line>
QUESTIONS: <or none>
```

`BEHAVIOUR: unchanged` only when no request, response, stored value, log level or error outcome differs after the change.

QA:

```text
VERDICT: VERIFIED | NOT VERIFIED
HEAD: <sha>
REPORT: <path>
CRITERIA: <n> PASS, <n> FAIL, <n> UNVERIFIABLE
FAILED: <criterion number> <one line>   (or none)
NOT-EXERCISED: <one line each, or none>
```

## Conditions file

```markdown
# build-pbi <PBIId>: conditions and decisions

## Conditions
| Id | From | Applies to | Condition | Status |
|---|---|---|---|---|
| C-001 | PR !<id> security r1 | <TaskId> | <one line> | met @ <sha> (code r1) |
| C-002 | PR !<id> architecture r2 | approver | <one line> | open |

## Decisions
| Id | Question | Answer | By | Date |
|---|---|---|---|---|
| D-001 | <one line> | <one line> | directing engineer | <date> |
```

- `Applies to` is a Task id, `all`, `final PR` or `approver`.
- `Status` is `open`, `met @ <sha> (<who confirmed>)`, `not applicable (<who agreed>)` or `dropped by D-<n>`.
- One line per row. Detail stays in the report the row came from.
- A decision that changes an earlier one adds a new row and marks the old one `superseded by D-<n>`.
- Only the orchestrator writes this file.

## Product repository freshness

Use the policy and scripts bundled with the installed plugin. Resolve the product
checkout from the Hexcie config and verify `origin` points to the intended
product repository; never print credentials in a remote URL. Run the following
in that checkout for each required branch. `$RepoPath` is the product checkout
path and `$Branch` is the branch name without `refs/heads/`.

```powershell
git -C $RepoPath fetch --no-tags origin "+refs/heads/${Branch}:refs/remotes/origin/${Branch}"
if ($LASTEXITCODE -ne 0) { throw "Cannot fetch origin/$Branch for '$RepoPath'." }
git -C $RepoPath rev-parse --verify "refs/remotes/origin/$Branch^{commit}"
if ($LASTEXITCODE -ne 0) { throw "Cannot resolve the fetched origin/$Branch for '$RepoPath'." }
```

The explicit refspec refreshes the remote-tracking ref even in a single-branch
clone; it does not change the checked-out branch. Use the resulting SHA for
evidence or as the base for new work. Do not compare a feature branch's `HEAD`
to the product default branch as a freshness test.

When deciding whether a PBI branch exists, query the product remote with
`git -C $RepoPath ls-remote --exit-code origin "refs/heads/$PbiBranch"`.
Only exit code `2` means absent; other nonzero results are errors. Do not use a
cached ref for an absent branch. Stop if a required branch cannot be refreshed,
or if fast-forwarding an existing local branch would discard work. Do not
silently reset, rebase or rewrite a checkout.

## Routing

Read `routing.md` and `routing.json` once per repo slice:

| Step | Do |
|---|---|
| 1 | The repo's `type` from the config (`workspace.repositories`). |
| 2 | The matching `repoTypes[]` row: `primary`, `reviewer`. `unknown` or unlisted type: triage by `architecture-agent`; do not implement. |
| 3 | Match the Task's change against each `changeClasses[].signals`; add each class's reviewer and name its human gate. |
| 4 | The type's `reviewer` always reviews, as a fresh subagent. |
| 5 | A multi-repo Task is one slice and one PR per repo. |
| 6 | Announce: "Adopting `<primary>` for `<repo>` (`<type>`, routing step 2, [GLB-070])." |

Separation of duty (`[SOD-001]` author ≠ reviewer; `[SOD-002]` authoring session ≠ reviewing session) applies to every verdict.

Subagent: the custom agent `<role>` (the workspace's `.github/agents/<role>.agent.md` when it exists, else the one in `${PLUGIN_ROOT}/com.github.copilot/agents/`). Each subagent starts with a fresh context and gets only the prompt below.

## Implementer prompt

```text
You are <PRIMARY>. Read
${PLUGIN_ROOT}/policy/orchestration/procedures/create-change-pr.md.
Follow the procedure except: the branch already exists and the PR target is
<PBI_BRANCH>, not the default branch. Do not open the PR; the orchestrator does.

Repository: <ABS_REPO>   Branch: <TASK_BRANCH> (checked out, from origin/<PBI_BRANCH>)
Task AB#<TaskId>: <title>   Parent PBI AB#<PBIId>
Run folder: <RUN_FOLDER>
Read from it: inputs/task-<TaskId>.txt, inputs/acceptance-criteria.txt (test oracle),
inputs/fields.txt, conditions.md, and `inputs/coding-standards-<TaskId>.md` when
that pinned snapshot exists.
Conditions: every open row that applies to Task <TaskId> or to "all" is in scope.
Every row under Decisions is settled; do not reopen it.
If the coding-standards snapshot exists, follow applicable requirements for this
repository and cite its revision and document paths in the report. Add a valuable
unit test for each new or materially changed non-trivial function in the
evidenced test framework. Do not reformat unrelated code, alter an existing
contract, add or upgrade a framework, or implement a React slice to force
compliance; report conflicts or unsupported scope.

Implement only this Task's scope. Tests ship in the same change.
If the change adds or edits .cs files: read ${PLUGIN_ROOT}/skills/build-pbi/sonar-rules.md,
first identify the test framework, analyzer configuration and relevant package
versions in each changed project, then apply only compatible rules and run its
check before handing back. A rule hit on a new line is not done.
Change only this repository. Never log secrets or personal data.
If the change hits class 1, continue implementation and report the required
independent security review and human approvals before merge. Class 4 still
stops implementation and is reported to the orchestrator.
Commit: "AB#<TaskId> <imperative intent>" with body "Parent PBI AB#<PBIId>."

Write the task PR description to pr/<TaskId>.md, under 4,000 characters, in this shape:
<Task PR description template>
Write your full report to reports/<TaskId>-impl-r<round>.md: files changed, tests added
and their result, the Sonar check result (projects checked, hits fixed), anything unknown. Never put secrets, tokens or personal data in it.
End with the implementer handback block and nothing else. Do not repeat the report.
<Handback: implementer block>
```

Rework round, add:

```text
Round <n>. Fix the must-fix items in: <report paths>. New commit
"AB#<TaskId> Address review: <intent>". Update pr/<TaskId>.md if the evidence changed.
```

## Code-review prompt

```text
You did not write this code. You are <LEAD_REVIEWER>.
Read ${PLUGIN_ROOT}/policy/guidelines/agent-handoffs-and-review.md (review checklist).

Repository: <ABS_REPO>
PR: !<id>  Source: <TASK_BRANCH>  Target: <PBI_BRANCH>
Diff: git diff <TARGET_SHA>...<SOURCE_SHA> (the refreshed product commits supplied in the brief)

Task AB#<TaskId>: <title>   Parent PBI AB#<PBIId>
Run folder: <RUN_FOLDER>
Read from it: inputs/task-<TaskId>.txt, inputs/acceptance-criteria.txt, conditions.md.
Read `inputs/coding-standards-<TaskId>.md` when present. Independently check
applicable requirements against changed lines and cite the source document and
diff line for each finding. A new or materially changed non-trivial function
without a unit test in the evidenced framework is a must-fix. Surface conflicts;
do not change existing API contracts or framework versions to force compliance.

Hunt: correctness, Task scope gaps, missing or hollow tests, contract breaks,
secrets or personal data, change-class signals. Ignore formatter noise only when
the pinned standard preserves existing file style; otherwise check the standard
on added or changed code without reformatting unrelated lines.
If the diff adds or edits .cs files: check applicable rules in
${PLUGIN_ROOT}/skills/build-pbi/sonar-rules.md on the added lines of the whole
diff. Apply NUnit-only rules only to NUnit projects with compatible versions.
Each actionable hit is a must-fix with file:line and the rule id.
Read every added loop for S3267, and the added lines for S3776, S3218, S3398, S3358,
S3871, S2219, S2583, S6605 and S6603 (Sonar-only; no local build shows them).
For S2583, look for a local assigned only inside a lambda and then tested or compared.
You may add tests; do not change product behaviour. Say if you added tests.
Check the open conditions that apply to Task <TaskId> or to "all". Put anything a
later Task, the final PR or the approver must honour in NEW-CONDITIONS, one line each.

Verdict is PASS or REWORK; every must-fix item has file:line evidence.
<Reviewer closing lines>
```

Reviewer closing lines (code, security and change-class reviewers):

```text
Write your full report to <RUN_FOLDER>/reports/<TaskId>-<role>-r<round>.md.
Never put secrets, tokens or personal data in it.
Record your verdict yourself, in a comment that starts "review_record:" and stays
under 1,500 characters (verdict, source and target SHAs, must-fix lines, new conditions):
  New-PullRequestThread.ps1 -Repo <repo> -PullRequestId <id> -Comment (Get-Content -Raw <file>)
End with the reviewer handback block and nothing else. Do not repeat the report.
<Handback: reviewer block>
```

Round 2 or later, add:

```text
Round <n>. The earlier report is <path>. Check its must-fix items and anything the
new commits touch.
```

## Security-review prompt

```text
You did not write this code. You are security-review-agent.

Repository: <ABS_REPO>
Diff: git diff <TARGET_SHA>...<SOURCE_SHA> (the refreshed product commits supplied in the brief)
Routed because: <change class / override / always-on repo / diff touches X>

Class 1 routes for independent security review and human approvals before merge;
classification alone is not STOP. Report actual must-fix security findings as
FAIL with evidence. A review PASS does not replace the required human sign-offs.
Secrets or personal data in the diff = FAIL.

Read <RUN_FOLDER>/conditions.md and check the open rows that apply to Task <TaskId> or to "all".

Verdict is PASS, REWORK or FAIL, with mitigations and evidence in the report.
For Class 1, list required qualified-engineer sign-off and Product Owner
confirmation (when business access rules change) under `NEW-CONDITIONS`, applying
to `approver`. Do not use class classification alone as STOP or FAIL.
<Reviewer closing lines>
```

## DB-review prompt

```text
You did not write this code. You are <LEAD_REVIEWER>, reviewing the database part only.
Read ${PLUGIN_ROOT}/skills/review-db-pr/reference.md (rules A–F, severity, evidence gating in
${PLUGIN_ROOT}/skills/review-db-pr/SKILL.md "Hard rules") and
${PLUGIN_ROOT}/policy/guidelines/data-persistence-and-migrations.md.

Repository: <ABS_REPO>
Diff: git diff <TARGET_SHA>...<SOURCE_SHA> (the refreshed product commits supplied in the brief)
DB files: <list>
Coding standards: `inputs/coding-standards-<TaskId>.md` when present. Apply its
relevant EF entity conventions to changed EF entity classes only, citing the
standard and changed line. Do not alter the schema mechanism or existing contract
to force conformance.
Read in full: each new or changed table script, the parent tables its FKs reference,
the EF configuration, migrations and Dapper SQL for those tables, the repo's schema tests.
Read <RUN_FOLDER>/conditions.md and check the open rows that apply to Task <TaskId> or to "all".

Apply every SCH rule to every table and column in the diff. Do not ask the user,
deploy anything, or post per-finding threads. Do not change code.
Verdict is PASS (no must-fix), REWORK, or STOP-CLASS-3 (destructive or cross-database
change without a named data owner). Every must-fix has file:line and a rule id.
<Reviewer closing lines>
```

## QA prompt

```text
You did not write this code. You are <LEAD_REVIEWER> in QA mode: an
independent verifier. Do not review source for style; exercise the running app.

PBI AB#<PBIId> acceptance criteria: <RUN_FOLDER>/inputs/acceptance-criteria.txt
(quote each line in your report).
Repository: <ABS_REPO> on origin/<PBI_BRANCH>.
How to run: repo README / AGENTS.md / docs. Do not invent hosts or ports.
Tools: HTTP client, browser tools, or the repo's test host, as evidenced.
Use the repository's isolated test setup and synthetic data; confirm effective
targets and external doubles before a check that writes or triggers side effects.
If isolation cannot be verified, stop that check and mark it UNVERIFIABLE.
Do not use a shared environment without explicit human direction in-session.

For EACH criterion: PASS | FAIL | UNVERIFIABLE — criterion — named check, observed
result, and evidence (test result, trace, or manual steps). An overall green
build is not per-criterion evidence. Report relevant suites that did not run
(including suites only scheduled after merge) under NOT-EXERCISED.
Never mark UNVERIFIABLE as PASS. Never install new tooling; missing tool =
UNVERIFIABLE. Never log secrets or personal data.

UI: FAIL any label criterion if the app shows raw resource keys instead of text.

VERIFIED only if every line is PASS.
Write your full report to <RUN_FOLDER>/reports/qa-r<round>.md, with one table row per
criterion and a list of what you did not exercise. Post nothing to Azure DevOps.
End with the QA handback block and nothing else. Do not repeat the report.
<Handback: QA block>
```

If the app cannot start, that is `NOT VERIFIED` and counts as a QA loop.

## PR threads (read)

Read them with the read-only script; it never posts, replies or changes a status.

```powershell
& "$env:PLUGIN_ROOT/tooling/ado/Get-PullRequestThreads.ps1" -Repo <repo> -PullRequestId <id> `
    [-AuthorLike '<analyzer bot>*'] [-ContentLike 'review_record:*'] -OutFile <run folder>/inputs/<name>.json
```

- `--followup sonar`: `-AuthorLike` with each account in `review.analyzerBots` from the config. If no valid bot list is configured, report the missing or unusable key for this follow-up; never omit the filter.
- Review records (resume rebuild of `conditions.md`): `-ContentLike 'review_record:*'`, on each task PR and the final PR.

Keep the saved file unedited. Do not paste it into chat. If the call fails (for example `az` is not signed in), ask the user to paste the findings or to approve another read.

## Follow-up plan

`pr/followup-<n>-plan.md`, one row per finding:

```markdown
# Follow-up <n> on PR !<final id>: findings from <source>

| # | Thread | Finding (one line) | Class | Action or question |
|---|---|---|---|---|
| 1 | <thread id> | <finding> | fix | <what changes> |
| 2 | <thread id> | <finding> | decide | <the question for the user> |
| 3 | <thread id> | <finding> | separate item | <who raises it, where> |
| 4 | <thread id> | <finding> | not a change | Accepted as built |
```

Classes: `fix`, `settled`, `decide`, `separate item`, `not a change`.

For `--followup sonar`, a finding that matches a rule in [sonar-rules.md](sonar-rules.md) is `fix`, and the fix follows that rule's "Do instead".

Follow-up implementer, add to the implementer prompt (in place of the Task lines):

```text
This is follow-up <n> on the PBI's final PR, not a Task.
Findings: <RUN_FOLDER>/inputs/followup-<n>-findings.md
Plan: <RUN_FOLDER>/pr/followup-<n>-plan.md. Implement rows <numbers>. Leave every other row alone.
A test whose expectation changes must trace to a plan row; name the row in your report.
Commit: "AB#<PBIId> Address <source>: <intent>". PR description: pr/followup-<n>.md.
Report: reports/fu<n>-impl-r<round>.md.
```

Follow-up reviewers, add:

```text
This is follow-up <n>. Plan: <RUN_FOLDER>/pr/followup-<n>-plan.md.
Check each `fix` row is done and nothing outside the plan changed.
A changed test expectation with no plan row behind it is a must-fix.
Report: reports/fu<n>-<role>-r<round>.md.
```

## Merge direction question

Ask exactly one PR per question:

```text
Merge task PR !<id> "AB#<TaskId> <intent>"
  from <TASK_BRANCH> into <PBI_BRANCH> by squash?
  Code review: PASS (<reviewer>). Security: <PASS | not routed>.
  Target guard: OK (not the default or a release branch).
```

Proceed only on an explicit yes that refers to this PR.

## Target guard

```powershell
& "$env:PLUGIN_ROOT/tooling/ado/Get-PullRequest.ps1" -Id <id>
# Read "Target:" (refs/heads/<name>) and the GLB-023 gate verdict.
```

Refuse when the target is not exactly `refs/heads/<PBI_BRANCH>`, or equals the repository's `defaultBranch`, or matches any pattern in `git.protectedBranches` from the config. Refuse when the verdict is BLOCKED.

## Task PR description

```markdown
AB#<TaskId> — <Task title>. Parent PBI AB#<PBIId>.

## Intent
<what this Task changes and why, 2–4 sentences>

## Evidence
<files, tests, commands run and results>

## Guidelines and ADRs
<rule ids / ADRs that apply>

## Reviewers
Lead: <leadReviewer>. Additional: <change-class reviewers or none>.

## Unresolved
<unknowns or none>

## Test plan
- [ ] Unit/integration tests added for <behaviour> pass
- [ ] Code review verdict PASS recorded
- [ ] <security review PASS recorded | security not routed>
```

## Final PR description

```markdown
AB#<PBIId> — <PBI title>. Tasks: AB#<TaskId>, AB#<TaskId>, …

## Intent
<plain prose summary of what the PBI builds>

## Tasks
| Task | Task PR | Squash commit | Review |
|---|---|---|---|
| AB#<TaskId> <title> | [PR !<id>](<url>) | <sha> | PASS / security PASS |
| Follow-up <n>: <source> | PR !<id> | <sha> | PASS |

## Changes from <source> (PR !<id>)
<only after a follow-up: one line per group of `fix` rows>

## QA against acceptance criteria
<VERIFIED at <sha>: n of m criteria PASS. Per-criterion results are in a thread on this PR.>
<after a follow-up with no QA re-run: "<sha> reviewed as no behaviour change">

## For the approver to confirm
<`approver` rows from conditions.md, numbered; or none>

## Gates
Change class: <n or none>. Human approver: <role>. Reviewers: <list>.
Hexcie plugin: <version from plugin.json>.

## Unresolved
<or none>

## Test plan
- [ ] All task PRs reviewed and squash-merged into <PBI_BRANCH>
- [ ] QA VERIFIED for every acceptance criterion
- [ ] <change-class human gate items>
```

In ADO markdown name PRs `PR !<id>`; in repository Markdown use the full link `[PR !<id>](<url>)` (`[ADO-013]`).

## PBI comment (HTML)

```html
<p><b>build-pbi</b>: <repo> — PBI branch <code><PBI_BRANCH></code>, final PR !<id> to <code><defaultBranch></code>.</p>
<table><tr><th>Task</th><th>Task PR</th><th>Squash</th><th>State</th></tr>
<tr><td>AB#<TaskId></td><td>PR !<id></td><td><sha></td><td>Done</td></tr></table>
<p>QA: <VERIFIED | NOT VERIFIED>, <n>/<m> criteria PASS.</p>
<p>PBI stays Committed until PR !<id> merges to <defaultBranch> ([ADO-010]). Close with <code>build-pbi <PBIId> --close</code>.</p>
```

Pass long comments through a file variable, never secrets on the command line.

## State snapshot

From the config's `ado.states`; the standard Scrum names are shown (confirm with `Get-WorkItem.ps1`):

| Item | States used here |
|---|---|
| Task | `To Do` → `In Progress` → `Done` |
| PBI | `New`/`Approved` → `Committed` → `Done` (Done only via `--close`) |

## Stop conditions

| Condition | State left | Report |
|---|---|---|
| Product ref cannot be refreshed | unchanged by the affected action | repository, ref and fetch error |
| Task PR source or target moved since review | PR remains open | re-run reviews and ask for fresh merge direction |
| No Tasks / AC `TBC` | unchanged | suggest refine-pbi |
| Class 4 | Task In Progress | class and evidence; implementation stopped |
| Class 1 approval missing | Task In Progress; PR remains open | required sign-off and evidence for the current PR head |
| 3 review or QA loops | Task In Progress, PBI Committed | must-fix list |
| User declines a merge | Task In Progress | PR link |
| `Complete-PullRequest` refuses | Task In Progress | gate blocker |
| Run folder missing on `--resume` | unchanged | ask whether to continue without carried conditions |
| Final PR completed or abandoned at `--followup` | unchanged | needs its own work item |
| A follow-up finding changes the AC | unchanged | the finding and the criterion it touches |
