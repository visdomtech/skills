---
name: tests-cleanup
description: "Audit and clean up test suites for conformance to test-quality rules: public-API-only testing, observable behavior over implementation mocking, and per-feature test consolidation. Use when the user invokes tests-cleanup, asks to review/audit/score test files, or wants to fix tests that test private helpers, over-mock, or are fragmented across files. Produces per-file scores [0-10] and a prioritized fix plan."
---

# Tests Cleanup

## Overview

Audit test files against three test-quality rules, score each file `[0, 10]`, and produce a prioritized remediation plan. Distilled from a full-repo review of 130 test files (Go + React/TypeScript) — the heuristics below encode what actually distinguishes clean suites from violating ones.

**The three rules:**
1. **Public exports only** — Write unit/integration tests for public module exports only. Do not create test files for private internal helpers.
2. **Observable behavior over implementation mocking** — Assert on outcomes (outputs, side effects, state changes, rendered DOM), not on mock call sequences or internal wiring.
3. **Consolidation** — Keep all tests for a feature within a single test file.

## When to Use

- User invokes `tests-cleanup` or asks to "review/audit/score the tests"
- After a refactor that moved code between public and private surfaces
- When a package accumulates many small test files (`foo_a_test.go`, `foo_b_test.go`, …)
- When tests break on every internal refactor (a symptom of Rule 1/2 violations)

## Workflow

```
0. Scope        (find test files; exclude e2e/vendor/node_modules unless asked)
1. Partition    (group by directory; dispatch parallel review agents for large scopes)
2. Score        (per-file [0-10] with line-level violation citations)
3. Synthesize   (severity tiers, cross-cutting patterns, consolidation analysis)
4. Report       (write full report to a file the user reviews BEFORE any fix)
5. Fix          (only after user approves the report; prioritized by severity)
```

## Phase 0: Scope

```bash
# Go (exclude e2e + vendor)
find . -name "*_test.go" -not -path "./tests/e2e/*" -not -path "./vendor/*"

# Frontend (exclude node_modules)
find ./frontend -name "*.test.*" -o -name "*.spec.*" | grep -v node_modules
```

Get line counts (`wc -l`) to size the work. Confirm the scope with the user if the default exclusions are wrong for their intent (e.g., they may want e2e included).

## Phase 1: Partition & Dispatch

**Small scope (≤15 files):** review directly, no agents.

**Large scope:** dispatch parallel `general-purpose` agents partitioned by directory tree (e.g., `handler/`, `internal/`, `service/` split into size-balanced batches, `frontend/`). Each agent prompt MUST include:
- The three rules verbatim, with the language-specific interpretations below
- The exact file list to read **in full** (no excerpt-skimming)
- The scoring rubric and required per-file output format
- A consolidation question for multi-file packages ("do these N files test distinct concerns or one fragmented feature?")

## Phase 2: Scoring Heuristics (the expertise core)

### Rule 1 — Public exports only

**Go:**
- `package foo_test` (external test package) can only touch exports → inherently compliant. Note it approvingly.
- `package foo` (same package) is a **yellow flag, not a violation by itself** — check what symbols the tests actually reference. Same-package + only exported symbols = fine (harmless; could be `_test` package but no deduction).
- **Violation:** tests that call unexported `lowercase` functions/methods, construct unexported structs (`&service{}`), read unexported package vars, or assert on unexported struct fields. Cite each line.
- **Common evasion patterns to catch:**
  - Handler tests calling unexported `handle*Typed` huma handlers directly instead of routing HTTP through public `SetupSubrouters` (widespread Go pattern — the fix is always "test through the router")
  - "Drift guards" reading private vars (`sublauncherActivationKeywords`, `agentIDsToSync`) — deliberate white-box, but still a Rule 1 violation as stated; score 5-6, acknowledge the intent
  - Test setup mutating private globals (`sync.Once` caches, private maps) or setting private struct fields for wiring (`sender.httpClient = ...`) — minor deduction (7-8), it's a test-seam smell, not a behavior problem

**TypeScript/React:**
- No compiler privacy — judge by usage: grep whether the tested export is imported by any non-test module. Exported-but-only-for-tests helpers (`isValidPolicyPdf` pattern) = internal helper, mild violation (score 7).
- Testing a module's real consumers-facing exports = compliant.

### Rule 2 — Observable behavior over mocking

**Compliant (no deduction):**
- Hand-written behavioral fakes (fake struct implementing an interface with canned data) — asserting on the *outcomes*
- `httptest.NewServer` / MSW as realistic dependency stand-ins
- Asserting on captured *side effects*: recorded audit entry contents, slog output, state map mutations
- Mock-call verification as a **secondary** assertion (e.g., `toHaveBeenCalledWith` verifying an API payload after DOM assertions) — acceptable when the observable behavior IS the outgoing call (HTTP clients, form submits)
- Idempotency tests using call counts — justified

**Violations:**
- Expectation-mock frameworks (`.EXPECT()`, `AssertExpectations`, gomock-style) as the primary assertion style — heavy deduction
- **Testing the fake itself** (`TestFakeMetadataClient_*`) — tautological, zero production coverage, score ≤2
- **SQL-string sniff tests** — asserting query text contains `"ILIKE"`/`"proc_status"` couples tests to implementation; score the file down 1-2 points per occurrence cluster
- **Vacuous tests**: nil-check-only constructor smoke tests (minor, 7), self-comparing constant lists (tautological, 5-6), tests that only `t.Log` with no assertion (5-6), dead flag variables never checked (5-6)

### Rule 3 — Consolidation

- **Justified splits (no deduction):** distinct public methods (`Parse`/`Apply`/`Validate`), distinct pipeline stages (compile/evaluate/path/pipeline), per-agent files in a multi-agent package, bench files, disk-vs-embed parity tests
- **Violations:**
  - Test file testing a **different repo's package** (e.g., `convert_test.go` testing `orcacommon/utils`) — score 5, belongs upstream
  - Tiny files (<40 lines) testing one trivial private helper — should merge into a neighbor; score 3-4 combined with the Rule 1 violation
  - Same function covered in two files (`computeRemoteURL` in both `service_test.go` and `worker_test.go`) — flag as duplication
  - **Misnamed files** — `useStreamingReplay.test.ts` testing `eventReducer`+`templateEngine` (no such module exists): flag name/content mismatch + overlap with the real module's test file
  - **Wrong-directory tests** — test in `shared/components/__tests__/` for a component in `features/compliance/components/`; test files not in `__tests__/` when all siblings are (location-convention breaks)

### Scoring rubric

| Score | Meaning |
|-------|---------|
| 9–10 | Public API, behavioral assertions, consolidated. 10 = exemplary (textbook black-box); 9 = clean with trivial nits |
| 7–8 | Mostly compliant. One private-helper test among many public ones; shallow smoke tests; minor private-field wiring; misplaced-but-good tests |
| 5–6 | Significant. ~half the file on private internals; white-box drift guards; vacuous tests present; wrong-module tests; heavy overlap between files |
| 3–4 | Fundamental. Entire file tests unexported helpers; trivial single-helper files; public surface wholly untested |
| 0–2 | Tautological. Tests of test doubles themselves; no production code exercised |

**Calibration anchors (from real reviews):**
- 10: table-driven public round-trip tests (JWT sign→parse→assert), MSW page tests with full request cycle, RBAC matrix tests
- 8: public API + one private path-helper test at the end
- 6: excellent HTTP tests + 1/3 of file on a private event-parsing helper
- 4: 380 lines of edge-case tests, all on `buildOrgTree` (unexported)
- 2: `TestFakeMetadataClient_*` — testing the fake

## Phase 3: Synthesize

1. **Severity tiers:** Critical (≤4), Significant (5–6), Minor (7–8), Clean (9–10). Report counts per tier.
2. **Cross-cutting patterns:** which rule dominates the violations? (In Go-heavy repos it's usually Rule 1 via same-package tests; Rule 2 is often well-respected where hand-written fakes are the norm.)
3. **Per-package consolidation analysis** for every multi-test-file package: justified split vs. fragmentation, with a concrete merge proposal (e.g., "12 files → ~8: merge staging into transformer, adapter into ingest_employee").
4. **Prioritized actions** ordered by: tautological tests first (they provide false coverage), wrong-module tests, misnamed/duplicated files, consolidation, then HTTP-level migration of handler tests, then vacuous-test removal.

## Phase 4: Report

**Always write the full report to a file (e.g., `plan.md`) and let the user review it before fixing anything.** The report structure:

```markdown
# Test Files Review
**Scope:** N files (breakdown)  **Rules:** (verbatim)
**Score distribution:** table of tier counts
**Cross-cutting findings:** 2-4 bullets

## Critical Violations (score ≤ 4) — table: file | score | problem (with line refs)
## Significant Issues (5–6) — table
## Minor Issues (7–8) — table (group by area to save space)
## Clean (9–10) — compact table or list
## Consolidation Analysis — per multi-file package
## Recommended Actions — numbered, priority order
```

Keep per-file rows to one line. Cite line numbers for every violation. In chat, present only the summary + critical tier; the file holds the full detail.

## Phase 5: Fix (post-approval only)

After the user approves the report (or picks a subset), fix in priority order. Standard remedies:

| Violation | Remedy |
|-----------|--------|
| Tests of private helpers | Test the same logic through the public API that exercises it; if unreachable publicly, either export it (justified) or delete the test (logic covered indirectly) |
| Handler tests calling `handle*Typed` directly | Route real HTTP requests through public `SetupSubrouters` with `httptest` — keep the fakes, change the entry point |
| Tests of the fake itself | Delete the self-tests; use the fake in tests of real production code |
| Wrong-module test file | Move to the repo owning the tested package |
| Misnamed/duplicated test file | Rename to match content; merge duplicated cases into the canonical file |
| Fragmented tiny files | Merge into the neighboring file covering the same subsystem |
| Vacuous tests | Delete, or deepen: actually invoke the callback/behavior and assert outcomes |
| SQL-string assertions | Assert on returned rows/state via the fake DB, not query text |
| Private-field test wiring | Add an exported option/constructor param if the seam is legitimate; otherwise construct via public API |
| Wrong-directory test | Move to the component's own `__tests__/` folder |

**Verification after fixes:** run the full test suite with `-race` (Go) / the project's test command (frontend). Every rewritten test must still assert the same behavioral contract — the goal is changing *what surface* tests target, not losing coverage. If moving a test from private-helper to public-API loses an edge case that is genuinely unreachable publicly, say so explicitly and let the user decide (export the helper vs. drop the case).

## Anti-patterns to avoid

- **Don't mechanical-delete private-helper tests without replacement coverage** — check the logic is reachable and asserted through the public surface first
- **Don't penalize same-package declaration alone** — only the symbols touched matter
- **Don't demand mock elimination** — behavioral fakes and httptest/MSW are the correct pattern; only expectation-verification is the smell
- **Don't merge test files across genuinely distinct concerns** to satisfy Rule 3 mechanically — per-stage/per-method splits in large packages are justified
- **Don't fix before report approval** — the user reviews the plan first
