# Approval gates

A change in any class below needs a human approval gate and a named accountable
reviewer before merge (`[GLB-021]`, `[HND-031]`). The agent identifies the class in
the PR description and stops for the human. ([ADR-0001](../adr/ADR-0001-human-approval-gates.md))

| Class | Change | Reviewer role | Human gate |
| --- | --- | --- | --- |
| 1 | Cryptography, keys, secrets, authentication, authorisation | `security-review-agent` | Security owner approves |
| 2 | Shared library or shared contract (NuGet public API, message schema) | `architecture-agent` | Owner of each consuming team is named |
| 3 | Destructive or cross-database schema change | `data-engineer-agent` | Data owner approves |
| 4 | Production desired state (infrastructure, deployment config) | `platform-engineer-agent` | Agent stops at the PR; a human applies |
| 5 | Public API (external consumers) | `architecture-agent` | API owner approves |
| 6 | Branch, release or repository governance | `architecture-agent` | Repository owner approves |

A GitHub repository holds these approvals through branch protection and required
reviewers on the repository ([GH-006]). The reviewer groups that hold these approvals in Azure DevOps come from the config
(`review.requiredReviewerGroups`, `review.dbReviewerGroup`).

## What the agent may do inside a gate

- Prepare the change, the PR and the evidence.
- Ask the human for the specific approval, naming the PR and the class.
- Never approve, complete or auto-complete a PR in a class without that human's
  in-session direction (`[GLB-024]`).
