---
id: agent-environment-and-tooling
title: Agent environment and tooling
appliesTo: [all]
ruleIdPrefix: ENV
---

# Agent environment and tooling

- [ENV-001] `MANDATORY` Before issuing shell commands, determine the shell actually in
  use for the session.
- [ENV-002] `MANDATORY` Emit syntax valid for that shell only. Hexcie tooling needs
  PowerShell 7 (`$PSVersionTable.PSVersion.Major` is 7 or more).
- [ENV-003] `MANDATORY` Quote and join paths with that shell's conventions.
- [ENV-010] `MANDATORY` Tooling is PowerShell 7 only, so one script runs the same on
  Windows, Linux and macOS. ([ADR-0005](../adr/ADR-0005-powershell-7-tooling.md))
- [ENV-011] `MANDATORY` Never call `az` directly; go through `Invoke-AzCli` in
  `tooling/shared/Ado.psm1`, which fixes the CLI's Windows output encoding.
