# Procedure: create a change PR

1. Resolve the default branch from the config (`[GLB-002]`); fetch it.
2. Create a feature branch from it, named per `[GLB-031]`.
3. Make the change with its tests. Build, run the affected tests, run the analyzers.
4. Commit with a message that says why. Run the leak scan if the repository has one.
5. Push the branch (never a protected branch, `[GLB-003]`).
6. Open the PR with `ado/New-PullRequest.ps1`, description from
   [`../../templates/pr-description.template.md`](../../templates/pr-description.template.md)
   (`[ADO-004]`).
7. Link the work items with `ado/Set-WorkItemPullRequestLink.ps1` (`[ADO-003]`).
8. Hand off to the reviewer role with a packet (`[HND-010]`).
