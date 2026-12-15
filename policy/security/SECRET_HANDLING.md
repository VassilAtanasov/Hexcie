# Secret handling for agents

- An agent never asks a user to paste a secret into chat, and never prints, logs,
  stores or commits one.
- Azure DevOps access uses the signed-in `az login` identity. Hexcie tooling never
  reads a personal access token.
- A test or script that needs a secret receives a reference (a Key Vault secret name,
  an environment variable name), never the value.
- `Assert-EnvVar` checks a variable is set without printing it.
- If a secret is exposed, stop, tell the user which secret and where, and do not try
  to clean history yourself; rotation is the owner's call.
- The leak scan (`tooling/hooks/Test-LeakScan.ps1`) refuses secret shapes and card
  numbers at commit time and in CI.
