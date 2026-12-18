# Build PBI — C# analyzer guidance

Where enabled, the analyzer bot posts every analyzer finding on a line a PR adds
or changes as a PR thread, info level included.
`dotnet build` does not print all of them. Apply this guidance only after checking
the changed projects' target frameworks, test frameworks, package versions,
analyzer configuration, and repository standards snapshot.

Applies when the change adds or edits `.cs` files. Hits on lines the change did
not add or edit are left alone. Rules explicitly marked NUnit-only apply only to
NUnit test projects. Never introduce or upgrade a test framework or analyzer
package solely to satisfy this list; report a version or policy conflict.

## Rules to write against

| Rule | Avoid | Do instead |
|---|---|---|
| NUnit2045 (NUnit-only) | Two or more independent `Assert.That` calls in a row outside a scope. Applies to private assert helper methods too, not only `[Test]` bodies, and to each branch of an `if` on its own. Two `Is.Not.Null` checks on different values are independent of each other (for example `Assert.That(first, Is.Not.Null); Assert.That(second, Is.Not.Null);` before `first!.Value...`). | For NUnit 4.2 or newer, use `using (Assert.EnterMultipleScope()) { ... }`. A helper with two or more independent asserts opens its own scope (scopes nest). Asserts where one depends on another (`Is.Not.Null`, then a dereference) stay outside the scope: put the null checks in one scope, then the dereferencing asserts in a second scope after it. For older NUnit versions, use only a multiple-assert API supported by the pinned version and project analyzer. |
| NUnit2056 (NUnit-only) | `Assert.Multiple(() => { ... })` and `Assert.MultipleAsync` when the project's analyzer reports this rule and the installed NUnit version supports the replacement. | Use `Assert.EnterMultipleScope()` only with NUnit 4.2 or newer. If the project uses an older NUnit version, do not upgrade or change frameworks to clear the finding; report the incompatibility for an owner decision. |
| NUnit1028 (NUnit-only) | A public member that is not a test, such as a `TestCaseSource` or `ValueSource` method or field. | Make it `private static` when supported by how the source is consumed. |
| CA1861 | `new[] { ... }` literals passed as arguments, including `Is.EqualTo(new[] { ... })`. | A named `private static readonly T[]` field. |
| CS8604 (and CS8602) | Passing a value that may be null to a non-nullable parameter (CS8604) or dereferencing it (CS8602), typically a `?.` result, for example `var text = item["updatedAt"]?.GetValue<string>(); DateTime.Parse(text, ...)`. An `Assert.That(text, Is.Not.Null)` does not tell the compiler the value is not null. Shows in a local build as a warning, so the SARIF check catches it when the project is built. | Make the value non-null where it is read: `item["updatedAt"]?.GetValue<string>() ?? throw new AssertionException("updatedAt is missing")` in tests, or a guard with `throw` in product code. Use `!` only right after an assert or guard that already failed on null. |
| CA1859 | A private or local helper that returns an interface type. | Return the concrete type (`string[]`, not `IReadOnlyList<string>`). |
| S2692 | `IndexOf(...) > 0`. Sonar-only, not visible in a local build. | State the intent directly, for example `!s.StartsWith(t, StringComparison.Ordinal) && s.Contains(t, StringComparison.Ordinal)`. |
| S3267 | A `foreach` (or `for` over a collection) whose whole body is one `if` on the loop variable, including a side-effecting filter such as `if (set.Add(x))`. Sonar-only, not visible in a local build. | Filter before the loop with `.Where(...)`. For a de-duplicating add, use `.Distinct(comparer)` / `.DistinctBy(key, comparer)` then `.Where(x => !held.Contains(x))`, so the predicate has no side effect. Enumerate the submitted sequence, not a `HashSet`, when order matters (a `HashSet`'s enumeration order is not guaranteed). Never enumerate the collection the loop body mutates. |
| S3776 | A method whose cognitive complexity is over 15: nested `if`s and loops, `&&`/`\|\|` chains, `continue`/`break`. Sonar-only, not visible in a local build. | Extract inner branches into named private methods, and use guard clauses (early `return`/`continue`) instead of nesting. Patterns that keep behaviour: one helper per stage of a multi-stage method, each writing row failures into a shared array; for a scanner loop, a helper that returns the next position or a named sentinel (`TextEnded = -1`, `StrayQuoteFound = -2`); for parsing, a `TryRead...(ref ReadOnlySpan<char> text, out ...)` helper. |
| S3218 | A member of a nested type (method, record property) with the same name as a member of the outer class. Sonar-only, not visible in a local build. | Rename the nested member or the outer one, whichever has fewer uses (for example `ReadRun`, `RowFailure`, or an outer `Failure(Error)` to `Refused(Error)`). |
| S6605 | `.Any(predicate)` on a `List<T>` or an array. | `list.Exists(predicate)` / the static `Array.Exists(array, predicate)`. Method groups work: `Array.Exists(names, string.IsNullOrEmpty)`. |
| S6603 | `.All(predicate)` on a `List<T>` or an array. | `list.TrueForAll(predicate)` / the static `Array.TrueForAll(array, predicate)`. Method groups work. |
| S3236 | Passing the `paramName` argument to a guard that takes it via `[CallerArgumentExpression]`, for example `ArgumentException.ThrowIfNullOrWhiteSpace(subject.OwnerId, nameof(subject))`. Also fires in a pass-through helper that forwards its own `parameterName` argument, for example `ArgumentException.ThrowIfNullOrWhiteSpace(value, parameterName)` inside `ThrowIfBlankOrLonger(string? value, ..., string parameterName)`. | Omit the argument. If a different name must be reported, write an explicit `if` and `throw new ArgumentException(..., nameof(subject))`. In a pass-through helper, write a private `ThrowIfBlank([NotNull] string? value, string parameterName)` that throws `ArgumentNullException(parameterName)` for null and `ArgumentException(..., parameterName)` for blank. This keeps the exact exception types (NUnit `Throws.ArgumentException` matches the exact type) and the nullable flow. |
| S3398 | A `private static` method in the outer class that only a nested class uses. Sonar-only, not visible in a local build. | Move the method into the nested class. |
| S3358 | A nested ternary (`a ? b : c ? d : e`). Sonar-only, not visible in a local build. | An `if`/`return` chain or a `switch` expression. |
| S3871 | A non-`public` exception type. Sonar-only, not visible in a local build. | Make the exception type `public`. This is the only fix, even when the type never leaves the class that throws and catches it. |
| S2219 | A constant pattern against a named constant, `x is SomeConst` (for example `result.Error.Code is Errors.LimitExceededCode`; Sonar's message "Use a 'null' check instead" does not fully explain it). Sonar-only, not visible in a local build. | `x == SomeConst`, or for strings `string.Equals(x, SomeConst, StringComparison.Ordinal)`. |
| S2583 (with S1854) | A local that is initialised, then assigned only inside a lambda or closure, then tested or compared. Example: `var state = EntityState.Detached; WithPaused(() => state = ctx.Entry(x).State); if (state != EntityState.Added) ...`. Sonar's flow analysis does not follow the write inside the closure, so it reports that the condition always evaluates to true (S2583). The initial value can also be reported as an unused assignment (S1854). Sonar-only, not visible in a local build. | Give the helper a value-returning overload, `T WithPaused<T>(Func<T> read)`, and write `var state = WithPaused(() => ctx.Entry(x).State);`. The local is then assigned once, outside the lambda. |

## Check before handing back

A clean local build does not prove a clean Sonar scan. Check which analyzers the
repository actually enables before treating a rule as actionable. NUnit analyzer
rules do not apply to MSTest or xUnit projects. The local NUnit.Analyzers 4.15.0
does not flag NUnit2045 inside non-`[Test]` helpers, and S2692, S3267, S3776,
S3218, S3398, S3358, S3871, S2219, S2583 and S1854 are Sonar-only (unless the
repository references SonarAnalyzer.CSharp). S6605 and S6603 may not show locally
either; treat them as Sonar-only.

1. Inspect each changed project's `.csproj`, central package versions and analyzer configuration. Identify the test framework and exact NUnit version when applicable. Do not infer either from another project.
2. Build each changed project, test projects included (for example `*.Api.Tests`), with its own SARIF log, outside the repository clone (for example `<RUN_FOLDER>/sarif/`):
   `dotnet build <proj> --no-incremental --no-dependencies -p:ErrorLog=<RUN_FOLDER>/sarif/<proj>.sarif`
3. List the results on added lines of `git diff -U0 origin/<PBI_BRANCH>...HEAD`. Fix every compatible hit on a new line.
4. Read the new lines for applicable rules the build misses: ungrouped NUnit asserts in test helpers (NUnit2045), and the Sonar-only rules `IndexOf(...) > 0` (S2692), a loop whose whole body is one `if` on the loop variable (S3267), deeply nested or branchy methods (S3776), nested-type members named like outer members (S3218), outer `private static` methods used only by a nested class (S3398), nested ternaries (S3358), non-public exception types (S3871), `x is SomeConst` (S2219), a local assigned only inside a lambda and then tested or compared (S2583/S1854), and `.Any(pred)`/`.All(pred)` on a `List<T>` or array (S6605/S6603).
5. Do not commit analyzer config used for the check (for example a temporary `.editorconfig` that raises severities).
6. Say in the report which projects and analyzers were checked, which framework-specific rules applied, and whether a version or policy conflict remains.

## Review

The code reviewer checks applicable rules on added lines of the whole task diff
(`origin/<PBI_BRANCH>...<TASK_BRANCH>`), not only the last commit. Each
actionable hit is a must-fix with `file:line` and the rule id. Do not apply
NUnit-only rules to other test frameworks or propose unsupported package upgrades.

The code reviewer reads every added loop for S3267, and the added lines for the other Sonar-only rules: S3776, S3218, S3398, S3358, S3871, S2219, S2583, S6605 and S6603. No local build or SARIF log shows them, so reading the new lines is the only check before Sonar.

## Findings on a PR

- Change only the code. Never post on, reply to or resolve a thread from the analyzer bot (`review.analyzerBots` in the config).
- On a build-pbi final PR, use `build-pbi <PBIId> --followup sonar` when `review.analyzerBots` is configured. A finding that matches a rule above is class `fix`.
- A Sonar finding for a rule not in this table is fixed the same way. Report it so the table can be extended.
- Sonar scans the whole final PR diff, so it also reports lines that came into the PBI branch from someone else's PR (in one observed case all four new findings were in tests merged from another developer's PR, three minutes before the scan). These are fixed the same way, class `fix`, and the plan row names the PR the lines came from.
- A finding can arrive after any merge into the PBI branch, not only after build-pbi's own pushes. When something was merged into the PBI branch since the last read, run `--followup sonar` again before the final PR is merged if bot identities are configured. Otherwise, report that Hexcie did not verify bot threads; do not infer a clean scan.
- A thread Sonar has cleared after a fix can still show as active with its text removed (`isDeleted`). Skip it; it needs no fix.
