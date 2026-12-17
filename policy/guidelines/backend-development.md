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

## Architecture, style and contracts

- [BE-011] `RECOMMENDED` Enforce dependency boundaries with project references
  where possible. Where they cannot express the rule, extend an architecture
  test to check the actual dependency (for example, reject a database context
  injected into a controller that may legitimately reference persistence
  types). Document narrow exceptions and catch stale ones as well as new
  violations. Do not prescribe a new layering model for an existing product.
- [BE-012] `RECOMMENDED` Make time-sensitive rules deterministic. Use the product's clock
  abstraction (for example, `TimeProvider` where supported) and drive expiry,
  retry and boundary cases with a controlled clock in tests.
- [BE-013] `RECOMMENDED` Follow the repository's style and toolchain. Read the applicable
  `.editorconfig`, analyzer settings, shared build properties and package
  versions. Extend the nearby pattern within those constraints; do not copy
  another application's formatter, package pins or naming wholesale.
- [BE-014] `RECOMMENDED` If the repository generates
  an API description or client, use its generator and drift check; do not
  hand-edit generated files. Update affected contract, architecture or
  data-flow docs in the same change. Coordinate with the consumer owner if
  regeneration or validation crosses an ownership boundary; the existing
  routing and approval gates still apply.
- [BE-015] `RECOMMENDED` For outbound operations with side effects, distinguish
  a confirmed rejection from a lost acknowledgement. A timeout does not prove
  the operation failed. Use bounded retries for retryable failures; when the
  outcome is unknown, reconcile it or use the receiver's documented deduplication
  guarantee before resending. Test both cases and assert the resulting state
  and number of sends.

## Anti-patterns

- A new ORM, DI container, mapper or validation library where the repository already
  standardises one.
- Swallowed exceptions, or ad hoc error shapes.
- Business logic or SQL in controllers.
