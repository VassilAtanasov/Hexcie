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
   approver before merge, in addition to the PR's configured policies.
3. The agent states the class in the PR and records its required human approval
   before merge. Class 1 classification alone does not stop implementation,
   testing, rework, or PR creation; its approval policy defines the independent
   technical review, engineering sign-off, and any Product Owner confirmation.

## Consequences

Gated changes are slower. Ungated changes keep full speed. A misclassified change
is a review finding.
