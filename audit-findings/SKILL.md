---
name: audit-findings
description: Ingests raw cross-review feedback (either from a file or provided inline), ground-truths each claim against the actual codebase to filter out false positives and hallucinations, and synthesizes a final markdown report of verified, actionable findings. Acts as the final adjudication layer before presenting issues to the human developer.
---

# Audit Findings — Review Adjudication & Synthesis

## Purpose

Given raw review results from one or more cross-review agents, this skill systematically verifies each claim against the live codebase. It filters out hallucinations, context-compaction false positives, and illogical conclusions, producing a final `verified-findings.md` document that contains only rational, actionable items.

## Invocation

```
/audit-findings <raw-review-file | inline-review-content>

```

* **raw-review-file**: path to the document containing the unverified agent feedback (e.g., `agent-a-review.md`, `cross-review-results.txt`).

* **inline-review-content**: direct text pasted into the prompt containing the review feedback (useful for quick, single-claim checks or small reviews).

**Examples:** 
* `/audit-findings docs/raw-cross-review.md`
* `/audit-findings "Agent B claims that UserStore.Get() misses a nil check on the DB connection."`

## Workflow

### Phase 1: Ingest & Triage Claims

1. Ingest the input by either reading the `<raw-review-file>` or directly processing the provided inline content.

2. Extract every distinct claim, warning, or suggestion made by the reviewing agents.

3. For each claim, identify:

   * **The Assertion:** What exactly is the agent claiming is wrong? (e.g., "Missing mutex lock on user cache", "Nil pointer dereference possible on L42").

   * **The Citation:** Which file/function/line is being blamed?

   * **The Severity:** How critical is the alleged issue?

### Phase 2: Ground-Truth Verification (The Codebase Audit)

For **each** extracted claim, perform a targeted codebase audit using your full filesystem access. Do not blindly trust the reviewing agent.

1. **Verify Existence:** Does the cited file, function, and variable actually exist in the current repository? (If no $\rightarrow$ **Hallucination**).

2. **Verify Premise:** Check the specific logic the agent cited.

   * *Example:* If the agent claims a channel is never closed, grep the codebase to ensure it isn't closed in a background worker or defer statement that was omitted from the compacted context.

   * *Example:* If the agent claims an error is swallowed, verify the call chain to see if a middleware or wrapper package handles it.

3. **Verify Language/Framework Semantics:** Is the agent's claim fundamentally true for this tech stack? (e.g., If the agent claims a Go `map` needs a mutex for concurrent reads, flag as **False Positive**—maps only need locks for concurrent *writes*).

### Phase 3: Adjudication

Categorize each claim into one of three buckets:

1. **✅ Verified (Rational):** The claim is factually correct, the code behaves as described, and it represents a legitimate risk or improvement.

2. **❌ False Positive (Context Gap):** The claim makes sense based on the compacted context, but is resolved by code elsewhere in the repository (e.g., global middleware, base classes).

3. **⚠️ Hallucination / Illogical:** The cited code does not exist, or the agent misunderstood the language semantics.

### Phase 4: Synthesis & Output Generation

Compile the results into a final markdown document.

1. **Drop** all Hallucinations entirely from the detailed findings.

2. **Summarize** the Adjudication stats at the top (e.g., "Evaluated 12 claims: 4 Verified, 6 False Positives, 2 Hallucinations").

3. **Detail** the Verified findings, maintaining the original severity but enhancing the description with your confirmed codebase evidence.

### Phase 5: Produce Verified Findings Context

Write `verified-findings.md` in the workspace root using this exact structure:

```
# Verified Review Findings

- **Source Audit:** `<raw-review-file or "Inline Feedback">`
- **Adjudication Summary:** `<X> Total Claims -> <Y> Verified, <Z> Rejected (False Positives/Hallucinations)`

---

## 🛑 Critical Findings (Verified)

### C1. <Title of Verified Claim>
- **Location:** `<file:line>`
- **The Issue:** <Clear, objective description of the confirmed issue>
- **Audit Confirmation:** <Brief note on how you confirmed this in the repo (e.g., "Confirmed: `worker.go` accesses `cfg.Timeout` across 3 goroutines without a read lock.")>
- **Recommendation:** <Actionable fix>

*(Repeat for Warnings [W1, W2], Suggestions [S1, S2], etc.)*

---

## 🗑️ Rejected Claims Summary (For Transparency)
*(Keep this section brief. Only list the claim titles and a 1-sentence reason for rejection so the user knows what was audited out.)*

- **[False Positive] Missing Auth Check:** Rejected. The reviewer missed that `AuthMiddleware` is applied globally at the router level in `routes.go:L15`.
- **[Hallucination] Undefined property `RetryCount`:** Rejected. The reviewer hallucinated a property that doesn't exist on the `Client` struct.

```

### Phase 6: Merge into Current Review Findings

If the current review already has findings, merge every **Verified (Rational)** finding into those findings.

1. Use the current review's format, severity groups, and ID scheme.

2. Match duplicates by the underlying issue and code location. Update the current entry with the confirmed evidence and recommendation.

3. Add each verified finding that is absent. Do not create duplicate entries.

4. Exclude false positives and hallucinations from the current findings.

5. If no current review findings exist, use `verified-findings.md` as the findings report.

### Phase 7: Deliver

1. Write `verified-findings.md` to the workspace root.

2. Print the output path and the adjudication summary to the user. Include the path of any updated review report.

3. Do **not** commit the generated file.

## Invariants

* **Skepticism First:** Treat every claim from the cross-review file as a hypothesis, not a fact. Your job is to prove it true or false using the real codebase.

* **Never Pass Through Hallucinations:** If a finding references code that isn't there, kill the finding. Never include it in the `Verified` section.

* **Value Developer Time:** The final report must be strictly actionable. Better to drop a borderline, pedantic finding than to waste the developer's time with a false positive.
