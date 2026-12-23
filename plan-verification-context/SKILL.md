---
name: plan-verification-context
description: Prepare a compact, self-contained verification context for an implementation plan, RFC, or design doc. Includes verified repository alignment, quarantined plan intent, a neutral plan map, and conditional dependency/lifecycle topology. Deduplicates code into a symbol registry using architectural fidelity tiers ([CONTRACT], [MAP], [SLICE], [FULL]) so an independent cross-model reviewer without filesystem access can detect contract violations, missing edge cases, and architectural misalignment before code is written.
---

# Plan Verification Context — Compact Cross-Model Plan Review

## Purpose

Given an implementation plan or design document, produce one self-contained Markdown file:

- **Verification context** (`<plan-name>-verification-context.md`): Include the verbatim plan and source-verified repository facts. Add a neutral plan map, conditional topology, affected contracts, wiring and guards, sibling conventions, callers, and test evidence when relevant.

An independent model must be able to review the plan with this file alone. Plan statements are proposals, not evidence of existing behavior. The reviewer must form findings and risk ratings independently.

## Invocation

```text
/plan-verification-context <plan-file> [section-or-task-id]
```

- **plan-file**: Path to the plan document, such as `docs/auth-migration-plan.md`.
- **section-or-task-id** *(optional)*: A header or task to isolate, such as `Phase 1` or `Task 3`. Evaluate the whole plan when omitted.

**Examples:**
- `/plan-verification-context docs/migration.md`
- `/plan-verification-context docs/migration.md "Phase 2"`

## Workflow

### Phase 1: Verify Source State, Extract Plan Scope & Triage Targets

1. **Read the Selected Plan Text:**
   - Read `<plan-file>`. Isolate `<section-or-task-id>` when supplied. Otherwise, select the full plan.
   - Copy the selected design, file changes, and task steps verbatim. Never edit or summarize this source text.
   - Distill 2 to 4 concise bullets for `## Plan-Stated Intent (Unverified Claims)`. Keep these claims out of the source-verified summary.

2. **Align the Repository State Before Any Symbol Search:**
   - Resolve the current revision with `git rev-parse --short HEAD`. Record relevant working-tree changes.
   - Use the revision declared by the plan when present. Otherwise, use the current checkout.
   - If the target revision differs from `HEAD`, inspect files with `git show <revision>:<path>` and `git grep <pattern> <revision>`. A temporary detached worktree is also valid.
   - If unrelated local changes affect the evidence, use a temporary detached worktree at the target revision.
   - Never mix plan evidence from different revisions. Record the selected revision and alignment method in the output header.

3. **Pre-flight Check (Unresolved References):**
   - Verify every existing target, type, function, and configuration key against the aligned tree.
   - For `[NEW]` targets, verify the destination parent and check for name collisions. Do not mark the planned file as unresolved.
   - Record missing existing targets, renamed symbols, and ambiguous references in `Unresolved Refs`.
   - Never substitute a similar symbol without recording the mismatch.

4. **Target and Blast-Radius Triage:**
   - **`[MODIFY]`**: Existing files that the plan changes.
   - **`[NEW]`**: Files or packages that the plan creates.
   - **`[DELETE]` / `[RENAME]`**: Existing files or symbols that the plan removes or moves.
   - Mark all applicable profiles: boundary contracts, entry points, authorization, schema or migration, removed guards, transaction or concurrency, and lifecycle cleanup.

### Phase 2: Build the Neutral Plan Map

1. Summarize current architecture in 1 to 2 factual sentences for `## Current-State Summary (Source-Verified)`.
2. Organize the proposed operations under `### New`, `### Updated`, and `### Removed` in `## Neutral Plan Map (Plan-Stated)`.
3. Cite plan sections and target paths for every map entry. Use `None` for an empty category.
4. Keep proposed behavior and compatibility claims in the plan-stated sections. Do not present them as verified implementation results.
5. Exclude findings, severity ratings, readiness scores, and review recommendations from both summaries.

### Phase 3: Collect Context via Fidelity Tiers

Assign every unique code or schema unit a sequential Symbol ID (`S1`, `S2`, ...). Never include the same unit twice. Use these four fidelity tiers:

1. **`[CONTRACT]` (Primary Evidence for `[MODIFY]`):**
   - Extract relevant interfaces, types, struct schemas, function signatures, error contracts, and doc comments.
   - Include referenced domain types when the plan changes their fields, values, or error semantics.
   - Include route or dependency-injection registration when the plan changes entry-point wiring.
   - Elide implementation bodies with `// ... [elided body] ...` unless the plan changes their control flow.

2. **`[MAP]` (Primary Evidence for `[NEW]`):**
   - Extract a 10 to 20 line directory tree or exported-symbol list for the destination package.
   - Extract the `[CONTRACT]` of one canonical sibling file. This exposes local naming and layer conventions.
   - Include the registration or composition root that must reference the new component.

3. **`[SLICE]` (Primary Evidence for Contracts, Guards & Blast Radius):**
   - Search all production callers when the plan changes a signature, return contract, or symbol name.
   - Include 5 to 10 lines around 2 or 3 representative callers. Record exact total and omitted caller counts.
   - Include route middleware, input types, and authorization or validation guards for entry-point changes.
   - Include table definitions, constraints, indexes, functions, views, triggers, RLS, and SQL consumers for schema changes.
   - Include sibling write methods and parent cleanup routines when the plan changes persistence or tenant isolation.
   - Include existing test cases that constrain the planned behavior. Keep required setup, target calls, and assertions.
   - Read project test policy before recording a coverage note.
   - When the plan removes a guard, lock, transaction, or SQL predicate, search for replacement enforcement. Include the replacement or record its verified absence.

4. **`[FULL]` (Use for Control-Flow and Lifecycle Evidence):**
   - Include full functions for complex algorithms, dependency wiring, transaction boundaries, lock ordering, asynchronous handoffs, or cleanup ordering.
   - Read the function from the aligned revision. Never invent diff markers or mix source versions.

Every resolved existing file targeted by `[MODIFY]`, `[DELETE]`, or `[RENAME]` must appear in the Symbol Index and Evidence Blocks. Missing targets must appear in `Unresolved Refs`.

### Phase 4: Build Conditional Dependency & Lifecycle Topology

Include a Mermaid diagram under `## Proposed Dependency & Lifecycle Topology` only when the plan meets one of these conditions:

1. It spans 3 or more architectural layers.
2. It changes transactions, locks, cleanup, lifecycle, or asynchronous handoffs.
3. It changes a cross-package contract with external callers.
4. It changes schema, persistence, or tenant-isolation behavior.

When included:

- Keep the Mermaid block between 6 and 20 lines.
- Ground every existing node in an `[Sn]` ID or verified `file:line` reference.
- Label every proposed node with `PROPOSED` and its plan section.
- Use solid edges for verified existing calls. Use dashed edges for plan-proposed calls.
- Never draw an assumed existing caller, middleware component, or runtime edge.

When no condition holds, keep the heading and write `Omitted (isolated plan; included Evidence Blocks show the full structural scope)`.

### Phase 5: Package Rules & Scope Boundaries

1. **Package Rules:** Extract relevant rules from `AGENTS.md` or equivalent project instructions. Cover architecture, authorization, schema, migration, concurrency, and testing only when relevant. Use at most 3 to 5 concise bullets. State `None found in repository` when no rule file exists.
2. **Complete Omissions Manifest:** List every unresolved reference, representative caller omission, and canonical sibling substitution. Include exact search counts and the verified revision. Record the result of each removed-guard replacement search.
3. **No Silent Target Drops:** Never omit a resolved target file to meet the budget.

### Phase 6: Dynamic Budget & Safe Elision Check

1. **Dynamic Evidence Budget:**
   - **Standard plans (1 to 10 affected existing non-generated files):** Target `450 to 800` evidence lines.
   - **Large plans (more than 10 affected existing non-generated files):** Use `400` base lines plus `45` lines per affected file. Cap the evidence at `1,800` lines.
   - Exclude the verbatim plan, summaries, plan map, topology, Symbol Index, and Verification Questions from this budget.
   - Required evidence always overrides the soft target and hard cap.
2. **Priority Order:**
   1. All resolved target files and their changed contracts.
   2. Referenced types, wiring, guards, schema definitions, replacement enforcement, and affected callers.
   3. Canonical siblings, package maps, test evidence, and project rules.
3. **Safe Elision:**
   - Fold only pure, non-branching boilerplate. Use an explicit line-range marker and reason.
   - Never elide contract fields, branches, early returns, error handling, authorization, locks, transactions, cleanup, or SQL predicates.
   - Never truncate a statement or hide evidence needed to evaluate a plan step.

### Phase 7: Produce Verification Context

Write `<plan-name>-verification-context.md` in the workspace root using this exact structure. Omit empty optional sections, except the required source and plan sections.

````markdown
# Plan Context: <Plan File> — <Section or Whole Plan>

- **Target Repo State:** `<git short SHA>` (`<current checkout with dirty-state note | git show at revision | detached worktree>`)
- **Budget:** `<evidence_lines> evidence lines (<N> symbols; plan text and metadata excluded)`
- **Unresolved Refs:** `<None | Missing, renamed, or ambiguous paths and symbols>`
- **Scope & Omissions:** `<Verified caller counts, sibling substitutions, omitted evidence, and guard-replacement results>`

## Current-State Summary (Source-Verified)
> <1-2 factual sentences about current architecture, with no risk verdict.>

## Plan-Stated Intent (Unverified Claims)
> Reviewer note: These bullets come from the plan. Audit the Evidence Blocks to test their feasibility and completeness.
- <Distilled plan claim 1>

## Neutral Plan Map (Plan-Stated)
### New
- <Proposed addition with plan section and target path, or "None">

### Updated
- <Proposed update with plan section and target path, or "None">

### Removed
- <Proposed removal with plan section and target path, or "None">

## Plan Under Review (Verbatim, Unverified)
> <Full selected plan text, design, and task steps>

## Proposed Dependency & Lifecycle Topology
```mermaid
flowchart LR
  S1["[S1] existing Handler.Create"] --> S2["[S2] existing Service.Create"]
  S2 -.->|"PROPOSED plan Phase 2"| P3["PROPOSED plan Phase 2: Repository.Create"]
```

## Symbol Index
| ID | Tier | Symbol / Path | Role |
|---|---|---|---|
| S1 | `[MAP]` | `internal/auth/` | Package layout and sibling conventions for a `[NEW]` target |
| S2 | `[CONTRACT]` | `internal/auth/store.go:L1-L48` | Existing interface and models for a `[MODIFY]` target |
| S3 | `[SLICE]` | `internal/api/middleware.go:L30-L44` | Representative downstream consumer, 1 of 9 callers |
| S4 | `[FULL]` | `internal/auth/lifecycle.go:L70-L132` | Existing transaction and cleanup ordering |

## Evidence Blocks

### [S2] `[CONTRACT]` `internal/auth/store.go:L1-L48`
```go
type Store interface {
    GetSession(ctx context.Context, id string) (*Session, error)
    // ... [elided L15-L42: unrelated methods] ...
}
```

## Architectural Guidelines (`AGENTS.md`)
- <Applicable project rules, or "None found in repository">

## Verification Questions
1. <Specific question answerable only from the included Evidence Blocks, citing exact [Sn] IDs>
````

### Phase 8: Question, Topology & Intent Hygiene Audit

Before delivery, audit the document against four checks:

- **Rule 1 (No Blind-Spot Questions):** Never ask whether omitted code contains a field, caller, guard, or index. Resolve that fact during Phase 3. Include the proof and exact count, or record an unresolved reference.
- **Rule 2 (Evidence-Grounded Questions Only):** Every Verification Question must be answerable from the included `[Sn]` blocks. Do not ask the reviewer to inspect the repository.
- **Rule 3 (Topology Grounding Audit):** Ground every existing node and edge in source evidence. Label every proposed node and edge with its plan section.
- **Rule 4 (Intent Quarantine Audit):** Keep plan claims inside `Plan-Stated Intent`, `Neutral Plan Map`, and `Plan Under Review`. Keep `Current-State Summary` limited to source-verified facts without risk verdicts.

### Phase 9: Clean Up & Deliver

1. Remove any temporary worktree with `git worktree remove --force <tmp-dir>`.
2. Write `<plan-name>-verification-context.md` to the workspace root.
3. Print the output path and a one-line compaction summary. Include evidence lines, symbol count, and unresolved reference count.
4. Print usage instructions: attach only the verification context for independent cross-model review.
5. Do not stage or commit the generated artifact.

## Invariants

- **Zero Silent Target Drops:** Every resolved existing file targeted for modification, deletion, or rename must appear in the Symbol Index and Evidence Blocks. Evidence needs override budget limits.
- **Verified Revision Alignment:** Never collect contracts or callers from a dirty or mismatched tree without disclosure. Use one aligned target revision.
- **Contract- and Wiring-Inclusive Evidence:** Never show a planned entry-point or service change without its relevant types, registration, middleware, and guards.
- **Architectural Breadth over Depth:** Prioritize contracts, maps, and callers. Use `[FULL]` only for behavior that requires control-flow evidence.
- **Behavioral Blast Radius:** Surface transaction orchestrators, schema consumers, sibling writes, cleanup routines, and replacement guards when the plan affects those behaviors.
- **Verbatim Plan and Quarantined Intent:** Preserve the selected plan exactly. Separate plan claims from source-verified facts.
- **Zero Verifier Bias and No Blind-Spot Questions:** Present evidence objectively. Ground every topology element and Verification Question.
