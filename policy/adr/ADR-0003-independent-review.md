# ADR-0003: Review runs in a fresh context that wrote none of the change

- Status: Accepted
- Date: 2026-12-15

## Context

An agent that wrote a change reviews it with the same assumptions it wrote it with,
and tends to confirm them.

## Decision

1. Every change PR gets a review by a separate agent session that starts with no
   authoring context: the diff, the Task, the handoff packet and policy only.
2. The author never records a verdict on its own work (`[SOD-001]`, `[SOD-002]`).
3. A change in an approval class also gets the class's reviewer role.
4. The reviewer writes its full report to a file and returns a fixed short block:
   verdict, conditions, report path.

## Consequences

Each PR costs one more agent session. Reviews catch what the author normalised.
