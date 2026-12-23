---
name: code-verification-context
description: Prepare a compact, self-contained verification context (with embedded neutral change map, quarantined author intent, export-surface inventory, call-site prop/pattern census, and conditional call/transaction topology) plus a standalone neutral changelog from a git commit range or patch file. Deduplicates code into a symbol registry using fidelity tiers ([DIFF], [FULL], [GUARD], [TYPE], [SCHEMA], [SLICE], [TEST]) so an independent cross-model reviewer without filesystem access can detect live regressions, broken contracts, transaction/lock hazards, security/scope leaks, and missed callers without false positives.
---

# Code Verification Context — Compact Cross-Model PR Review

## Purpose

Given a git commit range or `.patch` file, produce self-contained review artifacts for blind cross-model verification:

- **Verification context** (`<commit-sha>-verification-context.md`): A single self-contained Markdown document containing a verified neutral change map, quarantined author-stated intent, a conditional symbol-anchored call/transaction topology diagram, referenced domain types and export inventories, security/authorization guards, schema/SQL consumers, blast-radius callers (with exact call-site prop/pattern telemetry when high-fan-out callers are compressed), third-party dependency/selector verification, and test deltas. An independent model can audit the change end-to-end by attaching this one file alone.
- **Standalone neutral changelog** (`changelog-<base>..<head>.md`, or `<commit-sha>-changelog.md` for patch input): Architecture-level `New` / `Updated` / `Removed` summary for human PR review and release documentation.
- **Optional all-in-one review bundle** (`<commit-sha>-review-bundle.md`, when `--bundle` is passed): Prepends the review prompt template directly above the verification context for single-paste workflows.

The neutral change map establishes verified structural facts, quarantined author intent exposes promised-vs-implemented gaps, and the evidence blocks plus call-site telemetry provide raw proof (including explicit `0 call sites` negative proofs) so the remote reviewer distinguishes live regressions from latent contract traps without guessing about omitted files.

## Invocation

```text
/code-verification-context <commit-range-or-patch> [--bundle]
```

- **commit-range-or-patch**: A git revision range (e.g., `HEAD~1..HEAD`, `main..feature-branch`) or a path to a `.patch` / `.diff` file.
- **`--bundle`** *(optional)*: Also write `<commit-sha>-review-bundle.md` combining `assets/review-prompt-template.md` and the verification context into one pasteable file.

**Examples:**
- `/code-verification-context main..HEAD`
- `/code-verification-context /tmp/tenant-scope.patch --bundle`

## Workflow

### Phase 1: Verify Base State, Extract Diff & Triage Changes

1. **Resolve Input Mode & Align Source Tree (Mandatory Before Any Grep or File Read):**
   - **If input is a commit range (`<base>..<head>`):**
     - Resolve `<commit-sha>` via `git rev-parse --short <head>`.
     - Run `git diff --name-status <base>..<head>` and `git diff -U3 <base>..<head>`.
     - Check whether the current checkout matches `<head>` (`git rev-parse HEAD` vs `git rev-parse <head>`) with a clean working tree. If `HEAD` differs from `<head>` or has unrelated local modifications, either inspect files strictly at `<head>` (`git show <head>:<path>`, `git grep <pattern> <head>`) or create a temporary detached worktree (`git worktree add --detach <tmp-dir> <head>`) for Phase 3 context collection.
   - **If input is a `.patch` / `.diff` file:**
     - Never pass a patch file path directly to `git diff <patch>`.
     - Extract `<commit-sha>` from the patch's `From <sha>` header if present; otherwise compute the 7-character SHA-256 prefix of the patch file (`shasum -a 256 <patch> | cut -c1-7`).
     - Verify patch applicability against the repository (`git apply --check <patch>`). If `git apply --check` fails, stop and report the base-commit mismatch rather than silently collecting `[FULL]` or `[SLICE]` context from a mismatched revision.
     - Create a temporary detached worktree at `HEAD` (`git worktree add --detach <tmp-dir> HEAD`), apply the patch inside `<tmp-dir>` (`git apply <patch>`), and run `git diff --name-status`, `git diff -U3`, `git diff -W`, and all Phase 3 searches inside `<tmp-dir>`. Record `<tmp-dir>` for mandatory cleanup in Phase 9.

2. **Noise Stripping & High-Fan-Out Migration Compression:**
   - Drop hunks *only* for lockfiles (`go.sum`, `package-lock.json`, `pnpm-lock.yaml`, `bun.lock`, `Cargo.lock`), generated artifacts (`*.pb.go`, `mock_*.go`, `*_gen.go`, generated `openapi.yaml`), `atlas.sum`, and pure whitespace-only diffs.
   - **CRITICAL INVARIANT:** **Never** silently drop a modified hand-written source, router, middleware, handler, service, repository, shared UI shim, style engine, CSS, domain type, schema, migration, or SQL file. Every modified non-generated file MUST be accounted for in the Symbol Index and Evidence Blocks.
   - **High-Fan-Out Call-Site Compression (`>25` repetitive mechanical caller files, e.g., framework/API migrations):** Core modules, shims, engines, types, routers, schemas, CSS, and dependency manifests MUST still appear as full/diff evidence blocks (`[DIFF]`, `[FULL]`, `[GUARD]`, `[TYPE]`, `[SCHEMA]`). Purely repetitive per-page/per-caller import and JSX/call-site rewrites may be consolidated into a `[MANIFEST]` diffstat table (`M1`) **ONLY IF** paired with a mandatory **Call-Site Prop & Pattern Census** (see Phase 3.6) so the blind reviewer never guesses how omitted callers use the shared API.

3. **Extract Author-Stated Intent (Quarantined):**
   - For commit ranges, read `git log --format="%h %s%n%b" <base>..<head>`. For `.patch` files, read the `Subject:` and commit message headers (if present).
   - Distill 2 to 4 concise bullets stating what the author *claims* to fix, add, or enforce. If no commit/patch message exists, record `None provided (raw diff input)`. Keep these claims strictly quarantined for `## Author-Stated Intent (Unverified Claims)`—never copy unverified claims into the Neutral Change Map.

4. **Change Triage:** Categorize the diff into all applicable blast-radius profiles:
   - **Isolated Logic:** Internal algorithm tweaks or pure self-contained additions.
   - **Boundary / Signature / Contract / Shim Changes:** Altered parameters, return types, struct fields, component prop contracts, compatibility shims, interfaces, renamed symbols, or changed error semantics (e.g., returning `nil` vs `ErrNotFound`).
   - **Handler / Entry-Point / Route Changes:** HTTP/RPC handlers, route/middleware registrations, input/output DTOs, auth/ReBAC checks, validation guards.
   - **Schema / Partitioning / Rollout Changes:** Any `ALTER TABLE`, `CREATE TABLE`, `CREATE INDEX`, or data migration—especially tenant/isolation columns (`scope`, `workspace_id`, `tenant_id`, `deleted_at`) or lock-sensitive DDL on live tables.
   - **Removed Guard / Invariant Check (Base or Intra-Range):** Any deleted auth check, validation/dropped-prop guard, mutex/lock, transaction wrapper, or SQL `WHERE` predicate—including guards introduced and later removed within `<base>..<head>` when referenced by commit messages or code comments.
   - **Removed Workaround / Heuristic & Third-Party Coupling:** Any deleted subquery/fallback, framework replacement, or CSS/DOM code coupling directly to third-party internal selectors (e.g., `.ant-*`, `.Mui*`, `.cm-*`).
   - **Resource / Transaction / Concurrency / Lifecycle Changes:** Hunks touching transactions (`WithTx`, `BEGIN`/`COMMIT`), `defer`, mutexes/`Unlock`, channels, goroutines, DOM observers, stylesheet/cache eviction, or multi-step writes.
   - **Test Deltas:** Changes inside `*_test.go`, `*.spec.*`, or `__tests__/` directories.

### Phase 2: Generate the Neutral Changelog

1. If `pr-changelog/SKILL.md` exists in the workspace or skill library, apply its commit-range handling, source inspection, architecture-level descriptions, and Markdown naming rules. Otherwise, derive the changelog directly from the verified diff and source files using the rules below.
2. Write the standalone file `changelog-<base>..<head>.md` for a commit range, or `<commit-sha>-changelog.md` for a patch file. Do not generate HTML.
3. Also prepare a compact `## Neutral Change Map` section using the exact same verified facts to embed directly inside `<commit-sha>-verification-context.md` (eliminating mandatory two-file uploads for remote review).
4. Organize entries under `### New`, `### Updated`, and `### Removed` (`##` in the standalone file). State only changes verified in the diff or source, citing file paths.
5. **Intra-Range Scaffolding Rule:** Under `Removed`, list only symbols, files, or dependencies that existed at `<base>` and are absent at `<head>`. Do **not** list temporary helpers/guards added and deleted within `<base>..<head>` under `Removed` unless explicitly labeled `(intra-branch scaffolding added in <sha1> and replaced in <sha2>; not present at <base>)` together with their exact pre-removal caller count.
6. **Export Accuracy Rule:** Never list a symbol in prose as a new runtime component/function if the module exports only its TypeScript type/interface (e.g., `type ChipProps` without a `Chip` component).
7. Exclude significance stars, risk or severity ratings, `Critical Risks`, findings, readiness scores, and review recommendations. Never repeat unverified claims from commit messages or PR descriptions here. Keep the change map outside the code-evidence line budget.

### Phase 3: Collect Context via Fidelity Tiers

Assign every unique code or schema unit a sequential Symbol ID (`S1`, `S2`, ...). Collect evidence using these seven fidelity tiers:

1. **`[DIFF]` (Primary Evidence for Isolated Logic, CSS, Manifests & Migrations):**
   - Standard `-U3` unified diff hunk (`git diff -U3`) for self-contained logic, CSS, `package.json`/`go.mod`, or migration scripts.
   - **Dependency Version Context:** When `package.json`, `go.mod`, or `Cargo.toml` is diffed, `-U3` often omits unchanged lines holding the target library version (e.g., `"antd": "6.7.3"` when `@mui/*` lines above it are deleted). Always extract and annotate the exact resolved versions of target/retained libraries referenced by the diff from `package.json` or the lockfile.

2. **`[FULL]` (Complete File or Native Function-Scoped Diff — No Hand-Stitched Markers):**
   - Mandatory whenever a hunk modifies resource management (locks, transactions, `defer` statements, channels, goroutines, DOM observers, cache/sheet eviction), error return semantics, loop control flow, or cascade/cleanup ordering.
   - For modified files, generate the enclosing function diff natively using `git diff -W` (`--function-context`) against the verified base so hunk headers (`@@ -a,b +c,d @@`) and `+` / `-` markers remain line-accurate. Never manually type `+` / `-` markers into a raw file read.
   - **Paired Composite Primitives:** When slicing an interactive child primitive (e.g., `MenuItem`, `Tab`, `Step`), always include its paired parent container/controller (`Menu`, `Tabs`, `Stepper`) from the same module so focus, keyboard handling, and context responsibilities are not evaluated in isolation.

3. **`[GUARD]` (Route Wiring, Input Struct & Entry-Point Authz/Validation Context):**
   - Whenever a diff adds/modifies an HTTP/RPC handler, modifies a handler input struct, alters auth assumptions, or calls a modified service method from a handler:
   - Include:
     1. The **route/RPC registration line(s)** showing attached middleware (auth, tenant resolution, rate-limiting) whenever the handler is new or touches auth/tenant scope.
     2. The **handler input/request struct** (including struct validation tags).
     3. The **enclosing handler function from its auth/ReBAC/validation guards down through the service call** (generated via `git diff -W` if modified, or exact file slice with line numbers if unmodified). This prevents false alarms on upstream validation and exposes authz mismatches (e.g., hardcoded `'global'` scope in a ReBAC check while passing request scope to the service).

4. **`[TYPE]` (Referenced Domain Structs, Enums, Error Contracts & Complete Export Inventories):**
   - Whenever modified signatures, handler payloads, repository scanners, or altered error paths reference non-trivial domain structs, interfaces, enum constants, nullable DB wrapper types, or custom/sentinel errors (`ErrNotFound`, domain error codes) defined in unchanged files, include compact definitions (`file:Lstart-Lend`) so the reviewer can verify zero-value safety, pointer nilability, JSON/DB tags, and error-matching contracts (`errors.Is` / `errors.As`).
   - **Complete Export Surface Inventory (Mandatory When Partially Slicing Large New/Rewritten Modules):** Whenever a new or heavily rewritten barrel, shim, or shared module exceeds budget and cannot be included line-1-to-EOF in `[FULL]` (e.g., showing `L75-560` of a 1,600-line shim), include a compact `[TYPE]` Export Inventory listing **100% of the module's exports** partitioned into:
     1. **Runtime Components / Functions** (noting for each whether its contract is closed/strictly typed, pass-through library `ComponentProps`, or open `any`/`AnyProps`),
     2. **Type-Only Exports** (`export type` / `export interface` with *no* runtime symbol—preventing reviewers from hallucinating runtime components like `<Chip>` when only `ChipProps` exists), and
     3. **Constants / Direct Re-exports**.

5. **`[SCHEMA]` (Table Definition, Indexes, Constraints & Rollout Context — Mandatory for DB Changes):**
   - Whenever a table is created or modified (`ALTER TABLE`, migration SQL, or `schema/.../TABLE/*.sql`), include:
     - The full table definition (columns, types, nullability, defaults, `PRIMARY KEY`, `UNIQUE`, `CHECK`, and `FOREIGN KEY` constraints—including inbound `ON DELETE` rules referencing the table if cascade behavior is relevant).
     - **All existing `CREATE INDEX` definitions** on that table so the reviewer can verify whether new `WHERE` / `JOIN` / `ORDER BY` predicates are indexed.
     - Active triggers or RLS policies on that table (if present in `schema/`), plus explicit visibility into migration rollout mechanics (e.g., `CREATE INDEX CONCURRENTLY`, `NOT NULL` without `DEFAULT`, or table-rewriting `ALTER` statements).

6. **`[SLICE]` (Blast-Radius Consumers — Callers, Census Telemetry, Transactions, SQL, Removed Guards & Third-Party Selectors):**
   - **Signature Callers:** When a function signature, method interface, or struct contract changes, grep the verified target tree for **all** external callers. Account for 100% of callers (never leave the reviewer guessing). Include representative unmodified callers (`5-12` lines) or the entry-point `[GUARD]` if modified.
   - **Call-Site Prop & Pattern Census (Mandatory Whenever `>25` Callers Are Compressed into `[MANIFEST]`):** Never summarize high-fan-out callers with only a raw total count (e.g., `3,268 sx() call sites`, `155 importer files`). Run targeted grep/AST queries across the verified target tree and include a structured **Call-Site Census** block reporting exact counts (**including explicit `0 sites` negative proofs**) plus `5-10` line `[SLICE]` anchors for non-zero edge patterns:
     - **Branch & Prop-Combination Counts:** Count how many real callers hit each specialized branch or interacting prop pair in the shared module (e.g., `<TextField select>` with `label` [6 sites], `<TextField type="password">` with `borderless`/`startAdornment` [0 sites], `inputProps` with `min`/`max`/`step` [0 sites], `<Select>` passing both `renderSummary` AND `renderValue` [0 sites], `<Select fullWidth>` with overlay renderer [0 sites], `<MenuItem>` passing `onKeyDown`/`selected`/`ref` [0 sites]).
     - **Child / Argument Shape Distribution:** For container or DSL APIs, report actual caller argument shapes (e.g., `<Select>` children using `<Fragment>`: `0 sites`; `<MenuItem>` non-text JSX children: `1 pattern (<Checkbox/> + text)` with slice; `sx(...)` called at **module scope** `const X = sx(...)`: `2 sites` with exact `file:line` slices; `sx` with property-level functions `{ k: (t) => ... }`: `13 sites` and whether any sibling keys collide; `sx([...])` array inputs: `0 sites`; `sx` bare-tag/combinator nested keys: `0 sites`).
   - **Unchanged-Signature Behavioral & Transaction Callers:** When a function keeps its signature unchanged but adds multi-step writes, alters locking/idempotency, or changes returned error semantics, include immediate service/orchestrator callers (`10-20` lines) showing whether the call executes inside a transaction (`WithTx` / `tx`) and how returned errors are handled.
   - **Schema / SQL Consumers (Mandatory when adding/changing a partitioning or isolation column like `scope`, `workspace_id`, `tenant_id`, `deleted_at`):**
     - Grep `schema/` (PostgreSQL functions, views, materialized views, triggers, RLS policies) and application code (`service/`, `repo/`, `handler/`) for every SQL query referencing the modified table. Include compact slices of any `SELECT`, `UPDATE`, or `DELETE` lacking a filter on the column.
   - **Sibling CRUD & Parent Lifecycle Methods:** When a diff adds column filtering to `Create*`/`Assign*`/`Get*`/`List*` on a table, include the SQL queries/signatures of sibling `Update*`/`Delete*` methods on that table and parent lifecycle/cleanup routines (`DeleteScope`, `DeleteWorkspace`, `Cleanup*`) so missing filters or orphan records are visible.
   - **Removed-Guard Pre-Removal Scope & Replacement Sweep (Base & Intra-Range):** Whenever a diff removes an auth check, validation/dropped-prop guard, lock, transaction wrapper, or SQL `WHERE` filter—**or** when a comment/commit message notes a guard deleted mid-range—inspect the pre-removal commit (`git show <base>:<path>` or `git log -S <symbol> -p <base>..<head>`):
     1. Record the **exact pre-removal enforcement scope** (which exact functions/shims/routes called the guard and which inputs it checked—e.g., *"In `76ef7fc7^`, `warnDropped` checked 20 prop names and was invoked strictly in 4 shims (`TextField`, `Select`, `Autocomplete`, `Checkbox`); 0 of the other 81 exports ever invoked it"*).
     2. Search upstream callers, type contracts, router middleware, and DB constraints/RLS for the replacement mechanism, and include it as `[SLICE]`/`[TYPE]`—or record in `Scope & Omissions` that grep/schema inspection confirmed no replacement exists.
   - **Removed-Workaround & Third-Party Selector Verification Sweep:**
     - Whenever a diff deletes a legacy subquery/heuristic fallback or migrates away from a framework, grep the entire target tree for lingering occurrences of legacy selectors/patterns and include un-migrated matches.
     - Whenever new/modified code or CSS couples to **third-party internal CSS class names / DOM selectors** (e.g., `.ant-select-selector`, `.ant-select-selection-item`, `.ant-table-content`), grep `node_modules/<pkg>` (if present in the workspace) for each selector token and report verified existence vs. `0 matches in node_modules/<pkg>@<version>` (catching dead major-version selectors like antd-5 `.ant-select-selector` under `antd@6.7.3` as hard facts).

7. **`[TEST]` (Test Delta & Policy-Aware Gap Detection):**
   - Extract added or modified test cases/assertions (`git diff -U3`).
   - Read `AGENTS.md` (or repo testing conventions) **before** emitting any coverage note. Only record `Coverage note: modified symbol <Name> has no test delta` if project policy expects unit or integration tests for that layer.

### Phase 4: Build Conditional Call & Transaction Topology

Determine whether a topology diagram adds structural review value:

- **Trigger Condition:** Include `## Call & Transaction Topology` **only** when the diff:
  1. Spans 3 or more architectural layers (e.g., Router/Handler -> Service -> Repository -> DB Schema/PG Function, or Feature Callers -> Compat Shim -> Style/DOM Engine -> Third-Party Runtime), **OR**
  2. Modifies transaction boundaries, lock ordering, `defer` cleanup, lifecycle observers/reclamation, or async/goroutine handoffs, **OR**
  3. Adds or modifies a multi-tenant/partitioning filter (`scope`, `workspace_id`, `tenant_id`, `deleted_at`) where sibling or cleanup paths interact with the same table.
- If none of the trigger conditions hold, write `Omitted (isolated / single-layer change; control flow is fully linear in Evidence Blocks)` under the heading.
- **Strict Grounding Rules (When Included):**
  - Keep the Mermaid block between `6` and `20` lines (`flowchart LR` or `flowchart TD`).
  - **Zero Conceptual Boxes:** Every single node MUST cite a Symbol ID (`[S3]`) or verified `file:line` reference (e.g., `MW["router.go:L88 (RequireAuth)"]`).
  - Annotate edges only with source-verified facts (e.g., `-->|"inside db.WithTx (svc.go:L142)"|`, `-.->|"NO scope filter"|`). Never draw assumed callers or speculative runtime edges.

### Phase 5: Package Rules & Scope Boundaries

1. **Package Rules (`AGENTS.md`):** If `AGENTS.md` (or equivalent project instruction files such as `CLAUDE.md` / `CONTRIBUTING.md`) exists, extract concise rules governing:
   - Schema & zero-downtime migration workflows.
   - Authorization, ReBAC, and multi-tenant/scope isolation invariants.
   - Frontend/compatibility boundaries, formatting bans, and testing requirements/prohibitions (e.g., bans on sqlmock unit tests or `"No frontend unit tests"`).
   - If no rule file exists in the repository, state `None found in repository`.
2. **Complete Omissions Manifest (`Scope & Omissions`):** List:
   - Every stripped generated/lock file.
   - Exact resolved versions of key target/retained runtime dependencies when `package.json` / `go.mod` is modified or a library is targeted.
   - Exact grep counts, prop/branch census summary (including explicit `0 call sites` negative proofs), and verification status for omitted repetitive callers.
   - Exact pre-removal caller scope AND replacement verification results for any removed guards (both base-to-head and intra-range).

### Phase 6: Dynamic Budget & Safe Elision Check

1. **Dynamic Evidence Budget:**
   - **Standard diffs (1 to 10 modified non-generated files):** Target `450 to 800` evidence lines.
   - **Large cross-layer diffs (11 to 25 modified non-generated files):** Scale the ceiling dynamically using `400` base lines plus `45` lines per modified non-generated file, up to a hard cap of `1,800` evidence lines.
   - **High-fan-out migrations (`>25` modified non-generated files):** Reserve `1,200 to 2,200` evidence lines for 100% of core/shared modules (`[FULL]`/`[DIFF]`), complete Export Surface Inventories (`[TYPE]`), Call-Site Prop & Pattern Censuses + representative edge-case caller slices (`[SLICE]`), and Third-Party Selector Verification; list mechanical call-site migration files in `[MANIFEST]` (excluded from the code-evidence line count).
   - **Excluded Metadata:** `## Neutral Change Map`, `## Author-Stated Intent`, `## Call & Transaction Topology`, `## Symbol Index`, `[MANIFEST]` tables, and `## Verification Questions` do **not** count against the evidence line budget.
2. **Priority Order (Never Invert):**
   1. All modified core/shared/non-repetitive files (`[DIFF]`, `[FULL]`, `[GUARD]`) + complete Export Surface Inventory (`[TYPE]`) for any partially sliced module.
   2. `[SCHEMA]` definitions/indexes, `[TYPE]` contracts for modified boundaries, Call-Site Prop & Pattern Census (`[SLICE]`), pre-removal guard scope + replacement checks, third-party selector checks, transaction orchestrators, and un-updated SQL/PG-function/sibling-CRUD consumers (`[SLICE]`).
   3. Unmodified representative callers (`[SLICE]`), `[TEST]` deltas, and `AGENTS.md` rules.
3. **Safe Elision Guardrails:**
   - When over budget, fold *only* pure, non-branching boilerplate inside `[FULL]` or `[GUARD]` blocks using an explicit line-range marker:
     `// ... [elided L418-L439: pure struct-to-DTO field assignments; zero conditionals, locks, error checks, or SQL predicates] ...`
   - **Never elide** `if`/`switch` branches, early returns, error handling, auth/ReBAC checks, lock/unlock/`defer`/transaction calls, or SQL queries.
   - When a large module has independent pure pass-through components elided, its `[TYPE]` Export Surface Inventory MUST still account for every elided export name and prop-type category.

### Phase 7: Produce Verification Context

Write `<commit-sha>-verification-context.md` in the workspace root using this exact structure:

````markdown
# Code Context: <Commit Range or Patch Filename>

- **Target Repo State:** `<git short SHA>` (`<verified clean checkout | detached worktree + applied patch>`)
- **Companion Changelog:** `<changelog filename>` (embedded below under Neutral Change Map)
- **Budget:** `<evidence_lines> evidence lines (<N> symbols; metadata, manifest & change map excluded)`
- **Resolved Target Dependencies:** `<e.g., antd@6.7.3, @doublefin/orca-ui@1.8.0 | N/A (no external library boundary)>`
- **Scope & Omissions:** `<Stripped generated/lock files + export-inventory coverage + call-site census summary with explicit 0-site negative proofs + pre-removal guard scope & replacement status>`

## Change Summary (Source-Verified)
> <Summarize verified behavioral and contract changes in 1-2 factual sentences with zero risk claims or severity ratings.>

## Author-Stated Intent (Unverified Claims)
> Reviewer note: The bullets below come from commit/patch messages and are UNVERIFIED. Audit the Evidence Blocks to confirm whether each claim is completely and safely implemented.
- <Distilled claim 1 from commit/patch message, or "None provided (raw diff input)">

## Neutral Change Map
### New
- <Source-verified additions with file references, or "None">

### Updated
- <Source-verified behavioral/contract updates with file references, or "None">

### Removed
- <Source-verified removals against <base> with file references, or "None">

## Call & Transaction Topology
```mermaid
flowchart LR
  MW["router.go:L88 (AuthMW)"] --> S4["[S4] Handler.AssignItem"]
  S4 --> TX["[S6] svc.go:L102 (db.WithTx)"]
  TX --> S5["[S5] Repo.Assign (filters scope)"]
  S7["[S7] Repo.DeleteParent (NO scope filter)"] -.-> S1[("[S1] orca.items")]
  S5 --> S1
```

## Symbol Index
| ID | Tier | Symbol / Path | Role |
|---|---|---|---|
| S1 | `[SCHEMA]` | `schema/orca/TABLE/items.sql` + `INDEX/...` | Table definition, constraints, + all existing indexes |
| S2 | `[DIFF]` | `migrations/20261127_add_scope.sql` | Migration SQL |
| S3 | `[TYPE]` | `domain/item/types.go:L12-38` | `Item` struct, `Scope` enum, `ErrScopeMismatch`, + Export Inventory |
| S4 | `[GUARD]` | `router.go:L88` + `handler/item.go:L410-465` | Route middleware + input DTO + ReBAC/validation guards |
| S5 | `[FULL]` | `repo/item_repo.go:L18-54` | Modified repository write (`git diff -W`) |
| S6 | `[SLICE]` | `service/item_svc.go:L95-118` | Unchanged-signature service transaction caller + Call-Site Census |
| S7 | `[SLICE]` | `repo/item_repo.go:L137-152` | Unmodified sibling `DeleteParent` SQL lacking `scope` filter |
| S8 | `[TEST]` | `repo/item_repo_test.go:L80-112` | Updated integration test assertions |

## Evidence Blocks

### [S1] `[SCHEMA]` `schema/orca/TABLE/items.sql` + Indexes
```sql
-- Full CREATE TABLE, constraints, and all CREATE INDEX definitions
```

### [S5] `[FULL]` `repo/item_repo.go:L18-54`
```diff
@@ -18,12 +18,15 @@ func (r *Repo) Assign(...) error {
...
```

## Architectural Guidelines (`AGENTS.md`)
- <Applicable project rules covering schema/zero-downtime migrations, authz/ReBAC/tenant isolation, compatibility boundaries, and testing policy/prohibitions>

## Verification Questions
1. <Specific invariant check strictly answerable from the Evidence Blocks above and grounded in a real call-site pattern, citing exact `[Sn]` IDs>
````

### Phase 8: Verification Question, Census, Topology & Intent Hygiene (Anti-Hallucination Audit)

Before finalizing `<commit-sha>-verification-context.md`, audit the document against six mandatory checks:

- **Rule 1 (No Blind-Spot Questions):** Never ask whether an omitted file or symbol contains a field, middleware, caller, or index (e.g., *"Do handler input structs validate `Scope`?"* or *"Are all callers updated?"*). Resolve those facts via grep/file reads in Phase 3, include the proof in `[GUARD]`/`[TYPE]`/`[SLICE]`, and state the verified count in `Scope & Omissions`.
- **Rule 2 (Evidence-Grounded Questions Only):** Every question in `## Verification Questions` must be answerable solely from the `[Sn]` blocks present in the file.
- **Rule 3 (No Unexercised Hypothetical Baiting in Questions):** Never write a Verification Question asking the reviewer to trace a multi-prop or edge-case caller combination (e.g., *"For a `multiple` select that passes both `renderSummary` and `renderValue`..."*) unless Phase 3 grep confirmed `>= 1` live call site in the repository actually passes that combination! If you intentionally include a contract-level question for a `0`-caller branch, you MUST prefix or annotate it `(0 current repo call sites — latent contract check)` so the reviewer does not report a false live regression.
- **Rule 4 (Export & Negative-Proof Audit for Compressed Callers):** Whenever `[MANIFEST]` compresses high-fan-out callers or a large shim/module is partially sliced, verify that:
  1. Every export of the partially sliced module is listed in `[TYPE]` (explicitly separating type-only exports like `ChipProps` from runtime components),
  2. Plausible prop/child/lifecycle patterns (e.g., module-scope `sx()`, callback-valued `sx`, array `sx`, `<Fragment>` option groups, `renderSummary`+`renderValue`, password+`borderless`) have exact counts (including `0 sites`) and representative non-zero `[SLICE]` blocks,
  3. Removed guards (including intra-range guards mentioned in comments) state their exact pre-removal caller count/scope, and
  4. Third-party CSS/DOM selectors in new code or migrated `sx` blocks have been checked against `node_modules/<pkg>` when locally installed.
- **Rule 5 (Topology Grounding Audit):** If a Mermaid diagram is present, verify that every node cites an `[Sn]` ID or verified `file:line`, and that no edge depicts an unverified call or assumed middleware.
- **Rule 6 (Intent Quarantine Audit):** Confirm that unverified commit/PR claims appear *only* inside `## Author-Stated Intent (Unverified Claims)`, and that `## Change Summary` and `## Neutral Change Map` report only source-verified facts without risk verdicts.

### Phase 9: Clean Up & Deliver

1. **Clean Up Temporary Worktree:** If Phase 1 created a temporary `git worktree` (for `.patch` application or non-`HEAD` revision inspection), remove it cleanly (`git worktree remove --force <tmp-dir>`) so the user's repository remains untouched.
2. **Write Artifacts:**
   - Write `<commit-sha>-verification-context.md` and `changelog-<base>..<head>.md` (or `<commit-sha>-changelog.md`) to the workspace root.
   - If `--bundle` was passed, read `assets/review-prompt-template.md` (relative to this skill's base directory) and write `<commit-sha>-review-bundle.md` containing the review prompt followed by `\n\n---\n\n` and the full contents of `<commit-sha>-verification-context.md`.
3. **Print Summary:** Print all generated output paths and a 1-line compaction summary (e.g., `Wrote abc1234-verification-context.md (615 evidence lines, 12 symbols, dropped 3 generated/lock files) and changelog-main..HEAD.md`).
4. **Output the Review Prompt Inline:** Read `assets/review-prompt-template.md` (relative to this skill's base directory) and print its full content directly in the conversation inside a **4-backtick fenced code block** so nested triple-backtick blocks render intact.
5. **Print Usage Instructions:**
   ```text
   To run an independent cross-model review (Claude, GPT, Gemini):
   1. Copy the review prompt above (or upload <commit-sha>-review-bundle.md if --bundle was used)
   2. Attach <commit-sha>-verification-context.md (single file — neutral change map is already embedded)
   3. Optional: use changelog-<base>..<head>.md for human PR descriptions or release notes
   4. The reviewer model will evaluate the evidence across all review lenses and score readiness independently
   ```
6. Do **not** stage or commit any generated artifact files.

## Invariants

- **Zero Silent File or Export Drops:** Every modified non-generated file must appear in the Symbol Index/Evidence Blocks (or in `[MANIFEST]` + a verified Call-Site Census for `>25`-file mechanical migrations), and any partially sliced module must carry a 100% Export Surface Inventory separating runtime exports from type-only exports.
- **Verified Revision Alignment:** Never grep or slice files from a dirty or mismatched working tree; always inspect `<head>` or a verified temporary worktree with the `.patch` cleanly applied.
- **Native Diff Fidelity & Paired Widgets:** Use `git diff -W` for function-expanded diffs rather than hand-stitching `+` / `-` markers, pair interactive child primitives (`MenuItem`) with their parent controllers (`Menu`), and never elide branching logic, error handling, locks, or SQL predicates.
- **Guard- & Wiring-Inclusive Handler Slices:** Never show a handler calling a service method without also surfacing its input struct, route/middleware registration (when new or auth-relevant), and auth/ReBAC/validation guards above the call.
- **Data-Model, Guard-Archaeology & Third-Party Blast Radius:** Surface table definitions/indexes/RLS/sibling CRUD for partitioning changes; surface exact pre-removal caller scope (`git show` / `git log -S`) plus replacement status for deleted guards (base or intra-range); and verify resolved dependency versions and third-party CSS/DOM selectors against `node_modules` when coupling to external libraries.
- **Quarantined Intent & Zero Hypothetical Baiting:** Separate unverified commit claims from the source-verified Neutral Change Map, ground every topology node in `[Sn]` or `file:line`, record explicit `0 call sites` negative proofs in the Call-Site Census, and never pose unexercised prop combinations in Verification Questions without labeling them `(0 current repo call sites — latent contract check)`.
