# ADR-0005: Tooling is PowerShell 7 only

- Status: Accepted
- Date: 2026-12-15

## Context

Hexcie runs on Windows developer machines and in Linux cloud sessions. Mixed bash
and PowerShell tooling duplicated logic and drifted.

## Decision

1. Executable tooling is PowerShell 7 (`pwsh`), LF line endings, UTF-8 without BOM.
2. Every Azure DevOps call goes through `Invoke-AzCli`, which fixes the Azure CLI's
   Windows output encoding.
3. Scripts are linted with PSScriptAnalyzer and tested with Pester 5 in CI.

## Consequences

Contributors need `pwsh`. One script behaves the same on every host.
