# Multi-Agent Legal Research System

This guide outlines the system-wide architecture, global operations, and development guidelines for the Google ADK (Agent Development Kit) multi-agent legal research platform.

---

## Global System Architecture

This system uses a tiered, sequential multi-agent hierarchy to diagnose legal exposure, map regional jurisdictions, retrieve grounding documents, perform supplementary web searches, and compose final structured responses.

```
Mediator (Coordinator)
  ├── Dispatcher (Intent & Routing Decision)
  ├── JurisdictionResolver (Standardized Location Mapping)
  └── Router (Context Transfer)
       ├── LegalCoordinator (exposure analysis & clarification translation)
       ├── RagCoordinator (document retrieval, web search, and synthesis)
       └── OrcaHelper (graceful out-of-scope redirection)
```

For a comprehensive explanation of how agents are constructed, the Cached Instruction Provider pattern, model selection, or the atomic hot-reloading registry, see the [Agents Architecture Guide](service/agents/AGENTS.md).

---

## Sub-Module Architecture & Directory Guides

To keep development clean and modular, responsibilities are strictly separated across specific packages. Refer to each package's individual `AGENTS.md` guide for precise specifications:

### 1. [Agents Module Guide](service/agents/AGENTS.md)
* **Responsibility**: Houses LLM agent builders, tools, sequential workflows, prompt caching providers, and the thread-safe dynamic registry.
* **Path**: `service/agents/`

### 2. [Session & State Guide](service/session/AGENTS.md)
* **Responsibility**: Manages conversational persistence, splits state variables by prefix scopes (`user:`, `app:`, `temp:`), and computes state delta merges to bypass ADK limitations.
* **Path**: `service/session/`

### 3. [Rules Interpreter Guide](service/rules/AGENTS.md)
* **Responsibility**: Compiles and evaluates dynamic Go routing and query complexity rules at runtime via the Yaegi interpreter.
* **Path**: `service/rules/`

### 4. [Database & Policy Guide](service/db/AGENTS.md)
* **Responsibility**: Enforces tenant/workspace boundary checks, structures scoped Firestore references, and centralizes role-based access authorization (RBAC). Also wraps the Firestore client initialization.
* **Path**: `service/db/`

### 5. [Migrations Guide](migrations/AGENTS.md)
* **Responsibility**: `migrations/` is a thin data-only package that embeds versioned Atlas SQL migration files via `//go:embed` and exports `FS embed.FS`. The migration runner logic (`runMigrations`, `pgRevisions`, advisory lock) lives in the shared `github.com/visdomtech/orcacommon/postgres` package. Callers pass `migrations.FS` to `postgres.OpenPool()` via dependency injection.
* **Paths**: `migrations/` (embed data), `github.com/visdomtech/orcacommon/postgres` (runner logic)

### 6. MCP Server (`service/mcp/`)
* **Responsibility**: Hosts the Orca MCP (Model Context Protocol) server, exposing 25+ tools for Claude over HTTP. Backed by PostgreSQL (Cloud SQL), GCS, Vertex AI RAG, Mailgun, and Firestore.
* **Path**: `service/mcp/`
* **Activation**: Add `mcp` to the launcher args or pass `--mcp` at runtime. The MCP handler mounts at `/orcaagents/mcp`.
* **Sub-packages**:
  * `service/mcp/email/` — Mailgun client and `send_email` MCP tool
  * `service/mcp/gcp/` — Vertex AI RAG tools, GCS tools, and RAG metadata CRUD tools
  * `service/mcp/metadata/` — GCP metadata server helpers (project ID, region, ID token)
  * `service/mcp/orca/` — Core Orca tools (jurisdictions, documents, repositories, workspace, regulations, law changes, agent configs)

#### MCP Runtime Environment Variables

| Variable | Required | Description |
|---|---|---|
| `X_API_KEY` | Yes | API key validated by `x-api-key` request header |
| `CLOUD_SQL_INSTANCE` | Yes* | Cloud SQL instance connection name (`project:region:instance`) |
| `DATABASE_URL` | Yes* | Direct PostgreSQL connection URL (alternative to Cloud SQL connector) |
| `DB_USER` | Yes | PostgreSQL username |
| `DB_PASSWORD` | Yes | PostgreSQL password |
| `DB_NAME` | Yes | PostgreSQL database name |
| `MAILGUN_ENDPOINT` | No | Mailgun API endpoint (default: `https://api.mailgun.net/v3/m.doublefin.com`) |
| `MAILGUN_USER` | No | Mailgun SMTP username |
| `MAILGUN_PASSWORD` | No | Mailgun API key |
| `MAILGUN_FROM` | No | Default sender address |
| `GCP_PROJECT_ID` | Yes | GCP project ID (shared with main app config) |
| `VERTEX_LOCATION` | Yes | Vertex AI region for RAG corpus (e.g., `us-east4`) |

*Either `CLOUD_SQL_INSTANCE` (IAM auth via Cloud SQL connector) or `DATABASE_URL` (direct connection) must be set.

### 7. [Web Handler Guide](handler/web/AGENTS.md)
* **Responsibility**: Houses all HTTP sublaunchers (`adkweb.Sublauncher`) served by the ADK web launcher — auth, app, db, admin, approval, appregistry, workflow, MCP, and frontend. Documents the canonical handler template, route conventions, shared middleware, and the mandatory two-step process for registering a new handler in `cmd/legal-rag-launcher/main.go`.
* **Path**: `handler/web/`

### 8. Frontend Module (moved to `orcacommon/litespaserver`)
* **Responsibility**: Serves a CDN-hosted single-page app — resolves the live frontend version (locked via env or read from the `litespa_settings` table), proxies `index.html` + an allow-list of static files from the CDN, and injects a per-request CSP nonce.
* **Module**: `github.com/visdomtech/orcacommon/litespaserver` (HTTP handler at `handler/web/frontend_handler.go`).
* **Mount**: Served at the **`/ng`** root prefix (NOT under `/orcaagents`), unauthenticated. Auto-activated by the launcher.
* **Storage**: `litespa_settings` table (key `frontend.version`), created by `migrations/20260625141900_frontend_settings.sql` and renamed by `migrations/20260626190000_litespa_settings.sql`.
* **Env vars**: `FRONTEND_CDN_PREFIX` (default `https://hc-cdn.doublefin.com`), `FRONTEND_VERSION` (locks version when set), `FRONTEND_STATIC_FILE_PATHS` (extra allow-list).

### 9. [Approval Engine Guide](service/approval/AGENTS.md)
* **Responsibility**: Multi-phase approval workflows for any object type, backed by PostgreSQL. Supports dynamic approvers, threshold changes on in-flight processes, and the "approve anything" pattern.
* **Path**: `service/approval/`

### 10. [Domain Models Guide](service/models/AGENTS.md)
* **Responsibility**: Shared domain models — agent name constants, output key constants, `AgentConfig` types (three-tier Default/Base/Customized), default system instruction prompts, structured output types, and RAG metadata filter helpers.
* **Path**: `service/models/`

### 11. [LLM Model Factory Guide](service/model/AGENTS.md)
* **Responsibility**: Gemini model factory with Ristretto cache, Vertex AI vs Gemini API backend selection, and LLM response helper functions used by agent callbacks.
* **Path**: `service/model/`

### 12. [Agent Construction Wrapper Guide](service/orcaagent/AGENTS.md)
* **Responsibility**: Central `llmagent.New` wrapper that auto-injects model timing callbacks, error logging, and builds `GenerateContentConfig` from `AgentConfig` fields.
* **Path**: `service/orcaagent/`

### 13. [App Configuration Guide](service/config/AGENTS.md)
* **Responsibility**: Application configuration singleton with env-var parsing, environment detection (prod/dev/local), and structured sub-configs (Gemini, Mailgun, Frontend, DB).
* **Path**: `service/config/`

### 14. [Auth & JWT Guide](service/auth/AGENTS.md)
* **Responsibility**: JWT HS256 parsing and verification, `Claims` struct, context helpers, and test token generation.
* **Path**: `service/auth/`

### 15. [App Registry Guide](service/appregistry/AGENTS.md)
* **Responsibility**: PostgreSQL-backed CRUD for the Orca app registry — workspace-level enable/disable, admin-only visibility filtering, and display ordering.
* **Path**: `service/appregistry/`

### 16. [Job Queue Guide](service/jobqueue/AGENTS.md)
* **Responsibility**: River-backed background job infrastructure — lifecycle management of the River client, `orca.app_job` domain tracking table (insert, get, list, update, finalize), job state/kind constants, and the `dbQuerier` interface for pool/transaction-agnostic DAO calls.
* **Path**: `service/jobqueue/`

---

## Core Development & Operation Rules

Developers and automated agents working in this repository must strictly adhere to the following rules:

### 1. Build and Test Guidelines
* **Type-Safe Compilation**: Ensure the entire codebase compiles cleanly before committing.
* **Data-Race Safety**: Because Yaegi dynamic compilation runs concurrently, all unit and integration tests must be executed with the `-race` flag to verify race safety.
* **Integration Sandbox**: Local integration tests require running the Firestore Emulator and a matching local test project context.

### 2. Hot-Reloading Configuration
* System configurations and system prompt overrides are stored in Firestore.
* Config changes do not require redeploying. They can be applied on-the-fly by executing a registry hot-reload, which rebuilds all active agents atomically in an all-or-nothing fashion.

### 3. Documentation Synchronization Rule
* When adding, removing, or modifying web HTTP handlers, both the OpenAPI specification and the frontend integration guide must be updated in the same pull request to prevent contract drift.

### 4. Session State Scopes
* Key prefixes strictly determine variable lifetimes and persistence locations.
* Transient variables (prefixed with `temp:`) are memory-only scratchpads used for intermediate steps. They must never be written to Firestore and are automatically stripped out during state updates.
