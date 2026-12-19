---
id: agent-handoffs-and-review
title: Agent handoffs and review
appliesTo: [all]
ruleIdPrefix: HND
---

# Agent handoffs and review

## Handoff packet

- [HND-010] `MANDATORY` Every handoff between roles carries a packet: intent, target
  repository and bounded context, the branch or PR so far, evidence gathered, open
  assumptions and unknowns, and what the receiver must return.
- [HND-011] `MANDATORY` The receiver checks the packet and returns work that lacks a
  required input instead of guessing it.
- [HND-013] `RECOMMENDED` Record the handoff chain in the PR description.

## Review checklist

A reviewer checks every item and records a verdict per item.

- [HND-020] `MANDATORY` Evidence: claims trace to source or an ADR; unknowns are
  flagged.
- [HND-021] `MANDATORY` Scope: one repository and context.
- [HND-022] `MANDATORY` Conformance: applicable rules followed, or a deviation
  recorded as drift. When the target repository has a configured
  `codingStandards` profile, check its pinned snapshot and cite applicable source
  documents for findings.
- [HND-023] `MANDATORY` Security floor: no secrets or clear-text sensitive data;
  class 1 changes receive independent `security-review-agent` review, with the
  human sign-offs recorded before final merge. Class 1 alone does not block implementation.
- [HND-024] `MANDATORY` Contracts: API and message contract changes are additive, or
  versioned with the producer and consumer owners named.
- [HND-025] `MANDATORY` Tests: a behaviour change ships with tests at the
  repository's existing level; no test is weakened, skipped or deleted to go green.
- [HND-026] `MANDATORY` Release safety: correct target branch; no direct push to a
  protected branch.

## Authority

- [HND-030] `MANDATORY` All agent output is a proposal. Humans hold merge and deploy
  authority, except the directed merge in `[GLB-024]`.
- [HND-031] `MANDATORY` A change in an approval class needs the human gate and named
  reviewer at the final merge as defined in
  [`../security/APPROVAL_GATES.md`](../security/APPROVAL_GATES.md).
- [HND-033] `MANDATORY` A merge waits until the PR's test plan is complete: items an
  agent or CI can verify are checked by them, items that need judgement are
  confirmed by the accountable reviewer. ([ADR-0004](../adr/ADR-0004-test-plan-before-merge.md))

## Separation of duty

- [SOD-001] `MANDATORY` The role that authored a change does not review it.
- [SOD-002] `MANDATORY` A reviewer starts from a fresh context with no authoring
  history, reads the diff and the packet, and records its own verdict. The author
  never records a verdict on its own work. ([ADR-0003](../adr/ADR-0003-independent-review.md))

## Escalation

- [HND-040] `MANDATORY` Escalate to a human when a required input is missing, an
  unknown blocks a safe decision, two `MANDATORY` rules conflict, or a change would
  cross a gate the agent cannot satisfy.
- [HND-041] `MANDATORY` `unknown` means ask, never choose freely.
