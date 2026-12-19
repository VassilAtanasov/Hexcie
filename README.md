# Hexcie

**Plugin version: `0.2.5`** (see [`plugin.json`](plugin.json)).

Hexcie is an agent plugin for GitHub Copilot in VS Code: a .NET coding agent for teams that plan work on Azure DevOps boards, keep code in Azure DevOps or GitHub repositories (with Azure Pipelines or GitHub Actions), and run on Azure. It refines PBIs, builds a PBI through small reviewed PRs, and reviews database changes, under a written policy of approval gates and independent review. It is company-agnostic: everything about the company it serves lives in a local config file.

It packages (Agent Plugins 1.0 layout, manifest in [`plugin.json`](plugin.json)):

- **Hexcie agent** (`com.github.copilot/agents/hexcie.agent.md`): pick **Hexcie** in the Copilot Chat agent dropdown. It routes work to the matching skill.
- **Role agents** (`com.github.copilot/agents/*-agent.agent.md`): architecture, backend implementer, backend reviewer, security, data and platform roles. They are hidden from the dropdown; Hexcie runs them as subagents.
- **Skills** (`skills/`): `refine-pbi`, `build-pbi`, `review-db-pr`. Run one with `/refine-pbi 1234` and so on.
- **Policy** (`policy/`): rules (GLB, HND, SOD, ADO, BE, TST, DAT, SEC, ENV), repo-type guidance, approval classes 1–6, routing and ADRs. Start at [policy/AGENTS.md](policy/AGENTS.md).
- **Tooling** (`tooling/`): PowerShell 7 modules and scripts for Azure DevOps work items and PRs (az CLI) and for GitHub PRs, review threads and Actions checks (gh CLI). See [tooling/README.md](tooling/README.md).

## Install in VS Code

Needs VS Code with GitHub Copilot and agent plugins enabled. The repo is private, so VS Code must be signed in to a GitHub account that can read it.

This repo is also its own marketplace (`.claude-plugin/marketplace.json`, a format VS Code reads). Run these in Copilot Chat:

```text
/plugin marketplace add VassilAtanasov/Hexcie
/plugin install hexcie@hexcie
```

Instead of `/plugin marketplace add`, you can list the marketplace in your user `settings.json` with `"chat.plugins.marketplaces": ["VassilAtanasov/Hexcie"]`. You can also install straight from the repository with `/plugin install VassilAtanasov/Hexcie`.

The installed plugin includes its policy and tooling. You do not need a separate
Hexcie clone. For PBI implementation, keep local checkouts of the product
repositories under `workspace.root`. Hexcie checks their `origin` branches, not
the plugin's Git history.

## Contributing

Every change, including documentation-only changes, must increase the plugin
version in the same PR. Use a patch bump for fixes and documentation (for
example, `0.2.1` to `0.2.2`), or a larger bump when warranted. Keep the version
in this README, [`plugin.json`](plugin.json), and both version fields in
[`.claude-plugin/marketplace.json`](.claude-plugin/marketplace.json) in sync.
If another PR lands first with the same version, bump yours again.

## Configure

Hexcie keeps every company value out of the repo ([ADR-0006](policy/adr/ADR-0006-company-values-in-config.md)). From the plugin folder, copy the bundled example and fill in the placeholders:

```powershell
New-Item -ItemType Directory -Force ~/.hexcie | Out-Null
Copy-Item ./config.example.json ~/.hexcie/config.json
```

Set `HEXCIE_CONFIG` to use another path. If an operation needs a value left as `<placeholder>`, it stops and names the key.

Each repository in `workspace.repositories` names its `host`: `ado`, or `github` with `github: <owner>/<name>`. For a GitHub repository, connect it to Azure Boards (the Azure Boards app) so `AB#<id>` mentions link PRs to work items.

### Optional review settings

You can omit `review` if reviewer groups or analyzer accounts are not set up.
`build-pbi` still runs independent reviews and honors human approvals and host
branch policies. An explicit `build-pbi <PBIId> --followup sonar` needs
`review.analyzerBots` to identify bot threads.

### Optional product coding standards

Opt in for an individual .NET product repository by adding a local checkout path
and full commit SHA to its entry in `workspace.repositories`:

```json
"codingStandards": {
  "path": "C:\\path\\to\\coding-standards",
  "revision": "0123456789abcdef0123456789abcdef01234567"
}
```

Hexcie reads the applicable Markdown documents at that exact commit into the
workflow run folder. Keep the standards repository checked out locally and make
the pinned commit available in its object database. Hexcie does not fetch,
switch branches, execute standards content, or modify that checkout. An absent
profile preserves current behavior; a configured profile with a missing path,
revision, or required document blocks the affected write. Review the
[profile scope and conflict rules](policy/guidelines/coding-standards.md).

Prerequisites: PowerShell 7, the Azure CLI with the `azure-devops` extension (`az login`), git, and the GitHub CLI (`gh auth login`) when any repository is on GitHub.

## Develop

```powershell
# Tests and lint (Pester 5, PSScriptAnalyzer)
Invoke-Pester ./tooling/tests
Invoke-ScriptAnalyzer -Path ./tooling -Recurse -Settings ./PSScriptAnalyzerSettings.psd1
```

CI runs lint and tests on every PR.

## Governance

Hexcie proposes; people decide. Every task PR gets an independent review, merges only on a human's say-so, and needs a test plan first. Change-class approvals are raised on the final PBI PR, not required on Task PRs. Hexcie never merges to a protected branch or applies production changes. See [policy/security/APPROVAL_GATES.md](policy/security/APPROVAL_GATES.md).
