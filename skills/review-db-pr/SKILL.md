---
name: review-db-pr
description: >-
  Reviews the database part of one Azure DevOps pull request: EF Core
  migrations and model configuration, DACPAC or versioned .sql scripts, LINQ
  queries, and Dapper repositories. Checks the change against Hexcie's data
  rules, schema conventions, deployment safety, T-SQL quality and EF Core /
  Dapper query anti-patterns, shows evidence-cited findings, posts one PR
  thread per finding on the user's yes, and offers a fix branch into the PR's
  source branch on the user's yes. Use when the user says review-db-pr, review
  the DB changes in PR <id>, or wants .sql or migration changes checked before
  pushing (for example review-db-pr 42).
---

> `${PLUGIN_ROOT}` below is the Hexcie plugin folder: the folder that holds `plugin.json`, two levels above this file. In PowerShell, set `$env:PLUGIN_ROOT` to it before running a Hexcie script.

# Review DB PR

Hexcie review of the **database part** of one PR, so the DB reviewer group (`review.dbReviewerGroup` in the config) and the class 3 data gate are not where these problems are first met. **Not** a Hexcie role definition, and **not** a replacement for the human DB reviewers' approval, `security-review-agent`, or the class 3 gate (`DAT-003`, `${PLUGIN_ROOT}/policy/security/APPROVAL_GATES.md`).

Announce before acting (`[GLB-070]`): Hexcie, session **review-db-pr**, operating as the lead reviewer resolved from `${PLUGIN_ROOT}/policy/orchestration/routing.json` for the PR's repo type (for example `backend-quality-agent` for `backend-service`), with `data-engineer-agent` added when the diff is destructive or crosses databases, and `security-review-agent` when it touches encrypted or sensitive columns. Resolve at run time; never cache routing here.

## When to use

- The user names a PR to review for DB changes (`review-db-pr 42`).
- Before the first push of a branch with `.sql` changes (`review-db-pr --local`).
- build-pbi step 7 runs this checklist as its DB reviewer when a task diff has DB files ([Inside build-pbi](#inside-build-pbi)).

Not for: designing the schema (refine-pbi), tuning a live database, or stores other than SQL Server (PostgreSQL gets the EF, Dapper and consistency checks only; say so in the report).

## Hard rules

- **Findings first, writes on a yes.** Show the findings table in chat. Post PR threads only after the user says yes to posting, and open a fix branch only after a separate yes to fixing. Each yes covers that PR and that round only.
- **Evidence or it is a note.** Every finding names `file:line` in the diff and a rule id from [reference.md](reference.md) (`DAT-*`, `SCH-*`, `SQL-*`, `EF-*`, `DAP-*`, `CON-*`) or a policy citation. A finding without both is a `note`.
- **Evidence gating.** A missing `HasIndex` does not prove a missing index: read the schema source (scripts or migrations). A load-mutate loop with one `SaveChanges` is not N+1. `AsNoTracking` matters only for tracked entity results. If nothing is wrong, say so; do not pad.
- **Coding standards.** If the repository configures `codingStandards`, resolve its pinned source with `Get-HexcieCodingStandardsProfile` before posting threads or opening a fix branch, and save it under the run folder's `inputs/`. Apply only relevant DB/model requirements; report conflicts without changing the existing contract or schema mechanism. No profile preserves current behavior.
- If a configured source cannot be read, a read-only review may still report partial findings, explicitly marked as standards-incomplete. Do not claim conformance or post findings/open a fix branch until the profile is resolved.
- **An existing table is not a licence** (`SCH-*`). Flag the new code even when an older table has the same shape; name the older table as existing drift in a note.
- **Unknown stays unknown** (`[GLB-012]`). Where a convention is not in reference.md, read the repository's existing tables first; ask the user only if they do not settle it.
- **Never echo secrets, keys, connection strings or personal data** found in the diff (`[GLB-040]`). Cite `file:line` only; route to `security-review-agent`.
- **Other people's threads.** Never reply on, resolve or close a thread this skill did not open. Never reply on the analyzer bot (`review.analyzerBots` in the config) or another bot's thread.
- **Never deploy** a DACPAC or apply a migration to a shared environment. A scratch local catalog is allowed only on the user's yes ([Verify](#4-verify-optional)).
- **Never merge**, arm auto-complete, or push to a default, release or environment branch (`[GLB-003]`, `[GLB-024]`).
- Resolve `ado/*` and `github/*` script names from `${PLUGIN_ROOT}/tooling/README.md` at time of use.
- **Repository host** (`[GH-001]`). Work items are always Azure DevOps (`ado/` scripts). For each repository, read `host` from the config (`workspace.repositories[]`): `ado` → PR scripts from `tooling/ado/`; `github` → the same-named scripts from `tooling/github/`, which all take `-Repo` (so `Get-PullRequest.ps1 -Repo <repo> -Id <id>`, `Complete-PullRequest.ps1 -Repo <repo> -Id <id> …`, `Set-WorkItemPullRequestLink.ps1 -Repo <repo> -PullRequestId <id> -WorkItemId …`). On GitHub: refer to a PR as `#<number>` or its URL (`[GH-005]`) where this skill says `PR !<id>`; a PR's done state is `merged` where this skill says `completed`; checks are GitHub Actions and other check runs (`github/Get-PullRequestChecks.ps1`); a thread this skill closes is resolved with `-Status resolved`; there is no auto-complete. The parameter map is in `${PLUGIN_ROOT}/tooling/README.md#azure-devops-and-github`.

## Inputs

| Input | Use |
|---|---|
| PR id or URL | Azure DevOps: `Get-PullRequest.ps1 -Id <id> *>&1 \| Out-String`; GitHub (a `github.com/<owner>/<name>/pull/<n>` URL, or a GitHub repo from the config with a number): `github/Get-PullRequest.ps1 -Repo <owner/name or config name> -Id <n>` → repo, source, target, head SHA, status |
| `--local` | working tree and branch diff against `origin/<defaultBranch>` from the config (`workspace.repositories`) |
| `--round <n>` | re-review after fixes; read the earlier report and check its findings plus the new commits |
| optional PBI/Task id | intent and AC, via `Get-WorkItem.ps1` |

If the PR is not `active`, stop and say so.

## Workflow

Copy and track:

```
review-db-pr <PR>:
- [ ] Resolve repo, type, default branch, roles; announce
- [ ] Resolve and snapshot the configured standards profile, if any
- [ ] Select the DB file set (stop if empty)
- [ ] Read the context around each changed object
- [ ] Check A–F from reference.md
- [ ] (optional, on yes) Build + scratch-catalog verify
- [ ] Report file + findings table in chat
- [ ] (on yes) Post one thread per finding
- [ ] (on yes) Fix branch → PR into the source branch; re-review the delta
```

### 1. Resolve

Repo, repo type and `defaultBranch` from the config (`workspace.repositories`, `[GLB-002]`). Lead reviewer and change classes from `${PLUGIN_ROOT}/policy/orchestration/routing.json` (routing.md steps 1 to 4). Class 3 applies when the diff is destructive or crosses databases. State the role and its basis.

Run folder: `.hexcie/review-db-pr/<PR>/` at the workspace root (`workspace.root`), beside build-pbi's run folders (`--local`: `.hexcie/review-db-pr/local-<branch>/`). Never commit it.

If the repository has a configured coding-standards profile, resolve it at its
pinned commit and save the snapshot as `inputs/coding-standards.md`. The DB review,
any findings posted after the user's yes, and any separately approved fix branch
must use that same snapshot. A missing, changed, or unreadable configured source
blocks writes; do not refresh it silently.

### 2. Select the DB file set

From `git diff --name-status origin/<target>...origin/<source>` (`--local`: `origin/<defaultBranch>...HEAD` plus uncommitted changes):

- **Schema:** `**/*.Db/**`, `**/*.sql`, `**/*.sqlproj`, `*.refactorlog`, publish profiles, `**/Migrations/**`.
- **EF Core:** `DbContext` types, `IEntityTypeConfiguration<>`, `OnModelCreating`, LINQ over `DbSet<>`, `FromSql*`/`ExecuteSql*`/`ExecuteUpdate`/`ExecuteDelete`.
- **Dapper/ADO:** `Query*`/`Execute*` calls, `CommandDefinition`, SQL string literals, embedded `.sql` resources.
- **Tests:** schema tests over scripts or the model, SQLite or in-memory schema copies.

Empty set: report "no DB changes" and stop.

### 3. Read the context, then check

Read each new or changed table script or migration in full, the parent tables its FKs reference, the EF configuration and Dapper SQL for the same tables, and the repo's script tests. Then apply [reference.md](reference.md) in order:

- **A. Policy rules and schema conventions:** `DAT-001..007`, `SCH-001..004`.
- **B. Deployment safety:** `SQL-D*`.
- **C. T-SQL quality and security:** `SQL-Q*`, `SQL-S*`.
- **D. EF Core:** `EF-*`, only when EF is in the set.
- For changed EF entities, also apply `EF-13` when the configured standards
  snapshot documents entity or key conventions. Do not apply entity-class rules
  to SQL-only changes.
- **E. Dapper:** `DAP-*`, only when Dapper is in the set.
- **F. Consistency and tests:** `CON-*`.

Apply every `SCH` rule to **every** table and column in the change; a human reviewer often flags only one example per rule.

### 4. Verify (optional)

Ask once: "Build the schema and deploy it to a scratch local database to check FK names and index coverage?" On yes: build the `.sqlproj` and publish it, or run the EF migrations, against a new local database named `SCRATCH_<Repo>_<PR>`, run the [verify query](reference.md#verify-query), then drop the database. On no or failure, record "not verified at runtime" in the report.

### 5. Report

Write `<run folder>/report-r<round>.md` in the [report format](reference.md#report-format), then show the user the verdict line and the findings table. `VERDICT: PASS | REWORK | STOP-CLASS-3`. `STOP-CLASS-3` when a destructive or cross-database change has no named data owner or class 3 approver in the PR description.

Then ask, and wait:

> Post these <n> findings to PR !<id> as one thread each? (yes / only must-fix / no)

### 6. Post (on yes)

One thread per finding with `New-PullRequestThread.ps1 -Repo <repo> -PullRequestId <id> -Comment <text>` in the [thread format](reference.md#thread-format), plus one summary thread that starts `review_record:` (verdict, head SHA, counts, under 1,500 characters). Record each thread id in the report. The sanctioned script opens PR-level threads; it has no file or line anchor today, so the first line of each thread names `file:line`. Do not hand-roll `az rest` calls to anchor them.

On a later round, close the threads this skill opened whose finding is fixed (`Set-PullRequestThreadStatus.ps1 -Status fixed`), and leave the rest active. On GitHub these findings are conversation comments, which cannot be resolved: reply `Fixed in <sha>` on each with `github/Add-PullRequestThreadComment.ps1` instead.

### 7. Fix (on a separate yes)

Ask, and wait:

> Open a fix branch for the <n> must-fix (and <m> should-fix) findings, with a PR into `<source branch>`?

On yes:

1. `Get-PullRequest.ps1 -Id <id> *>&1 | Out-String`: if the PR is no longer `active`, stop; offer a new small PR against the default branch instead.
2. `git fetch origin`; create `<source branch>-dbfix-<n>` from `origin/<source branch>`.
3. Dispatch the resolved **primary** (for example `backend-software-agent`) as a fresh subagent with the report path. It fixes only the listed findings, updates EF configuration, Dapper SQL and test schemas to match (`CON-1`), adds or extends script tests (`CON-2`), and builds and runs the repo's tests. The reviewing session does not write the fix.
4. Commit with subject `AB#<id> Fix DB review findings: <short list>`, using the work-item id the source PR's commits use, and push with `git push -u origin <fix branch>`. If the push output says `[new branch]` for a branch that should already exist, stop.
5. `New-PullRequest.ps1 -Repo <repo> -Source <fix branch> -Target <source branch> -Title "DB review fixes for PR !<id>" -Description <file>` (under 4,000 characters: findings fixed, rule ids, test result).
6. Re-review the fix PR from step 2 with `--round <n+1>` in a fresh subagent, and report both PR links. Merging the fix PR is the user's, or `[GLB-024]` on their explicit direction for that PR.

## Inside build-pbi

When build-pbi step 7 finds DB files in the task diff, it launches one more fresh reviewer with the prompt in build-pbi's reference.md (DB-review prompt). That reviewer applies this skill's [reference.md](reference.md) A–F to the task PR diff, does not ask the user, posts nothing but its own `review_record:` thread, and hands back the build-pbi reviewer block. Fixes go through build-pbi's rework loop, not step 7 here.

For a Task PR into the PBI branch, missing Class 3 approval or an unnamed data
owner is a condition for the final PR, not `STOP-CLASS-3`. Report real DB
safety findings as `REWORK`. The standalone verdict rules above are unchanged.

## Stop conditions

- Findings shown and the user has answered the post and fix questions, or declined them.
- The PR is not active, the DB file set is empty, or `STOP-CLASS-3` (report the missing owner or gate).
- Two `MANDATORY` rules conflict, or an `unknown` convention decides the verdict: ask the user.
