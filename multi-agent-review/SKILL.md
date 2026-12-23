---
name: multi-agent-review
description: "Ultra-fast, thorough 7-agent parallel code review. Gathers context ONCE, dispatches 7 tool-less specialized agents (Architecture, Logic, Security, Performance, Completeness, Observability, State), and performs a single-pass adversarial synthesis. Use for high-stakes changes or large refactors. Auto-fixes ONLY Critical/Warning defects when FIX=true."
---

# Multi-Agent Review

## Overview

Deep, ultra-thorough code review dispatching **7 specialized review agents** in parallel, preceded by a single shared-context gathering phase and mandatory build verification. Produces a structured readiness score and auto-fixes findings via `dev-cycle`.

**Optimization Principle:** Gather once, fan out fast. To eliminate latency, the main agent builds a single **Context Packet**. The 7 sub-agents are pure analytical processors (no redundant file I/O) that output lean, strict findings. The main agent synthesizes and falsifies in one pass.

## Workflow

```text
0. Setup              (Resolve target, mode, and FIX flag -> progress file)
1. Shared Context     (Main agent ONLY: Gather PR/Diff + Deep Investigation + Dependency Traces)
2. Pre-Flight         (Build & test verification — MANDATORY)
3. Parallel Review    (7 tool-less sub-agents process the Context Packet concurrently)
4. Critical Synthesis (Main agent deduplicates, applies adversarial falsification, and scores)
5. Deliver            (Save report; post to GH or present)
6. Fix Findings       (OPT-IN: dev-cycle resolves ONLY Critical/Warning findings)
7. Re-Review          (Verify fixes; updated readiness score)
```

## Phase 0: Setup

### Parameters & Mode Selection

| Parameter | Default | Description |
|-----------|---------|-------------|
| `COMMITS` | *(empty)* | Space-separated SHAs/refs or range `A..B`. Triggers **Local Mode** (read-only through verdict). |
| `FULL` | `false` | **Full review flag.** In PR Mode, ignores prior reviews and reviews the complete `$BASE..$HEAD_REV` range. |
| `WORKTREE`| repo root | Directory path of the target git workspace. |
| `FIX` | `false` | **Auto-fix flag.** If `true`, auto-enters Phase 6 to fix Confirmed Critical/Warning findings. |

> 🛑 **Read-Only Guardrail (Phases 0–5):** NEVER run `git checkout` (except `detach` in PR mode), `git switch`, `git reset`, or any mutating `gh` command. Phases 0–5 permit writes only to the progress/findings files.

### Progress File (Mandatory)
Create `$WORKTREE/<friendly-title>-review-progress.md` to track the run. Record target, revisions, and status. Append agent outputs here immediately as they return. Never commit this file.

### Target Inference & Setup Logic
*(Execute exactly as originally defined: Resolve via PR number, COMMITS range, or infer from uncommitted WIP. For PR mode, use `git checkout --detach "$HEAD_REV"`. Support incremental reviews by checking `gh pr view <N> --json reviews` for prior skill verdicts unless `FULL=true`.)*

## Phase 1: Shared Context & Deep Investigation (Main Agent ONLY)

To prevent 7 agents from redundantly grepping the codebase, the **Main Agent** does all investigation upfront to build the **Context Packet**:

1. **Extract Diff & Intent:** Run `git diff` / `gh pr diff` and summarize the PR body.
2. **Deep File Reads:** Dynamically read full files (`git show`) for any changed surface area. 
3. **Trace Dependencies (Grep once):** 
   - Find upstream callers (`grep -r "ChangedSymbol"`) and downstream side-effects.
   - Verify schema changes, migration checksums (`atlas.sum`), and interface implementations.
4. **Compile the Context Packet:** Bundle the intent, diff slices, full-file context for critical files, and usage-site trace evidence into a single prompt payload.

## Phase 2: Pre-Flight Verification (MANDATORY)

Run build and test suites (e.g., `go build ./...`, `npm run typecheck`). 
Record results in the progress file. Do not block on failures, but pass the failure logs into the Context Packet so agents know if the baseline is already broken.

## Phase 3: Parallel 7-Agent Review

Dispatch 7 sub-agents **concurrently**. Pass the identical **Context Packet** and Pre-Flight results to all 7. 

**CRITICAL LATENCY GUARDRAIL:** Sub-agents must be **TOOL-LESS**. They must NOT execute shell commands, read files, or do repo searches. They rely 100% on the Context Packet. 

| Agent | Focus |
|-------|-------|
| **A1: Architect** | SOLID, boundaries, API contracts, backward compatibility, schema drift. |
| **A2: Logician** | Sync bugs, off-by-one, nil dereference, error paths, panic paths. |
| **A3: Sentinel** | Security: injection, auth bypass, CSRF, secrets, privilege escalation. |
| **A4: Performer** | N+1 queries, missing indexes, O(n²) loops, pool exhaustion, allocations. |
| **A5: Cartographer** | Completeness vs intent, orphaned TODOs, naming, missing docs. |
| **A6: Observer** | Test coverage, logging, metrics/tracing, observability. |
| **A7: Tracer** | Async lifecycles, concurrency (races/deadlocks), state transitions, stale refs, mount/unmount flows. |

### Sub-Agent Output Budget (Max 250 words)
Agents must NOT write summaries, pleasantries, or code regurgitation. They output ONLY a structured list of findings within their specific lens:
* `[Severity] Title`: `file#Lstart-Lend` - 1 sentence problem, 1 sentence concrete fix.

## Phase 4: Critical Synthesis & Falsification (Main Agent)

Merge the traditional synthesis and adversarial falsification into a single, high-efficiency pass by the Main Agent.

1. **Deduplicate & Cross-Examine (The Adversarial Gate):**
   - For every `Critical`, `Warning`, or `Removal Suggestion` flagged by the sub-agents, act as a defense attorney.
   - *Attempt to falsify it using the Context Packet.* Is the code actually unreachable? Does the caller already handle the error? 
   - Drop all refuted findings. Downgrade edge-cases.
2. **Compute Readiness Score (0-100):** Critical (-20), Warning (-8), Suggestion (-2), Nit (0).
3. **Format Verdict:**
   - Zero issues or Nits/Suggestions only → **Approved**.
   - Exactly 1 Warning → **Approved with comments**.
   - ≥1 Critical OR ≥2 Warnings → **Request Changes**.

## Phase 5: Deliver

1. **Save Report:** Write the synthesized output to `$WORKTREE/<friendly-title>-review-findings.md`. 
2. **Post/Present:**
   - **PR Mode:** `gh pr review <N> --approve/--request-changes --body-file <friendly-title>-review-findings.md`
   - **Local Mode:** Present in chat. Do NOT use `gh`.

*(If `FIX=true` and there are Confirmed Critical/Warning findings, proceed to Phase 6. Otherwise, STOP.)*

## Phase 6: Fix Findings (OPT-IN via dev-cycle)

**Trigger:** `FIX=true` AND ≥1 Confirmed `Critical` or `Warning`.

1. Compile a strict fix brief of verified `Critical/Warning` findings only. Unverified removals and subjective Nits are ignored.
2. Invoke `dev-cycle` to resolve the findings. 
3. **WIP Guard (Local Mode):** Instruct `dev-cycle` to modify the working tree without committing.
4. **Push Guard (PR Mode):** After `dev-cycle` commits locally (on detached HEAD), push to the PR's remote branch (`git push $REMOTE "HEAD:$HEAD_REF"`).

## Phase 7: Re-Review

Verify fixes without regressions. 
- **PR Mode:** Re-run Setup to refresh `$HEAD_REV` and detach to it. 
- **Local Mode:** Ask user for fix commit SHA/range.
- **Scope:** Mechanical fixes = 0 subagents (Main agent verifies). Complex fixes = Dispatch only the relevant sub-agents. 
- **Loop Guard:** Run at most ONE automatic fix iteration per invocation to prevent infinite loops. Stop and report if issues remain.