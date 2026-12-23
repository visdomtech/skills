# Agents Module

This module defines the multi-agent orchestration architecture built on the Google Agent Development Kit (ADK) to diagnose user compliance queries, coordinate retrieval workflows, and synthesize structured responses.

## Multi-Agent Hierarchy & Routing

Queries enter through `POST /api/query` and are routed through a sequential orchestration pipeline.

```
POST /api/query
    │
    └── Mediator (sequentialagent.New)
         ├── Dispatcher (llmagent.New)
         │    └── [LLM evaluates request context and selects routing_agent]
         ├── JurisdictionResolver (llmagent.New)
         │    └── [LLM maps state/city names to standardized codes]
         ├── ConversationParser (llmagent.New)
         │    └── [LLM parses conversation context and extracts metadata]
         ├── JurisdictionExtractor (llmagent.New)
         │    └── [LLM extracts jurisdiction from conversation]
         ├── RoutingDecider (llmagent.New)
         │    └── [LLM decides which coordinator to route to]
         └── Router (llmagent.New)
              └── [LLM reads routing_agent and transfers control]
                   │
                   ├── LegalCoordinator (sequentialagent.New)
                   │    ├── LegalExpert (llmagent.New)
                   │    │    └── [LLM computes EVPI and outputs structured NBQ]
                   │    └── Clarilex (llmagent.New)
                   │         └── [LLM refines legal jargon into conversational plain text]
                   │
                   ├── RagCoordinator (sequentialagent.New)
                   │    ├── RagLite (llmagent.New)
                   │    │    └── [LLM runs RAG and returns markdown answer + citations]
                   │    ├── Research (llmagent.New)
                   │    │    └── [LLM performs Google Search on .gov domains only]
                   │    ├── RagOrchestrator (llmagent.New)
                   │    │    └── [orchestrates multi-jurisdiction RAG retrieval]
                   │    ├── AIRag (llmagent.New)
                   │    │    └── [RAG filtered to AI documents]
                   │    ├── Recitation (llmagent.New)
                   │    │    └── [citation audit and correction]
                   │    └── Synthesis (llmagent.New)
                   │         └── [LLM composes and formats the final markdown response]
                   │
                   ├── LeaveCoordinator (sequentialagent.New)
                   │    ├── LeaveCompliance (llmagent.New)
                   │    │    └── [leave compliance analysis]
                   │    ├── LeavePolicy (llmagent.New)
                   │    │    └── [leave policy evaluation]
                   │    └── LeaveComposite (llmagent.New)
                   │         └── [composite leave result]
                   │
                   ├── PolicyGapReview (llmagent.New)
                   │    └── [policy gap analysis]
                   │
                   └── OrcaHelper (llmagent.New)
                        └── [LLM handles out-of-scope / non-legal questions gracefully]
```

---

## Agent Construction & Design Patterns

### 1. Sequential Agents
Sequential coordinators (such as `Mediator`, `LegalCoordinator`, and `RagCoordinator`) are implemented using ADK's `sequentialagent.New`. They run a slice of sub-agents in a predefined sequence, transferring conversational state seamlessly between steps.

### 2. Immutability
ADK agents are **immutable** after creation. Any updates to agent configurations, prompt templates, or models stored in Firestore cannot be applied dynamically to existing instances. Instead, configuration updates trigger a full rebuild and atomic swap of the agent registry.

### 3. Cached Instruction Providers
Prompt templates are managed using `NewCachedInstructionProvider`:
- Takes a code-defined fallback default system prompt.
- Optional support for `injectSessionState` where `{key}` placeholders in the prompt are dynamically replaced with corresponding values fetched from the session state.

### 4. Model Factory Integration
Agents retrieve their configured model names from Firestore (via the `ConfigCache`) and construct instances using `model.NewGemini(ctx, modelName)`.
- If a non-nil `ThinkingBudget` is set in the agent configuration, the `generateCfg` is populated with a `ThinkingConfig` using that budget to utilize Google's Gemini reasoning capabilities. A nil `ThinkingBudget` disables thinking.

---

## Agent Registry & Config Cache Reloading

Registry modifications are managed atomically to prevent runtime errors:

1. **Config Caching**: Configs read from Firestore are cached in `ConfigCache` to avoid repeated database reads during sequential steps of a single invocation.
2. **Reload Sequence**:
   - When a reload is triggered (via admin API `/orcaagents/admin/config/reload`), `Registry.buildAll` constructs all agents into a fresh temporary map.
   - If any agent fails to construct, the reload is aborted and the active agent map remains unchanged.
   - If all agents construct successfully, the map is swapped atomically under a write-lock, and the `ConfigCache` is invalidated.
