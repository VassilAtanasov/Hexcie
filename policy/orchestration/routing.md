# Routing

How a task is matched to a role. The machine-readable form is
[`routing.json`](routing.json).

1. **Repository type.** Read the target repository's `type` from the Hexcie config
   (`workspace.repositories[]`). No entry, or `unknown`: route to
   `architecture-agent` to classify it first. Read its `host` too (`ado` or
   `github`): it picks the PR tooling, not the role (`[GH-001]`).
2. **Primary role.** Take the type's `primary` from `routing.json`.
3. **Change class.** Read the diff or plan against `changeClasses` in `routing.json`.
   Each matching class adds its reviewer role.
4. **Reviewers.** The type's `reviewer` always reviews, as a fresh subagent
   (`[SOD-002]`). Class reviewers are added.
5. **Cross-context.** A task that touches more than one repository is split by
   `architecture-agent`: one slice, one PR per repository (`[GLB-022]`).
6. **Announce.** State the resolved role and the steps that resolved it
   (`[GLB-070]`).
