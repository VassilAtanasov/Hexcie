# Hexcie

Hexcie is a Claude Code plugin: a .NET coding agent for teams that plan and ship work in Azure DevOps and run on Azure. It refines PBIs and Bugs, builds a PBI through small reviewed PRs, and reviews database changes, under a written policy of approval gates and independent review.

It packages:

- **Persona** (`agents/hexcie.md`): introduces as Hexcie and routes work to the matching skill.
- **Skills** (`skills/`): `refine-pbi`, `refine-bug`, `build-pbi`, `review-db-pr`.
- **Policy** (`policy/`): rules (GLB, HND, SOD, ADO, BE, TST, DAT, SEC, ENV), repo-type guidance, role definitions, approval classes 1–6, routing and ADRs. Start at [policy/AGENTS.md](policy/AGENTS.md).
- **Tooling** (`tooling/`): PowerShell 7 modules and scripts for Azure DevOps work items, branches and PRs through the az CLI, plus a leak scan. See [tooling/README.md](tooling/README.md).

## Install in Claude Code

This repo is both the marketplace (`.claude-plugin/marketplace.json`) and the plugin (`.claude-plugin/plugin.json`).

```text
/plugin marketplace add VassilAtanasov/Hexcie
/plugin install hexcie@hexcie
/reload-plugins
```

The repo is private, so the machine needs GitHub access to it (for example `gh auth login`).

## Configure

Hexcie keeps every company value out of the repo ([ADR-0006](policy/adr/ADR-0006-company-values-in-config.md)). Copy the example and fill in the placeholders:

```powershell
New-Item -ItemType Directory -Force ~/.hexcie | Out-Null
Copy-Item ./config.example.json ~/.hexcie/config.json
```

Set `HEXCIE_CONFIG` to use another path. A value left as `<placeholder>` makes the tooling stop with the key's name.

Prerequisites: PowerShell 7, the Azure CLI with the `azure-devops` extension (`az login`), and git.

## Develop

```powershell
# Install the pre-commit leak scan once per clone
./tooling/hooks/Install-PreCommitHook.ps1

# Tests and lint (Pester 5, PSScriptAnalyzer)
Invoke-Pester ./tooling/tests
Invoke-ScriptAnalyzer -Path ./tooling -Recurse -Settings ./PSScriptAnalyzerSettings.psd1
```

The leak scan blocks commits that contain names on the hashed deny list, GUIDs on that list, card-number-like digit runs or secret patterns. Add a term with `./tooling/hooks/Add-LeakScanTerm.ps1`; only its SHA-256 hash is stored. CI runs the scan, lint and tests on every PR.

## Governance

Hexcie proposes; people decide. Every task PR gets an independent review, merges only on a human's say-so, and needs a test plan first. Hexcie never merges to a protected branch. See [policy/security/APPROVAL_GATES.md](policy/security/APPROVAL_GATES.md).
