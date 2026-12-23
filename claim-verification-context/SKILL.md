---
name: claim-verification-context
description: Prepare a compact, self-contained verification context for a specific finding from a code review report. Includes verified revision alignment, quarantined claim text, native diff fidelity, and conditional symbol-anchored topology. Deduplicates code into a symbol registry using claim-scoped fidelity tiers ([DIFF], [FULL], [GUARD], [TYPE], [SCHEMA], [SLICE], [TEST]) so an independent cross-model reviewer without filesystem access can verify or refute the claim.
---

# Claim Verification Context — Compact Cross-Model Finding Review

## Purpose

Given a finding from a review report, produce one self-contained Markdown file:

- **Verification context** (`<finding-id>-verification-context.md`): Include the verbatim claim and proposed fix, source-verified facts, a conditional diff map and topology, and all required code evidence. Deduplicate every symbol.

An independent model must be able to verify or refute the claim with this file alone. The claim and proposed fix remain unverified inputs. The reviewer must form the validity verdict and risk rating independently.

## Invocation

```text
/claim-verification-context <findings-file> <finding-id>
```

- **findings-file**: Path to the review report, such as `review-findings.md`.
- **finding-id**: The finding heading ID, such as `W1`, `C3`, or `S5`.

**Example:** `/claim-verification-context client-surfaces-review-findings.md W1`

## Workflow

### Phase 1: Extract the Claim, Verify Source State & Classify Scope

1. **Extract Claim Fields Verbatim:**
   - Locate the heading that matches `<finding-id>`, such as `### W1.`.
   - Copy the title, severity (`Critical | Warning | Suggestion | Nit`), flagging agents, behavioral assertions, failure mode, risk, citations, and proposed fix.
   - Preserve every `file#Lstart-Lend` and `file:line` citation. Never paraphrase the claim or fix.

2. **Align the Repository State Before Any Symbol Search:**
   - Resolve a commit, commit range, or target revision stated in the report or user request.
   - For a commit range, inspect the head revision. Use the verified base for regression diffs.
   - Use `git show <revision>:<path>` and `git grep <pattern> <revision>` when `HEAD` differs. A temporary detached worktree is also valid.
   - Without a stated revision, use the current checkout. Record its short SHA and relevant working-tree changes.
   - Never mix evidence from different revisions. Record the source alignment method in the output header.
   - If citations do not match the aligned source, record the mismatch. Never substitute a nearby function without disclosure.

3. **Classify the Claim Type:** Use every applicable type to bound evidence retrieval:
   - **Type A — Local / Control Flow / Panic / Nil Safety:** The claim is local to one function or immediate callee. Skip project-wide caller searches and general `AGENTS.md` rules.
   - **Type B — Contract / Return Value / Error Propagation:** Collect the callee contract and return paths. Include at most 2 representative callers that handle the result differently.
   - **Type C — Concurrency / Lifecycle / Timeout / Lock / Transaction:** Collect functions that touch the shared primitive. Include transaction orchestrators and cleanup paths.
   - **Type D — Diff / Regression:** Use a verified base-to-head diff as primary evidence. Include unchanged source only when needed for scope or negative evidence.
   - **Type E — Security / Authorization / Tenant Isolation:** Collect entry-point wiring, input types, middleware, validation, authorization, and downstream enforcement.
   - **Type F — Schema / SQL / Migration / Persistence:** Collect table definitions, constraints, indexes, database functions, views, triggers, RLS, and affected SQL consumers.

### Phase 2: Collect & Compact Source Evidence

Assign every unique code or schema unit a sequential Symbol ID (`S1`, `S2`, ...). Give each unit one block at its highest required fidelity. Never include the same function twice.

1. **`[FULL]` (Primary Referenced Functions):**
   - Read the full function that contains each cited range. Negative evidence must be visible.
   - Preserve control flow, lock scope, `defer`, cleanup, transaction boundaries, and every relevant return path.
   - Elide only non-branching bulk with `// ... [elided L<start>-L<end>: <reason>] ...`.

2. **`[DIFF]` (Native Regression Evidence):**
   - Use `git diff -W` for function-scoped regression evidence. Use `git diff -U3` for isolated logic or migrations.
   - Keep native hunk headers and `+` / `-` markers. Never add diff markers to a raw file read.
   - Use one `[DIFF]` block with `-W` when the claim needs both before/after evidence and enclosing function scope.

3. **`[TYPE]` (Referenced Contracts):**
   - Include relevant interfaces, input and output types, struct fields, constants, error values, and doc comments.
   - Include callee signatures and return lines when the claim does not require the full callee body.
   - Include the full callee body only when the claim asserts internal panic, blocking, mutation, or cleanup behavior.

4. **`[GUARD]` (Wiring and Enforcement):**
   - Include route or RPC registration when entry-point middleware matters.
   - Include input types and auth, tenant, ReBAC, or validation checks above the cited call.
   - When the claim concerns a removed guard, search upstream callers, middleware, constraints, and RLS for replacement enforcement.
   - Include the replacement or record its verified absence in `Scope & Omissions`.

5. **`[SCHEMA]` and `[SLICE]` (Data and Blast Radius):**
   - Include complete relevant table, constraint, and index definitions for schema or SQL claims.
   - Search all affected SQL consumers when a claim concerns partitioning, tenant filters, or query predicates.
   - Include sibling `UPDATE` and `DELETE` methods plus parent cleanup routines when they test the claim's invariant.
   - For callers, include the signature and 5 to 10 lines around the call. Show return or lifecycle handling.
   - Cap representative callers at 2 for Type B and 3 for other claim types. Record exact total and omitted counts.

6. **`[TEST]` (Policy-Aware Test Evidence):**
   - Include only test cases that exercise the claimed path. Keep input setup, the target call, and assertions.
   - Read `AGENTS.md` or repository test policy before any coverage note.
   - Record `Coverage note: no test exercises <condition>` only when project policy expects tests for that layer.
   - Fold mock boilerplate. Never remove an assertion or setup step required to understand the result.

Every cited source unit and every resolved unit required by the claim type must appear in the Symbol Index and Evidence Blocks.

### Phase 3: Fold Diff Context & Build Conditional Topology

1. **No Duplicate Diff Blocks:**
   - Use the `[DIFF]` block as the primary evidence when it already covers the cited function.
   - For other relevant changed files, include only minimal native `-U3` hunks.
   - If history matters but no diff applies, include at most `git log --oneline -3 -- <file>`.

2. **Conditional Call & Runtime Topology:**
   - Add a chain or diagram under `## Call & Runtime Topology` for every Type C claim.
   - Also add one when the claim spans 3 or more layers or crosses transaction, authorization, persistence, or cleanup boundaries.
   - Use a compact directed chain for simple interactions. Use a 6 to 20 line Mermaid diagram for branching interactions.
   - Ground every node in an `[Sn]` ID or verified `file:line` reference.
   - Annotate edges only with source-verified calls, returns, lock operations, transactions, or missing filters.
   - Never draw proposed fix behavior as existing behavior.
   - When no topology is required, keep the heading and write `Omitted (local claim; included Evidence Blocks show the full control flow)`.

3. **Runtime Semantics:**
   - Add a 1 to 2 line language or runtime note only when subtle semantics affect the claim.
   - Cite the applicable runtime rule or source documentation when available.

### Phase 4: Package Rules & Scope Boundaries

1. Include `AGENTS.md` rules only when they directly govern the claim. Use at most 3 to 5 bullets, with at most 15 words each.
2. List unresolved citations, omitted repetitive callers, and all removed-guard replacement results in `Scope & Omissions`.
3. Record exact search counts and the aligned revision for omitted callers or consumers.
4. Never omit evidence required to prove or refute the claim because of the budget.

### Phase 5: Dynamic Budget & Safe Elision Check

1. **Dynamic Evidence Budget:**
   - **Standard claims (1 to 10 evidence files):** Use a soft ceiling of `500` evidence lines.
   - **Broad claims (more than 10 evidence files):** Use `400` base lines plus `40` lines per evidence file. Cap the evidence at `1,600` lines.
   - Exclude claim text, summaries, change map, topology, Symbol Index, and Verification Questions from this budget.
   - Required positive and negative evidence always overrides the soft ceiling and hard cap.
2. **Priority Order:**
   1. Primary cited functions, native regression diffs, and enclosing negative evidence.
   2. Types, guards, schema definitions, replacement enforcement, and affected callers or consumers.
   3. Representative tests, runtime notes, and directly applicable project rules.
3. **Sparse Line Numbering:**
   - Put the exact source range in each block header. Do not prefix every line with a line number.
   - Add inline `// L<n>` markers only to cited lines and key branch or return points.
4. **Safe Elision and Compaction Order:**
   - When over budget, fold test setup first. Then reduce callers to one representative.
   - Next, reduce non-critical callees to signatures and return lines. Finally, fold non-branching primary blocks.
   - Fold only pure, non-branching boilerplate. Use an explicit line-range marker and reason.
   - Never elide branches, early returns, errors, panics, authorization, locks, transactions, cleanup, or SQL predicates.
   - Never truncate a statement or hide negative evidence.

### Phase 6: Produce Verification Context

Write `<finding-id>-verification-context.md` in the workspace root using this exact structure. Omit empty optional sections, except the required source and claim sections.

````markdown
# Verification Context: <Finding ID> — <Title>

- **Source:** `<findings-file>` | **Severity:** `<Severity>` | **Type:** `<A|B|C|D|E|F or combination>` | **Flagged by:** `<agents>`
- **Target Repo State:** `<git short SHA>` (`<current checkout with dirty-state note | git show at revision | detached worktree>`)
- **Base Repo State:** `<base SHA for Type D, or omit>`
- **Budget:** `<evidence_lines> evidence lines (<N> symbols; claim text and metadata excluded)`
- **Unresolved Refs:** `<None | Citation and source mismatches>`
- **Scope & Omissions:** `<Verified caller counts, omitted evidence, and replacement-guard results>`

## Source-Verified Summary
> <1-2 factual sentences about the aligned source, with no validity verdict.>

## Original Claim (Unverified)
> <Verbatim claim text>

## Proposed Fix (Unverified)
> <Verbatim proposed fix, or omit this section when absent>

## Neutral Change Map (Type D Only, Source-Verified)
### New
- <Verified addition with file reference, or "None">

### Updated
- <Verified behavioral or contract update with file reference, or "None">

### Removed
- <Verified removal with file reference, or "None">

## Call & Runtime Topology
- **Call path:** `[S1:L73]` -> `[S2:L10]`; consumers of `run.done`: `[S3:L104]` (2 of 2 callers)
- **Execution chain:** `[S1:L72] calls [S2:L14] -> [S1:L78] close(run.done) is skipped -> [S3:L104] blocks on <-run.done`
- **Runtime rule:** <Only when subtle verified semantics apply>

## Symbol Index
| ID | Tier | Symbol | Location | Role |
|---|---|---|---|---|
| S1 | `[FULL]` | `<pkg.Runtime.start>` | `<path/file.go:L55-L85>` | Primary target, cited L72-L79 |
| S2 | `[FULL]` | `<pkg.Callee>` | `<path/callee.go:L10-L42>` | Downstream panic behavior |
| S3 | `[SLICE]` | `<pkg.Runtime.wait>` | `<path/file.go:L96-L110>` | Representative consumer |
| S4 | `[TYPE]` | `<pkg.Config>` | `<path/types.go:L12-L28>` | Referenced input contract |

## Evidence Blocks

### [S1] `[FULL]` `<path/file.go:L55-L85>`
```go
func (r *agentRuntime) start(ctx context.Context) error { // L55
    // ... [elided L57-L68: config validation] ...
    go func() { // L72
        err := clientapp.RunAgent(ctx, run.cfg)
        run.err.Store(err)
        close(run.done) // L78
    }()
    return nil
}
```

### [S2] `[FULL]` `<path/callee.go:L10-L42>`
```go
func RunAgent(ctx context.Context, cfg Config) error { // L10
    // ... [elided L12-L34: client initialization] ...
    if cfg.MustPanic { panic("...") } // L35
    return nil
}
```

## Architectural Guidelines (`AGENTS.md`)
- <Only rules that directly govern the claim>

## Test Evidence
- `<test_file.go:L20-L45>` (`TestAgentRestartWhileRunning`): <Minimal evidence or policy-aware coverage note>

## Verification Questions
1. Does the behavioral assertion match the included control flow in `[S1]` and `[S2]`?
2. <Specific question answerable only from the included Evidence Blocks, citing exact [Sn] IDs>
3. Does the proposed fix preserve the contracts and guarantees shown in `[S3]` and `[S4]`?
````

### Phase 7: Question, Topology & Claim Hygiene Audit

Before delivery, audit the document against four checks:

- **Rule 1 (No Blind-Spot Questions):** Never ask whether omitted code contains a guard, caller, field, or index. Resolve that fact during Phase 2. Include the proof and exact count, or record an unresolved citation.
- **Rule 2 (Evidence-Grounded Questions Only):** Every Verification Question must be answerable from the included `[Sn]` blocks. Do not ask the reviewer to inspect the repository.
- **Rule 3 (Topology Grounding Audit):** Ground every node and edge in source evidence. Never depict the proposed fix or an assumed caller as current behavior.
- **Rule 4 (Claim Quarantine Audit):** Keep assertions inside `Original Claim` and `Proposed Fix`. Keep `Source-Verified Summary` and `Neutral Change Map` limited to verified facts without a validity verdict.

### Phase 8: Clean Up & Deliver

1. Remove any temporary worktree with `git worktree remove --force <tmp-dir>`.
2. Write `<finding-id>-verification-context.md` to the workspace root.
3. Print the output path and a one-line compaction summary. Include evidence lines, symbol count, caller omissions, and unresolved references.
4. Print usage instructions: attach only the verification context for independent cross-model review.
5. Do not stage or commit the generated artifact.

## Invariants

- **Zero Silent Evidence Drops:** Every cited unit and every resolved unit required by the claim type must appear in the Symbol Index and Evidence Blocks. Evidence needs override budget limits.
- **Verified Revision Alignment:** Never collect evidence from a dirty or mismatched tree without disclosure. Use one aligned target revision and a verified base for regressions.
- **Native Diff Fidelity:** Use `git diff -W` for function-expanded regression evidence. Never hand-stitch diff markers or duplicate code blocks.
- **Guard- and Wiring-Inclusive Evidence:** Never assess entry-point authorization without relevant input types, registration, middleware, validation, and downstream enforcement.
- **Data-Model and Behavioral Blast Radius:** Surface schema consumers, sibling writes, transaction orchestrators, cleanup routines, and replacement guards when the claim affects those behaviors.
- **Preserve Negative Evidence:** Show the full enclosing scope when the claim alleges a missing guard, `recover`, `Unlock`, `cancel`, error check, transaction, or SQL predicate.
- **Verbatim Claim and Quarantined Fix:** Never edit the claim or proposed fix. Never state whether the claim is valid.
- **Zero Verifier Bias and No Blind-Spot Questions:** Present only source-verified facts and grounded trace edges. Let the reviewer form the verdict.
