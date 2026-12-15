# ADR-0004: A complete test plan is a merge precondition

- Status: Accepted
- Date: 2026-12-15

## Context

Green CI says the tests that exist pass. It does not say the change was tested
against its acceptance criteria.

## Decision

1. Every PR description carries a test plan as a checklist.
2. Items an agent or CI can verify are checked by them, with the evidence line.
3. Items that need judgement are confirmed by the accountable reviewer.
4. A PR with an unchecked item is not merged (`[HND-033]`). `ado/Get-PullRequest.ps1`
   reports unchecked items as advisory beside the mechanical gate.

## Consequences

PR descriptions grow a little. Merges stop depending on memory.
