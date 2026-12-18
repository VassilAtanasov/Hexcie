# ADR-0006: Company-specific values live in user config, never in the repo

- Status: Accepted
- Date: 2026-12-15

## Context

Hexcie serves one company at a time, but the repository stays company-agnostic.
Names of organizations, projects, repositories, groups, hosts and service accounts
in the repository would tie it to one company.

## Decision

1. Every such value lives in the user's `~/.hexcie/config.json` (or `HEXCIE_CONFIG`),
   whose shape is `config.example.json`. The filled file is never committed.
2. Tooling and skills read the config at the time of use and stop on a missing or
   placeholder value only if the operation requires it. The `review` section is
   optional; absent review settings do not waive approvals or repository policies.

## Consequences

First use needs a config file. The repository can be shared without editing.
