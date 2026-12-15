# Repo type: nuget-package

A shared .NET library published as a NuGet package.

- Primary role: `backend-software-agent`. Reviewer: `backend-quality-agent`.
- Concern guidelines: as `backend-service`, including configured
  `coding-standards`.
- A public API change is change class 2 (shared library): semantic version bump, and
  the consuming teams named in the PR.
- A merge to the publishing branch is a release.
