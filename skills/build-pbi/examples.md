# Example: PBI 1234

Illustrative run for PBI 1234. The repo, Task IDs, titles and states below are placeholders; read the real ones with `Get-WorkItem.ps1 -Id 1234` and `Get-WorkItemChildren.ps1 -Id 1234` before relying on them.

Invoke: `build-pbi 1234`

## Resolved at run time

| Item | Value |
|---|---|
| Repo | from PBI Scope; confirm in source |
| `type`, `defaultBranch` | from the config (`workspace.repositories`) |
| Primary / lead reviewer | from `routing.json` `repoTypes` (e.g. `backend-software-agent` / `backend-quality-agent` for `backend-service`) |
| Change class | from `policy/security/APPROVAL_GATES.md`; e.g. class 5 (public API) unions in its reviewers and human gate; security routed if auth is touched |
| PBI branch | `feature/1234-<pbi-slug>` |

## Sequence

```text
product repository    fetch origin/<configured default branch>
PBI 1234            → Committed (ADO-009 bar met)
Task <T1>             → In Progress, assigned to you
  branch  feature/1234-<pbi-slug>-<T1> from origin/PBI branch
  commit  AB#<T1> <task title>
  PR !A   → feature/1234-<pbi-slug>
  review  lead reviewer PASS; security-review-agent PASS (if routed)
  ask     "Merge task PR !A … by squash?"  → yes
  merge   Complete-PullRequest -HumanDirected -Squash -DeleteSourceBranch
Task <T1>             → Done
Task <T2>             → In Progress
  branch  …-<T2> from origin/PBI branch (includes <T1> squash)
  commit  AB#<T2> <task title>
  PR !B   → review REWORK (missing test) → fix → PASS
  ask     "Merge task PR !B … by squash?"  → yes
Task <T2>             → Done
QA on PBI branch      → every AC line PASS → VERIFIED
Final PR !C           feature/1234-<pbi-slug> → <defaultBranch>, ready for review
PBI 1234            stays Committed; comment with Task/PR/SHA table
```

Every subagent above writes its report under `.hexcie/build-pbi/1234/reports/` and hands back a short block; the ledger and conditions files sit beside it.

### Checkpoint and resume

All Tasks run in one session. If the user stops the build after the third merge:

```text
Task <T3>             → Done
checkpoint            ledger.md written
stop (user)           fresh session: build-pbi 1234 --resume, to continue with Task <T4>
```

New session, `build-pbi 1234 --resume`:

```text
product refs refreshed; routing resolved again
reconcile             <T1>–<T3> merged; <T4> not started
Task <T4>             → In Progress …
```

### Follow-up on the final PR

A reviewer comments on PR !C. `build-pbi 1234 --followup "<reviewer name>"`:

```text
collect               threads → inputs/followup-1-findings.md
plan                  5 fix, 1 decide, 1 separate item, 3 not a change
ask                   the one `decide` row → answer recorded as D-00n
branch                feature/1234-<pbi-slug>-fu-1
commit                AB#1234 Address <reviewer name>: <intent>
PR !D                 → PBI branch; reviews PASS; "Merge PR !D … by squash?" → yes
QA                    re-run on the new head → VERIFIED
PR !C                 description updated; QA thread posted and closed
```

Human reviews and merges PR !C, then:

`build-pbi 1234 --close` → confirms PR !C completed into `<defaultBranch>` → PBI `Done`.
