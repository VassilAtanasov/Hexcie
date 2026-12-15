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
