---
id: security-and-secrets
title: Security and secrets
appliesTo: [all]
ruleIdPrefix: SEC
---

# Security and secrets

- [SEC-001] `MANDATORY` Secrets reach a service at run time from a secret store (for
  example Azure Key Vault through managed identity), never from source, appsettings
  files or pipeline variables in clear text.
- [SEC-002] `MANDATORY` Prefer managed identity over keys and connection strings with
  embedded credentials.
- [SEC-003] `MANDATORY` Cryptography, key handling, authentication and authorisation
  changes are change class 1 and go through independent `security-review-agent`
  review. Class 1 alone does not block implementation; its human sign-offs are
  required before final merge as defined in `policy/security/APPROVAL_GATES.md`.
- [SEC-004] `MANDATORY` Validate all input at the boundary; encode all output for its
  sink (HTML, SQL, shell, log).
- [SEC-005] `MANDATORY` Never disable TLS certificate validation, even in tests.
- [SEC-006] `RECOMMENDED` New dependencies come from the approved feed, pinned, and
  with no known high or critical vulnerability.

See [`../security/SECRET_HANDLING.md`](../security/SECRET_HANDLING.md) for how an agent
itself handles secrets during a session.
