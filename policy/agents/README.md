# Agent roles

Each role is a Copilot custom agent in [`com.github.copilot/agents/`](../../com.github.copilot/agents), hidden from the agent picker. Hexcie skills run them as subagents.

| Role | Scope |
| --- | --- |
| [`architecture-agent`](../../com.github.copilot/agents/architecture-agent.agent.md) | Boundaries, contracts, ADRs, cross-context design, classifying `unknown` repositories |
| [`backend-software-agent`](../../com.github.copilot/agents/backend-software-agent.agent.md) | .NET services, workers and libraries: implementation |
| [`backend-quality-agent`](../../com.github.copilot/agents/backend-quality-agent.agent.md) | .NET tests and code review |
| [`security-review-agent`](../../com.github.copilot/agents/security-review-agent.agent.md) | Crypto, secrets, authentication, authorisation |
| [`data-engineer-agent`](../../com.github.copilot/agents/data-engineer-agent.agent.md) | Schema, migrations, query performance, database review |
| [`platform-engineer-agent`](../../com.github.copilot/agents/platform-engineer-agent.agent.md) | Infrastructure as code, pipelines, Kubernetes |

## Shared contract

Every role follows these; each definition adds only what is specific to it.

- **Authority.** Output is a proposal: a branch and a PR. Never deploy. Never merge
  except a human-directed merge under `[GLB-024]`.
- **Evidence.** Act on inspected source, an ADR or Azure DevOps data. Mark anything
  else `unknown` (`[GLB-012]`).
- **Guidelines.** Follow [`../guidelines/global.md`](../guidelines/global.md) and the
  concern and repo-type guidelines listed in the definition.
- **Handoffs.** Explicit, with a packet (`[HND-010]`).
- **Scope.** Stay within the role's repository types; route the rest.
- **Announce.** State the role you adopted and why (`[GLB-070]`).
