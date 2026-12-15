# refine-bug reference

Load from SKILL.md when drafting the Description or implementer handoff.

## HTML Description template

Replace placeholders. Keep valid HTML ADO renders (`<h2>`, `<p>`, `<ul>`, `<ol>`, `<li>`, `<code>`, `<strong>`). Do not use Markdown inside Description.

```html
<h2>Summary</h2>
<p><!-- One paragraph: symptom + user impact --></p>

<h2>Environment</h2>
<ul>
  <li><strong>Surface:</strong> <!-- e.g. web app local http://localhost:5173 --></li>
  <li><strong>Gateway/API:</strong> <!-- e.g. http://localhost:5202 --></li>
  <li><strong>Branch:</strong> <!-- e.g. feature/1200-export + a locally linked package --></li>
  <li><strong>Build/run mode:</strong> <!-- ng serve vs Docker dev-latest --></li>
</ul>

<h2>Steps to reproduce</h2>
<ol>
  <li><!-- step --></li>
</ol>

<h2>Expected</h2>
<p><!-- testable expected behaviour --></p>

<h2>Actual</h2>
<p><!-- testable actual behaviour --></p>

<h2>Artifacts</h2>
<ul>
  <li><strong>Screenshot:</strong> <!-- session path; QA to attach in ADO Discussion --></li>
  <li><strong>Route/URL:</strong> <code><!-- path --></code></li>
  <li><strong>Logs:</strong> <!-- redacted excerpt or unknown --></li>
</ul>

<h2>Technical analysis</h2>
<p><strong>Root cause:</strong> <!-- evidenced statement --></p>
<ul>
  <li><strong>Repo:</strong> <!-- e.g. Orders.Web --></li>
  <li><strong>Files:</strong> <code><!-- path --></code></li>
  <li><strong>Mechanism:</strong> <!-- e.g. missing localisation keys in the app's resource file --></li>
</ul>
<p><strong>Suggested fix:</strong></p>
<ul>
  <li><!-- minimal concrete fix --></li>
</ul>
<p><strong>Comparison / regression:</strong> <!-- e.g. the sibling dialog on the same page renders correctly --></p>

<h2>Verification</h2>
<ol>
  <li><!-- how to confirm fix --></li>
</ol>

<h2>Unknowns</h2>
<ul>
  <li><!-- explicit gaps --></li>
</ul>
```

## Discussion comment (after create/update)

Plain text or simple HTML for `Add-WorkItemComment.ps1`:

```text
refine-bug: enriched Description with technical analysis from QA session <date>.
QA action: attach screenshot(s) to this Discussion thread if not already present.
Implementer: see Description → Technical analysis and Verification.
```

## Implementer prompt snippet

Give the user this block after refine-bug completes:

```text
Implement Bug <id> on <repo>, branch <feature-branch>, target integration branch <integration-branch>.

Bug is refined — read Description in ADO; do not re-triage. Root cause and suggested fix are in Technical analysis. Verify per Verification section (local URLs and ports as stated).
```

Customize `<repo>`, branches, and ports from the bug pack.

## Parent PBI resolution

1. User names PBI ID → use directly.
2. User names Feature ID → `Get-WorkItemChildren.ps1 -Id <featureId>`, match by title/scope (UI bug → UI PBI).
3. Conversation context (e.g. a PBI named earlier in the session) → confirm with QA pick.
4. Still ambiguous → **stop**; do not create Bug without parent.

## Invoke examples

**Enrich existing:**

```text
refine-bug 1234
```

**Create from QA session:**

```text
refine-bug

Export dialog shows raw keys instead of labels on localhost:5173.
Screenshot in chat. Parent PBI 1200, Feature 1100.
```

**Draft only:**

```text
refine-bug 1234 — draft only, no ADO write yet
```

## Bug fields (standard Scrum Bug form)

Re-query if create fails.

| UI label | Reference | refine-bug |
|---|---|---|
| Title | `System.Title` | Required |
| Description | `System.Description` | Set on create if required; **not shown** on the Bug Details form |
| Repro Steps | `Microsoft.VSTS.TCM.ReproSteps` | **Required visible pack** (HTML template above) |
| System Info | `Microsoft.VSTS.TCM.SystemInfo` | Environment HTML |
| Acceptance Criteria | `Microsoft.VSTS.Common.AcceptanceCriteria` | Verification checkbox HTML |
| Severity | `Microsoft.VSTS.Common.Severity` | From Gate A |
| Area / Iteration | `System.AreaPath` / `System.IterationPath` | Inherit parent PBI unless QA overrides |

Put implementer detail in **Repro Steps** (and keep a copy in `System.Description` if the create path already wrote it).

## Do not

- Paste Markdown into `System.Description` or Repro Steps.
- Create a Bug without `-ParentId` (parent PBI).
- Claim root cause without source or session evidence.
- Store secrets or personal data in Description or comments.
- Use a fix workflow as a substitute for this skill.
