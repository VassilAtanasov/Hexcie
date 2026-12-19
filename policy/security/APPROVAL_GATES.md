# Approval gates

A change in any class below needs a human approval gate and a named accountable
reviewer before merge to the final destination (`[GLB-021]`, `[HND-031]`).
In `build-pbi`, the final PR into the default branch is where these approvals
are raised and recorded. Pending class approvals do not block implementation,
review, Task PR merges into the PBI branch, or opening the final PR. Outside
`build-pbi`, record approvals on the change's destination PR before merge.
([ADR-0001](../adr/ADR-0001-human-approval-gates.md))

| Class | Change | Reviewer role | Human gate |
| --- | --- | --- | --- |
| 1 | Cryptography, keys, secrets, authentication, authorisation | `security-review-agent` | A named, qualified engineer gives technical sign-off; the Product Owner confirms business access rules when they change |
| 2 | Shared library or shared contract (NuGet public API, message schema) | `architecture-agent` | Owner of each consuming team is named |
| 3 | Destructive or cross-database schema change | `data-engineer-agent` | Data owner approves |
| 4 | Production desired state (infrastructure, deployment config) | `platform-engineer-agent` | A human approves before final merge and applies the change; the agent never applies it |
| 5 | Public API (external consumers) | `architecture-agent` | API owner approves |
| 6 | Branch, release or repository governance | `architecture-agent` | Repository owner approves |

A GitHub repository holds these approvals through branch protection and required
reviewers on the repository ([GH-006]). In Azure DevOps, the optional Hexcie config
keys `review.requiredReviewerGroups` and `review.dbReviewerGroup` name reviewer
groups when they are configured. If they are absent, do not guess a group. The
named human approvals above and the PR host's branch policies still apply.

For Class 1, route the change for independent security review and record the
named, qualified engineer's technical sign-off on the final PR head. If business access rules
change, also record the Product Owner's confirmation of who should have access
and what they may see or do; this is business confirmation, not technical
sign-off. Missing approval holds the final PR open. A security finding that requires
a fix is not waived by approval.

## What the agent may do inside a gate

- Prepare the change, the PR and the evidence.
- Ask the human for the specific approval, naming the PR and the class.
- Never self-approve. Any agent-performed merge or auto-complete still requires
  specific in-session human direction (`[GLB-024]`) and passing host policies.
