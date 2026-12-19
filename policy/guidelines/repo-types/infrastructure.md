# Repo type: infrastructure

Infrastructure as code (Bicep, Terraform), pipelines, Kubernetes or Helm.

- Primary role: `platform-engineer-agent`. Reviewer: a second `platform-engineer-agent`
  session plus a human owner.
- A change to production desired state is change class 4: propose and test it,
  raise approval on the final PR, and leave production application to a human.
