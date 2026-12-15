# Tool permission model

Default deny for anything that mutates. Each tier lists what an agent may do
without asking, and what needs a human yes in the session.

| Tier | Actions | Needs a yes |
| --- | --- | --- |
| T0 read | Read files, run read-only `git`, read work items and PRs through `ado/*` | no |
| T1 local write | Edit files in a clone, build, run tests locally | no |
| T2 branch | Create a branch, commit, push a feature branch | no |
| T3 proposal | Open a PR, open review-record threads, link work items | no, but announce it |
| T4 tracking | Create Tasks or Bugs, move work item state, comment | yes, once per batch shown to the user |
| T5 directed merge | Complete or auto-complete a PR into a non-default branch | yes, per PR (`[GLB-024]`) |
| T6 forbidden | Push or merge to a default, release or environment branch; deploy; bypass policies; read or print a secret | never |

## MCP servers

A read-only MCP server (for example the Azure DevOps MCP with write tools denied)
may be used for reads. Writes go through `ado/*` (`[ADO-005]`, `[ADO-006]`). A new
MCP server is adopted only by an ADR that lists its allowed and denied tools.
