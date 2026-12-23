---
name: multi-agent-planning
description: "Fast, read-only multi-agent design planning for non-trivial changes. Runs a single shared context recon pass, launches bounded parallel perspective agents (Simplicity, Performance, Minimal-Change), and synthesizes a compact, self-contained plan with rejected alternatives. Use for architectural decisions, multi-file refactors, feature design, or durable decision records. Read-only: never mutates the working tree."
---

# Multi-Agent Planning

## Overview

Produce a single synthesized, execution-ready plan for a non-trivial change by gathering codebase context **once**, fanning out to bounded parallel design agents, and merging their trade-offs into a compact decision record. Operates in **strict read-only mode**—it never mutates the working tree.

` ` `text
0. SHARED RECON        (main agent: 1 search/read pass -> Context Packet)
1. PARALLEL DESIGN     (2-3 agents concurrently: lean Design Briefs only)
2. CRITICAL SYNTHESIS  (main agent: read-only check + unified plan + rejected alternatives)
` ` `

## When to Use

- Non-trivial multi-file changes (>3 files) before implementation
- Architectural, concurrency, or data-model decisions
- Choosing between competing implementation approaches
- Producing a durable decision record for a refactor or feature

## When NOT to Use

- Trivial or unambiguous changes (<=3 files) - plan directly without sub-agents.
- Implementation itself - this skill outputs a plan only; hand off execution to an implementation workflow.

## Inputs

- **Change description:** What needs to change and why.
- **Repository root:** Defaults to current working directory.
- **Optional:** Hard constraints, target output path for persistence, or an existing draft plan (triggers **Re-Synthesis Mode**).

---

## Phase 0: Shared Context Recon (Main Agent)

Eliminate redundant sub-agent exploration by building a single **Context Packet** before spawning any sub-agents:

1. **Snapshot git baseline:** Run `git status --porcelain` and record any pre-existing dirty files so you never confuse them with agent mutations.
2. **Locate target surface (1 pass):** Find the 3–8 core files, entry points, types/interfaces, call sites, and test files relevant to the change.
3. **Assemble the Context Packet:** Summarize the current architecture, exact file paths with relevant line ranges, key signatures/constraints, and any pre-existing dirty files.

*Skip step 2 in **Re-Synthesis Mode**—instead, read only the specific files cited in the supplied draft plan.*

---

## Phase 1: Parallel Design (Bounded Sub-Agents)

Launch the perspective agents **concurrently** in a single batch, passing the identical **Context Packet** to each:

- **Agent A — Simplicity & Maintainability:** Optimizes for clear abstractions, readability, and low long-term maintenance cost.
- **Agent B — Performance & Scalability:** Optimizes for latency, throughput, memory/I/O efficiency, and scale limits. *(Omit this agent and run a 2-agent pass if the change has no runtime performance, query, or concurrency impact.)*
- **Agent C — Minimal Change & Risk:** Optimizes for smallest diff footprint, backwards compatibility, and lowest regression risk.

### Sub-Agent Guardrails (Mandatory in Prompt)

1. **Read-only:** Do not edit, create, or delete any files, and do not run mutating shell commands.
2. **No broad repo searches:** Rely on the Context Packet. You may perform **at most 2 targeted file reads** (specific line ranges) only if an interface contract is missing from the packet.
3. **Strict output budget (<=300 words):** Do NOT write full acceptance criteria, test plans, or line-by-line exploration logs. Return only a **Design Brief**:
   - **Thesis (2–3 sentences):** Core architectural approach and why it wins on your axis.
   - **File-Level Deltas:** Bullet list of `path/to/file.ext:L10-L45` -> concrete change.
   - **Key Trade-off (1–2 bullets):** What this approach sacrifices.
   - **Top 2 Risks & Mitigations:** Concrete failure modes paired with mitigations.

**Re-Synthesis Mode Override:** When refining an existing draft plan, each agent inspects the draft against the Context Packet and outputs <=200 words covering only: `Keep`, `Cut / Simplify`, and `Missing Risks / Edge Cases`.

---

## Phase 2: Read-Only Verification & Critical Synthesis

1. **Read-Only Audit:** Run `git status --porcelain` and compare against the Phase 0 baseline. If any sub-agent created or modified files, revert **only** those newly dirtied paths (never touch pre-existing dirty files).
2. **Trade-Off Matrix (Compact):** Compare the returned Design Briefs across *Feasibility*, *Diff Footprint*, *Regression Risk*, and *Primary Trade-Off*.
3. **Synthesize Unified Plan:**
   - Select the strongest base approach and fold in high-value safeguards or simplifications from the other briefs without inflating scope.
   - **Tiebreaker:** Prefer the smallest diff. If two synthesized architectures remain fundamentally incompatible, present both options clearly to the caller rather than silently picking one.
4. **Document Rejected Alternatives (Required):** List at least **2 rejected alternatives** (from competing agent briefs or discarded designs), each with a sharp one-line rationale explaining why it was rejected.

---

## Output Contract (Compact & Self-Contained)

Format the final response so a downstream executor can implement it **in a fresh context window without re-exploring the repository**:

1. **Critical Files (3–5 files):** Listed once at the top with exact paths and line ranges.
2. **Trade-Off Summary & Rejected Alternatives:** Compact comparison plus >=2 rejected alternatives with one-line rationales.
3. **Ordered Implementation Tasks:** Sequential tasks, each touching **<=5 files**, each containing:
   - Concrete file/symbol changes
   - Acceptance criteria
   - Verification command or test step
4. **Risks & Mitigations:** Merged inline list paired with concrete mitigations.

### Optional Persistence

If a target path was provided (or requested), write the synthesized plan to that path as a durable decision record; otherwise return it inline.

## Exit Gate

- Working tree matches Phase 0 `git status --porcelain` baseline (zero new mutations).
- Single synthesized plan with ordered, <=5-file tasks, each with acceptance criteria and verification.
- At least 2 alternatives explicitly rejected with one-line rationales.
- Self-contained per the Output Contract without redundant exploration prose.