---
name: pr-changelog
description: >
  Generate an architecture-level change summary and critical risk report for a
  GitHub PR or commit range. Categorizes changes into New, Updated, and Removed
  using concise, simple, and accurate words focused on what changed. Highlights
  critical code path changes in detail when high risks are found. Default output
  is Markdown with ASCII diagrams. Generates HTML with Mermaid diagrams only
  when explicitly requested. Triggers on "changelog", "what changed in PR",
  "summarize PR", "release notes", or "/pr-changelog".
---

# PR Changelog & Critical Risk Report

Generate a report that covers two goals:

1. **Change Summary**: What was added, what changed, and what was removed at the architecture level.
2. **Critical Risks**: Potential high risks found on critical code paths.

Default output is **Markdown with ASCII diagrams**. Generate self-contained HTML with Mermaid diagrams only when the user explicitly requests HTML output.

## Core Reporting Principles

- **Default Behavior (Architecture Level — What, Not How)**: Use concise, clear, simple, and accurate words. Describe changes at the architecture level (system contracts, component boundaries, state machines, data models, and user-visible behavior). Focus on **what** changed. Do not expand on **how** the code implements the change.
- **High-Risk Exception (Critical Code Paths — Detailed How and Why)**: When the review identifies high risks, highlight the critical code path changes in detail. Trace the exact execution path, explain how the code changed, state the trigger condition, and describe the failure impact.

## Parameters

| Param | Default | Description |
|-------|---------|-------------|
| `PR` | — | GitHub PR number or URL. Mutually exclusive with `RANGE`. |
| `RANGE` | — | Commit range `A..B` or space-separated SHAs. |
| `WORKTREE` | repo root | Git workspace directory. |
| `FORMAT` | `markdown` | `markdown` (default) or `html`. Use `html` only when the user explicitly requests it. |

Resolve target priority in this order: explicit PR → explicit range → current branch PR → uncommitted changes.

## Workflow

### 1. Gather Context

```bash
# PR mode
gh pr view <N> --json title,body,files,additions,deletions,headRefName,baseRefName
git diff <base>...<head> --stat -- '*.go' '*.ts' '*.tsx' '*.sql' ':!*/dist/*' ':!*/node_modules/*'
git log --oneline <base>..<head>

# For each changed source file (not dist/build artifacts):
git diff <base>..<head> -- <path>
```

Read the full diff for every source file. Skip generated or `dist` assets and record them as "Rebuilt frontend assets" in a single line.

### 2. Classify Changes and Assess Critical Risks

**Change Categories**: `New` · `Updated` · `Removed`.

**Significance Rating** (rate every item 1–5):

| Rating | Meaning | Examples |
|--------|---------|---------|
| ★★★★★ | Breaking change, new state machine, new public API contract | New enum value, renamed URL path, session eligibility flip |
| ★★★★ | New capability or endpoint, major flow change | New handler, new migration, new frontend page, transactional revocation |
| ★★★ | Notable behavior change that affects edge cases | SQL filter widening, error classification, cookie scope change |
| ★★ | Supporting change, secondary effect | Helper function, signature update, CI fix |
| ★ | Minor polish, config tweak, rebuilt assets | Rebuilt dist bundles, badge addition |

Sort all entries within each category by significance from highest (★★★★★) to lowest (★).

**Critical Risk Assessment**:

Inspect every modified critical code path for high-risk changes:

- Authentication, authorization, token validation, or session lifecycle changes.
- Concurrency, lock ordering, background goroutines/workers, or race conditions.
- Database transactions, data integrity constraints, or destructive/locking schema migrations.
- External payment, billing, webhook, or security-sensitive API boundaries.
- Error handling changes that drop errors, skip rollbacks, or alter fallback behavior on critical paths.

For each potential high risk found, record the concrete code path (`file:line` and function chain), the exact logic change, the failure mode, and the blast radius.

### 2b. Verify Every Critical Risk Against Actual Code

**This step is mandatory. Do not skip it.**

Diffs show what changed, but not the surrounding logic that determines whether a risk is real. Before including any item under `## ⚠️ Critical Risks`, you **must** read the actual source files to verify the claim.

**Verification procedure for each candidate risk:**

1. **Read the full function or method** that contains the change — not just the diff hunk. Use `Read` or `cat` on the file at the relevant commit to see the complete surrounding code.
2. **Trace callers and callees** on the affected path. Use LSP `findReferences`, `incomingCalls`, `outgoingCalls`, or `grep` to find who calls the changed function and what it calls next.
3. **Check for existing guards, rollbacks, retries, or compensating logic** that the diff alone does not show. A change that looks risky in isolation may already be protected by upstream or downstream safeguards.
4. **Confirm the failure mode is reachable** from a real execution path, not a theoretical edge case. State the concrete trigger condition (input, state, timing) that causes the failure.

**After verification, classify each candidate risk:**

| Verdict | Action |
|---------|--------|
| **Verified** — code confirms the risk is real and reachable | Include in `## ⚠️ Critical Risks` with full detail. |
| **Mitigated** — existing guards or compensating logic reduce the risk | Exclude from Critical Risks. Note briefly in the relevant change item if appropriate. |
| **Unverified** — cannot confirm from the available code | Exclude from Critical Risks. Do not report speculative or theoretical risks. |

**Rules:**

- Never report a risk based solely on the diff without reading the surrounding source.
- Never report a risk described with hedging language ("might", "could potentially", "may") unless code confirms it.
- Every verified risk must cite the exact file, function name, and line range that contains the vulnerable logic.
- If the codebase is too large to trace fully, state the verification depth reached and mark the risk as "partially verified" rather than omitting verification entirely.

### 3. Identify Diagram-Worthy Patterns

| Pattern | ASCII (default) | Mermaid (HTML only) | When |
|---------|-----------------|---------------------|------|
| New enum value / state | State list + transition arrows | `stateDiagram-v2` | New `customer_state`, `user_state`, or similar enum |
| State transition changes | Transition arrows with labels | `stateDiagram-v2` | Gating logic changes |
| New route / endpoint | Horizontal ASCII flow | `flowchart LR` | New HTTP handlers or API endpoints |
| Data model changes | ASCII boxes or a plain table | `erDiagram` | New tables, columns, indexes, or constraints |
| Flow / sequence changes | Vertical ASCII flow | `flowchart TD` | Login/signup flow redirect or critical risk execution path |

### 4a. Generate Markdown Output (default)

Structure the document in this order:

1. **Header**: `# Changelog: <PR title> (#<N>)`, PR link, stats line (+additions/−deletions · file count · commit count).
2. **Architecture Summary**: 1–3 concise sentences that state what changed at the architecture level.
3. **Critical Risks** (`## ⚠️ Critical Risks`):
   - If high risks exist: list each **verified** risk with its severity, the affected critical code path (`file:line` and call chain), a detailed explanation of how the code path changed, the failure impact, and a brief note on what verification confirmed (e.g., "Verified: no rollback in caller `CloseSession()` at `session.go:142`").
   - If no verified high risks exist: write `None identified.`
   - Do not include speculative or unverified risks.
4. **Diagrams**: ASCII diagrams in fenced code blocks, before the category sections.
5. **Change Sections** in order: `## 🟢 New` · `## 🟡 Updated` · `## 🔴 Removed`:
   - Start each section with a **summary table** (stars · item · badge · one-line architecture description).
   - Follow with **detail entries** (concise architecture-level description and source file links) sorted by significance from highest to lowest.
   - Include a **compatibility table** (before/after/impact) in the `Updated` section for breaking changes.

ASCII diagram conventions:

- Wrap every diagram in a fenced code block with language `text`.
- Use `[state]` or `+---+` boxes, `-->` for transitions, and `|` for vertical links.
- Keep labels short. Put one action per arrow label.

State transition example:

```text
[draft] --submit--> [pending] --approve--> [active]
                       |
                       +--reject--> [rejected]
```

Route / flow example:

```text
[client] --POST /login--> [auth handler] --valid--> [session cookie] --> [dashboard]
                              |
                              +--invalid--> [401 + /login?error=1]
```

Data model example:

```text
+--------------+        +-------------------+
| users        |        | sessions          |
+--------------+        +-------------------+
| id (PK)      | 1----* | id (PK)           |
| email        |        | user_id (FK)      |
| state (enum) |        | revoked_at (new)  |
+--------------+        +-------------------+
```

### 4b. Generate HTML Output (explicit request only)

Read the template at `assets/template.html`. Populate in this order:

1. **Header**: PR title, link, stats (+additions/-deletions, file count, commit count), and architecture summary.
2. **Critical Risks**: Prominent callout section before the diagrams when high risks exist on critical code paths.
3. **Diagrams**: Most impactful Mermaid diagrams (state machine, flow) before the tabs.
4. **Tabbed sections** (🟢 New · 🟡 Updated · 🔴 Removed):
   - Start each tab with its **summary table** (compact one-line rows: stars · title · badge · description).
   - Follow with **detail cards** (concise description, source links) sorted by significance from highest to lowest.
   - Include a **compatibility table** (before/after/impact) in the `Updated` tab for breaking changes.

### 5. Writing and Output Rules

- **Markdown (default)**: Write to `<repo-root>/changelog-pr<N>.md` (or `changelog-<base>..<head>.md` for ranges).
- **HTML (explicit request only)**: Write to `<repo-root>/changelog-pr<N>.html` (or `changelog-<base>..<head>.html` for ranges). HTML must be self-contained with inline CSS and Mermaid via CDN.
- **Word choice**: Use concise, clear, simple, and accurate words. Avoid filler words and vague qualifiers.
- **Default detail level**: Keep standard item descriptions to **one sentence** at the architecture level — state **what** changed, not **how**.
- **High-risk detail level**: For high-risk changes on critical code paths, provide full code-path details (call chain, exact logic change, trigger condition, and impact) in `## ⚠️ Critical Risks`. Every risk must be verified against the actual source code per Step 2b — never report speculative risks.
- **Breaking changes**: For `Updated` items with breaking behavior, always include a before/after/impact row in the compatibility table.
- **Generated assets**: Count frontend `dist` or build artifacts as a single "Rebuilt frontend assets" item at ★.
- **Mermaid quoting rule (HTML output only, Mermaid v11+)**: All node labels, edge labels, and decision text in `flowchart` diagrams MUST use double quotes — e.g. `A["text"]`, `B{"decision?"}`, `-->|"label"|`. Unquoted text with special characters (`/`, `?`, `+`, `→`, spaces) causes syntax errors. `stateDiagram-v2` and `erDiagram` do not require quotes.

## Content Guidelines

### What to include (Architecture Level — Default)
- New database enum values, tables, indexes, and migrations
- New HTTP endpoints or route contract changes
- New domain model types, constants, and public interfaces
- Behavior changes that affect callers, consumers, or system boundaries
- State machine transitions
- Cookie, session, or authentication policy changes
- Frontend user-visible changes
- Removed capabilities

### What to highlight in detail (Critical Code Paths — High Risk Only, Verified Against Source)
- Auth, permission, or session gating changes that alter access control on critical paths
- Transaction boundary changes, missing rollbacks, or non-atomic multi-step writes
- Concurrency, channel, or lock changes that can cause deadlocks or data races
- High-impact SQL query or migration changes that can lock tables or drop data
- Error-handling or retry changes on critical execution paths that risk silent failure

**All items above require Step 2b verification before inclusion. Do not list a risk unless you have read the source code and confirmed the failure mode is reachable.**

### What to exclude
- Test file changes (unless they reveal undocumented behavior contracts)
- Build or CI config tweaks (unless they change developer workflow)
- Internal refactoring that preserves architecture contracts and carries low risk
- Import reorganization, comment updates, and formatting
- Generated or `dist` file diffs (collapse into a single ★ line)
- `AGENTS.md` or documentation updates (unless they define new contracts)
