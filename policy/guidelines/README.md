# Guidelines

Concern guidelines apply by topic; repo-type guidelines apply by the kind of
repository. `global.md` applies to everything and wins on conflict.

## Rule strength

| Marker | Meaning |
| --- | --- |
| `MANDATORY` | Must be followed. A deviation needs a `KNOWN_DRIFT` entry linked to an ADR, approved by a human. |
| `RECOMMENDED` | The default. Deviate only with a stated reason in the PR. |
| `ADVISORY` | Good practice; use judgement. |

## Rule ids

Every rule has a stable id: a prefix for its file and a number. An id is never
reused; a retired rule keeps its id with a note saying why.

| Prefix | File |
| --- | --- |
| `GLB` | [`global.md`](global.md) |
| `HND`, `SOD` | [`agent-handoffs-and-review.md`](agent-handoffs-and-review.md) |
| `ADO` | [`azure-devops-integration.md`](azure-devops-integration.md) |
| `GH` | [`github-integration.md`](github-integration.md) |
| `ENV` | [`agent-environment-and-tooling.md`](agent-environment-and-tooling.md) |
| `BE` | [`backend-development.md`](backend-development.md) |
| `STD` | [`coding-standards.md`](coding-standards.md) |
| `TST` | [`testing-and-quality.md`](testing-and-quality.md) |
| `DAT` | [`data-persistence-and-migrations.md`](data-persistence-and-migrations.md) |
| `SEC` | [`security-and-secrets.md`](security-and-secrets.md) |

## Repo types

| Type | File |
| --- | --- |
| `backend-service` | [`repo-types/backend-service.md`](repo-types/backend-service.md); `coding-standards` when configured |
| `worker-service` | [`repo-types/worker-service.md`](repo-types/worker-service.md); `coding-standards` when configured |
| `nuget-package` | [`repo-types/nuget-package.md`](repo-types/nuget-package.md); `coding-standards` when configured |
| `infrastructure` | [`repo-types/infrastructure.md`](repo-types/infrastructure.md) |
| `documentation` | [`repo-types/documentation.md`](repo-types/documentation.md) |
| `unknown` | [`repo-types/unknown.md`](repo-types/unknown.md) |

A repository's type is set in the Hexcie config (`workspace.repositories[].type`).
Adding a type needs an ADR.
