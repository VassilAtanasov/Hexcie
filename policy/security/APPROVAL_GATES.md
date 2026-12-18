# Approval gates

A change in any class below needs a human approval gate and a named accountable
reviewer before merge (`[GLB-021]`, `[HND-031]`). The agent identifies the class
in the PR description and records the required approval before merge.
([ADR-0001](../adr/ADR-0001-human-approval-gates.md))

| Class | Change | Reviewer role | Human gate |
| --- | --- | --- | --- |
| 1 | Cryptography, keys, secrets, authentication, authorisation | `security-review-agent` | A named, qualified engineer gives technical sign-off; the Product Owner confirms business access rules when they change |
| 2 | Shared library or shared contract (NuGet public API, message schema) | `architecture-agent` | Owner of each consuming team is named |
| 3 | Destructive or cross-database schema change | `data-engineer-agent` | Data owner approves |
| 4 | Production desired state (infrastructure, deployment config) | `platform-engineer-agent` | Agent stops at the PR; a human applies |
| 5 | Public API (external consumers) | `architecture-agent` | API owner approves |
| 6 | Branch, release or repository governance | `architecture-agent` | Repository owner approves |

A GitHub repository holds these approvals through branch protection and required
reviewers on the repository ([GH-006]). In Azure DevOps, the optional Hexcie config
keys `review.requiredReviewerGroups` and `review.dbReviewerGroup` name reviewer
groups when they are configured. If they are absent, do not guess a group. The
named human approvals above and the PR host's branch policies still apply.

Class 1 gates **merge**, not implementation. The agent may implement, test, and
open a PR without prior Class 1 approval, within the existing security rules.
Route the change for independent security review and record the named, qualified
engineer's technical sign-off on the reviewed PR head. If business access rules
change, also record the Product Owner's confirmation of who should have access
and what they may see or do; this is business confirmation, not technical
sign-off. Missing approval holds the PR open. A security finding that requires
a fix is not waived by approval.

## What the agent may do inside a gate

- Prepare the change, the PR and the evidence.
- Ask the human for the specific approval, naming the PR and the class.
- Never approve, complete or auto-complete a PR in a class without that human's
  in-session direction (`[GLB-024]`).
