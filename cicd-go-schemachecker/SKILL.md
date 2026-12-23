---
name: cicd-go-schemachecker
description: Set up and verify schemachecker schema-drift detection for Go projects that use PostgreSQL with Atlas versioned migrations. Use when asked to (1) bootstrap a schema/ source-of-truth directory and migrations/ pair in a Go repo, (2) add Taskfile tasks (atlas:hash, atlas:validate, schemachecker:check) or GitHub Actions CI steps that run schemachecker, (3) install the schemachecker binary locally or in CI, (4) diagnose drift between schema/ and migrations/, duplicate migration versions, non-monotonic timestamps, orphaned schema files, or atlas.sum checksum failures, or (5) establish the schema-first change workflow (edit schema/, update index.txt, add migration, hash, validate, check).
---

# Go Schema Drift Checker (schemachecker)

## Overview

`schemachecker` is a CLI (`github.com/visdomtech/schemachecker-go`) that detects drift between two representations of a PostgreSQL schema:

- `schema/` — the **source of truth**: one `.sql` file per database object, organized by schema and object type, replayed in the order given by `schema/index.txt`.
- `migrations/` — the **history**: append-only Atlas versioned migration files (`YYYYMMDDHHMMSS_description.sql` + `atlas.sum`).

The `check` subcommand replays both sides into fresh PostgreSQL testcontainers, dumps each with `pg_dump`, splits the dumps into per-object files, and diffs the trees. Exit 0 = in sync; exit 1 = drift; exit 3 = infra failure; exit 99 = usage error.

This skill scaffolds the whole system into a Go project and keeps it healthy.

## Prerequisites

Verify before starting; install whatever is missing:

- Go 1.26+ (`go version`)
- Docker running locally and in CI (`docker info`)
- Atlas CLI (`atlas version`; install: `brew install ariga/tap/atlas` or `curl -sSf https://atlasgo.sh | sh`)
- Task / go-task (`task --version`; install: `brew install go-task`)
- `pg_dump` in PATH — locally a real Postgres client is fine; in CI install `postgresql-client-17` from the PGDG apt repo (see references/setup.md)

## Workflow Decision Tree

```
User intent
├── "Set up schemachecker in this Go project" (no schema/ yet)
│     → Full setup: read references/setup.md, then execute Steps 1–6 below
├── "Add schemachecker to CI" (local setup already works)
│     → Apply assets/github-actions-schema-check.yml snippet; verify the PostgreSQL 17 client install
├── "schema drift check is failing" / "schemachecker check exits 1"
│     → Run the check locally, read the diff, fix the side that is wrong
│     → See references/troubleshooting.md § Drift
├── "atlas.sum mismatch" / "checksum error"
│     → task atlas:hash  (NEVER hand-edit atlas.sum)
├── "duplicate version" / startup panic "index out of range [0]"
│     → references/troubleshooting.md § Duplicate versions
├── "out of order" / non-linear migration error
│     → references/troubleshooting.md § Non-monotonic timestamps
└── "files on disk not in index.txt" (or vice versa)
      → schemachecker orphaned schema/index.txt; fix index or delete files
```

## Setup Steps (new project)

Full details, copy-pasteable templates, and CI YAML live in the bundled files — read them as needed:

- **references/setup.md** — complete walkthrough: install binary, bootstrap `schema/` from an existing DB (`schemachecker split`) or from scratch, `atlas.hcl`, initial migration via `schemachecker merge`, `migrations.go` embed, Taskfile tasks, GitHub Actions steps.
- **assets/** — ready-to-copy templates: `atlas.hcl`, Taskfile task block, GitHub Actions workflow steps, `migrations.go` embed file.

Execute in this order:

1. **Install schemachecker** — download the pinned release binary into `$(go env GOPATH)/bin` (see references/setup.md § Install). Pin a version; do not float on `latest` in CI.
2. **Bootstrap `schema/`** — from an existing database: `pg_dump --schema-only --no-privileges --no-owner ... | schemachecker split - ./schema`. From scratch: create the directory layout by hand (layout in references/setup.md § Directory conventions).
3. **Create `atlas.hcl`** — copy `assets/atlas.hcl`; it defines the `local` env with `url = "file://migrations"` and a Docker dev-database.
4. **Create initial migration** — `schemachecker merge schema/index.txt migrations/$(date +%Y%m%d%H%M%S)_initial_schema.sql`, then `atlas migrate hash --env local`.
5. **Embed migrations in Go** — copy `assets/migrations.go` into `migrations/`; callers pass `migrations.FS` to the migration runner.
6. **Add Taskfile tasks + CI** — copy `assets/taskfile-tasks.yml` into `Taskfile.yml`; copy `assets/github-actions-schema-check.yml` steps into `.github/workflows/ci.yml` before the build step.

## Ongoing Schema-Change Workflow (schema-first rule)

For **every** schema change, in this exact order:

1. Edit the file in `schema/` (source of truth). One object per file; filename = object name.
2. Update `schema/index.txt` if files were added/removed (order = replay order: SETTINGS → SCHEMAS → EXTENSION → TYPE → FUNCTION → TABLE/SEQUENCE → DEFAULT → INDEX → TRIGGER → FK_CONSTRAINT).
3. Create `migrations/{YYYYMMDDHHMMSS}_{description}.sql` with the delta. Timestamp must be **unique** and **strictly greater** than every existing one — check with:
   ```bash
   ls migrations/*.sql | sed 's|.*/||;s/_.*//' | sort | uniq -d      # must be empty
   ls migrations/*.sql | sed 's|.*/||;s/_.*//' | sort -n | tail -1   # new ts must exceed this
   ```
4. `task atlas:hash` — regenerate `atlas.sum`. Never hand-edit it. `git add migrations/atlas.sum` in the same commit.
5. `task atlas:validate` — replays all migrations against real Postgres; catches SQL errors `hash` misses.
6. `task schemachecker:check` — verifies `schema/` and `migrations/` produce identical end-state schemas.

Seed data goes in separate `.seed.sql` files (`..._name.seed.sql`), idempotent (`ON CONFLICT DO NOTHING`), never mixed into DDL migrations.

## Verifying an Existing Setup

When dropped into a repo that already has schemachecker, audit in this order:

1. `schema/index.txt` exists and every path in it exists on disk (and no stray `.sql` files): `schemachecker orphaned schema/index.txt`
2. `migrations/atlas.sum` is current: `task atlas:hash` then `git diff --exit-code migrations/atlas.sum` (no diff = current)
3. Migration versions unique and sorted: the two `ls ... | sed ...` commands above
4. `task atlas:validate` passes
5. `task schemachecker:check` exits 0
6. CI runs the check on every PR, with the PostgreSQL 17 client installed first

## Troubleshooting

Read **references/troubleshooting.md** for the full failure catalog with fixes:

- Drift (exit 1) — which side to edit, how to read the added/removed/changed report
- Duplicate migration versions → runtime panic `index out of range [0] with length 0`
- Non-monotonic timestamps → Atlas "added out of order" error
- `atlas.sum` checksum mismatch
- Orphaned files (index.txt ↔ filesystem mismatch)
- Infra failures (exit 3): Docker not running, `pg_dump` missing, testcontainer pull failures

## Resources

### references/

- **setup.md** — Complete setup walkthrough: binary install (local + CI), bootstrapping `schema/` from an existing database or from scratch, `atlas.hcl`, initial migration, Go embed, Taskfile tasks, GitHub Actions steps, directory conventions, index.txt format. Read this when setting up a new project or auditing directory layout.
- **troubleshooting.md** — Failure catalog: drift, duplicate versions, non-monotonic timestamps, atlas.sum mismatch, orphaned files, infra errors. Read this when any check fails.

### assets/

- **atlas.hcl** — Atlas config template (`local` env, file:// migrations dir, Docker dev DB)
- **taskfile-tasks.yml** — Taskfile task block: `atlas:hash`, `atlas:validate`, `schemachecker:check`
- **github-actions-schema-check.yml** — CI steps: PostgreSQL 17 client install (PGDG apt), schemachecker install, drift check
- **migrations.go** — Go embed file for the migrations package

Copy assets verbatim into the target repo, adjusting only the Postgres version tag and the schemachecker release version pin.
