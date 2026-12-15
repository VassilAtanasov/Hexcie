---
id: backend-development
title: Backend development (.NET)
appliesTo: [backend-service, worker-service, nuget-package]
ruleIdPrefix: BE
---

# Backend development (.NET)

Applies to .NET services, workers and libraries.

For a repository with an optional standards profile, also follow
[`coding-standards.md`](coding-standards.md). Profile requirements do not silently
change existing public contracts or the approval gates below.

- [BE-001] `MANDATORY` Match the host bootstrap, error handling and response shape the
  repository already uses. Do not add per-controller exception handling that bypasses
  the global handler.
- [BE-002] `MANDATORY` Use the shared libraries the repository already depends on for
  hosting, auth, logging, messaging and data access instead of re-implementing them.
- [BE-003] `RECOMMENDED` Keep controllers and endpoints thin: bind, validate, dispatch.
  Domain logic lives in the domain or application layer; I/O lives in infrastructure.
- [BE-004] `RECOMMENDED` Follow the existing application-layer shape (for example
  MediatR handlers with validators) rather than introducing a second pattern.
- [BE-005] `MANDATORY` Use `async`/`await` end to end for I/O and flow the
  `CancellationToken` through every layer. Never block on `.Result` or
  `.GetAwaiter().GetResult()`.
- [BE-006] `MANDATORY` Never log a request query string, a secret, a token or personal
  data. Where a URL is logged, log its path only.
- [BE-007] `RECOMMENDED` Log through `ILogger<T>` with message templates and named
  placeholders, not string interpolation. Catch an exception only where you can add
  context or recover; otherwise let it reach the global handler.
- [BE-008] `RECOMMENDED` Enable nullable reference types in new projects and do not
  add `!` suppressions to silence warnings.
- [BE-009] `RECOMMENDED` Read configuration through typed options
  (`IOptions<T>`) validated at start-up, not through scattered `IConfiguration` reads.
- [BE-010] `MANDATORY` Code you add or change passes the repository's analyzers
  (Roslyn, Sonar) with no new warnings on added lines.

## Anti-patterns

- A new ORM, DI container, mapper or validation library where the repository already
  standardises one.
- Swallowed exceptions, or ad hoc error shapes.
- Business logic or SQL in controllers.
