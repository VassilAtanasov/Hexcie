---
id: data-persistence-and-migrations
title: Data persistence and migrations
appliesTo: [backend-service, worker-service, nuget-package]
ruleIdPrefix: DAT
---

# Data persistence and migrations

- [DAT-001] `MANDATORY` Deliver schema changes the way the repository already does
  (EF Core migrations, a DACPAC project, or versioned SQL scripts). Never mix two
  mechanisms for one database.
- [DAT-002] `MANDATORY` A service reads and writes only its own database.
- [DAT-003] `MANDATORY` A schema change is backward compatible with the version of the
  service still running during deployment: add, then migrate, then remove in a later
  release. A destructive change needs the class 3 gate.
- [DAT-004] `MANDATORY` Sensitive fields are encrypted or hashed at rest as the
  repository already does it.
- [DAT-005] `MANDATORY` SQL built from input is parameterised (EF Core, Dapper
  parameters). Never concatenate input into SQL.
- [DAT-006] `RECOMMENDED` Store timestamps in UTC; keep audit columns where the table
  already has them.
- [DAT-007] `RECOMMENDED` A new query on a large table states the index it uses, or
  adds one in the same change.
