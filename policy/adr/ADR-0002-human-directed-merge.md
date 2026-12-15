# ADR-0002: An agent merges only when a human directs that merge

- Status: Accepted
- Date: 2026-12-15

## Context

Long builds produce many intermediate PRs (one per Task into a backlog-item
branch). Asking a human to click merge on each is slow; letting an agent merge on
its own removes the human from the loop.

## Decision

1. An agent may execute a merge, or arm auto-complete, only when a human directs
   that specific action in the current session, naming the PR.
2. Direction is per PR and per action. An earlier blanket "go" is not direction, and
   direction recorded in a previous session does not carry over.
3. Every configured check must pass (`[GLB-023]`); the agent never bypasses policy.
4. An agent never merges into a default, release or environment branch, even when
   directed; those merges are a human's.
5. `ado/Complete-PullRequest.ps1` and `ado/Set-PullRequestAutoComplete.ps1` refuse to
   run without `-HumanDirected`. The switch records the caller's assertion; a script
   cannot verify a human's intent.

## Consequences

Task PRs into a backlog-item branch can be merged by the agent with a one-line yes;
the final PR to the default branch is always merged by a person.
