# ADR-0001: Human approval gates by change class

- Status: Accepted
- Date: 2026-12-15

## Context

Coding agents can produce and propose changes quickly. Some changes have a blast
radius that one reviewer, or one agent, should not carry: secrets and auth, shared
libraries, destructive schema, production state, public APIs and repository
governance.

## Decision

1. All agent output is a proposal (a branch and a PR).
2. The six change classes in `security/APPROVAL_GATES.md` each need a named human
   approver before final merge, in addition to the PR's configured policies.
3. For `build-pbi`, the agent carries class approvals to the final PBI PR.
   They do not block implementation, Task PR merges into the PBI branch, or
   opening the final PR. Independent reviews and must-fix findings remain
   Task PR gates. Production changes are still applied only by a human.

## Consequences

Gated changes are slower. Ungated changes keep full speed. A misclassified change
is a review finding.
