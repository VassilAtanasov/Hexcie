# Architecture decision records

| ADR | Decision | Status |
| --- | --- | --- |
| [0001](ADR-0001-human-approval-gates.md) | Human approval gates by change class | Accepted |
| [0002](ADR-0002-human-directed-merge.md) | An agent merges only when a human directs that merge | Accepted |
| [0003](ADR-0003-independent-review.md) | Review runs in a fresh context that wrote none of the change | Accepted |
| [0004](ADR-0004-test-plan-before-merge.md) | A complete test plan is a merge precondition | Accepted |
| [0005](ADR-0005-powershell-7-tooling.md) | Tooling is PowerShell 7 only | Accepted |
| [0006](ADR-0006-company-values-in-config.md) | Company-specific values live in user config, never in the repo | Accepted |

An ADR is merged as `Accepted`; a later change supersedes it with a new ADR and
never edits the decision text. Template: [`../templates/ADR.template.md`](../templates/ADR.template.md).
