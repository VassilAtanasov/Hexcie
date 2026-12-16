---
id: testing-and-quality
title: Testing and quality
appliesTo: [backend-service, worker-service, nuget-package]
ruleIdPrefix: TST
---

# Testing and quality

- [TST-001] `MANDATORY` Every behaviour change ships with tests at the level the
  repository already uses (unit, integration, BDD scenario).
- [TST-002] `MANDATORY` Tests use mocks, fakes or containers for external services;
  they never call a real third-party or shared environment endpoint unless a human
  directs that run in-session.
- [TST-003] `MANDATORY` Test data contains no real secrets, keys, tokens or personal
  data.
- [TST-004] `MANDATORY` Never weaken, skip or delete an existing test to make a change
  pass. A failing test is a signal.
- [TST-005] `RECOMMENDED` One test per behaviour, named for the behaviour. Arrange,
  act and assert are visible in the test body.
- [TST-006] `RECOMMENDED` Run the affected tests locally before opening a PR and
  state in the PR which ran and what passed.
- [TST-007] `MANDATORY` When the repository has a configured coding-standards
  profile, apply `[STD-005]` to every new or materially changed non-trivial
  function. Use the evidenced test framework; do not treat an integration or BDD
  test as a replacement for the required unit test.

## Match the test to the risk

- [TST-008] `RECOMMENDED` Exercise real business rules in unit tests with
  deterministic inputs. Use doubles
  at boundaries rather than mocking the behaviour the test is meant to prove.
- [TST-009] `RECOMMENDED` Use the repository's integration harness with a
  disposable instance of the actual database engine for behaviour such as
  collation, constraints, transaction boundaries or migrations. An in-memory
  fake cannot prove those properties. If the release uses generated SQL, test
  that script with the release's batch boundaries, not just the ORM migration
  API. For an idempotent script, apply it twice and verify the resulting
  schema and data. This does not grant permission to run migrations.
- [TST-010] `RECOMMENDED` Use the existing end-to-end harness for critical journeys crossing
  components. Run the real components that matter to the criterion, isolate
  external systems, and use synthetic data. Map each criterion to the test or
  manual check that actually proves it; update an existing traceability
  document when coverage changes.
- [TST-011] `RECOMMENDED` Use the repository's existing gates. If it has coverage
  floors, do not lower them to make a PR pass. If a suite runs only after merge,
  do not infer it passed from PR CI: report which checks ran, which did not,
  and what evidence is still needed.
- [TST-012] `RECOMMENDED` For isolated test runs, verify the effective database
  target and external service doubles after host configuration, before any
  migrations, writes or message sends. Stop if isolation cannot be verified;
  a test environment name alone is not evidence. `[TST-002]` still applies.
