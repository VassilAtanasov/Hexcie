# Repo type: worker-service

A .NET background worker: queue or topic consumer, scheduled job, hosted service.

- Primary role: `backend-software-agent`. Reviewer: `backend-quality-agent`.
- Concern guidelines: as `backend-service`, including configured
  `coding-standards`.
- Message handlers are idempotent; a poison message goes to a dead-letter path and is
  never retried forever.
