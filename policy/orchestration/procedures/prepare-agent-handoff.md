# Procedure: prepare an agent handoff

Write the packet to a file in the run folder and pass its path, not its text.

```
INTENT: <one line>
REPOSITORY: <name>  CONTEXT: <bounded context>
BRANCH: <branch>  PR: <PR !id or none>
EVIDENCE: <files and ADRs read>
UNKNOWNS: <list, or none>
RETURN: <what the receiver hands back, in what form>
```
