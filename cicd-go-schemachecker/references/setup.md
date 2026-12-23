# Schemachecker Setup Reference

Complete walkthrough for adding schemachecker drift detection to a Go + PostgreSQL + Atlas project.

## Contents

1. Install the schemachecker binary
2. Bootstrap the schema/ directory
3. Create atlas.hcl
4. Create the initial migration
5. Embed migrations in Go
6. Taskfile tasks
7. GitHub Actions CI
8. Directory conventions and index.txt format
9. Useful schemachecker subcommands

---

## 1. Install the schemachecker binary

Pin a release version (example below uses `v1.0.1` — check the repo's releases page for the current one and update both local and CI installs together).

**Local (macOS/Linux):**

```bash
mkdir -p "$(go env GOPATH)/bin"
curl -fL -o "$(go env GOPATH)/bin/schemachecker" \
  "https://github.com/visdomtech/schemachecker-go/releases/download/v1.0.1/schemachecker-$(go env GOOS)-$(go env GOARCH)"
chmod +x "$(go env GOPATH)/bin/schemachecker"
schemachecker --version
```

Or from source: `go install github.com/visdomtech/schemachecker-go@latest`

**External requirements at runtime:**

- Docker daemon running (schemachecker provisions throwaway PostgreSQL testcontainers)
- `pg_dump` in PATH. Locally, any Postgres 17 client install works. In CI, install `postgresql-client-17` from the PGDG apt repo (§7).

## 2. Bootstrap the schema/ directory

### Option A — from an existing database (recommended when a DB already exists)

```bash
pg_dump --schema-only --no-privileges --no-owner \
  --exclude-table=flyway_schema_history --exclude-table=atlas_schema_revisions \
  "$DATABASE_URL" > /tmp/dump.sql

schemachecker split /tmp/dump.sql ./schema
```

`split` parses the pg_dump output, writes one file per object under `schema/{schema}/{TYPE}/...`, and generates `schema/index.txt` in dependency order.

### Option B — from scratch

Create the layout manually (only the directories you need):

```bash
mkdir -p schema/SCHEMAS schema/EXTENSION
mkdir -p schema/public/{TYPE,FUNCTION,TABLE,SEQUENCE,DEFAULT,INDEX,TRIGGER,FK_CONSTRAINT}
# repeat per application schema, e.g.:
mkdir -p schema/myapp/{TYPE,FUNCTION,TABLE,SEQUENCE,DEFAULT,INDEX,TRIGGER,FK_CONSTRAINT}
```

Add `schema/SETTINGS.sql` (e.g. `SET check_function_bodies = false;`), `schema/SCHEMAS/myapp.sql` (`CREATE SCHEMA myapp;`), then object files. Maintain `schema/index.txt` as you add files.

## 3. Create atlas.hcl

Copy `assets/atlas.hcl` to the repo root:

```hcl
env "local" {
  url = "file://migrations"
  dev = "docker://postgres/17.5/dev"
  migration {
    dir = "file://migrations"
  }
}
```

The `dev` URL is a throwaway Docker Postgres Atlas uses for validation and diff computation. Match the major Postgres version to production.

## 4. Create the initial migration

```bash
mkdir -p migrations
schemachecker merge schema/index.txt "migrations/$(date +%Y%m%d%H%M%S)_initial_schema.sql"
atlas migrate hash --env local
```

`merge` concatenates all index-referenced files into one migration (FK constraints deferred to the end) and writes `atlas.sum`. Verify:

```bash
task atlas:validate        # or: atlas migrate validate --env local
task schemachecker:check   # or: schemachecker check ./schema/index.txt migrations
```

Both must pass before committing.

## 5. Embed migrations in Go

Copy `assets/migrations.go` into `migrations/`:

```go
package migrations

import "embed"

//go:embed *.sql atlas.sum
var FS embed.FS
```

Callers pass `migrations.FS` to the migration runner (e.g. `postgres.OpenPool(ctx, dbcfg, migrations.FS)` in orcacommon, or Atlas's `embedDir` loader directly). The embed pattern requires a **flat** directory — no subdirectories under `migrations/`; use the `.seed.sql` suffix convention instead of `migrations/seed/`.

## 6. Taskfile tasks

Copy the block from `assets/taskfile-tasks.yml` into `Taskfile.yml` under `tasks:`:

```yaml
  atlas:hash:
    desc: re-generate the hashsum for atlas migration files
    cmds:
      - atlas migrate hash --env local

  atlas:validate:
    desc: validate the atlas migration files
    cmds:
      - atlas migrate validate --env local

  schemachecker:check:
    desc: Check for drift between schema/ directory (source of truth) and migrations/
    cmds:
      - '"$(go env GOPATH)/bin/schemachecker" check ./schema/index.txt migrations'
```

The quoting on the schemachecker line matters — it keeps Task from word-splitting the GOPATH path.

## 7. GitHub Actions CI

Copy the steps from `assets/github-actions-schema-check.yml` into `.github/workflows/ci.yml`, placed **before** build/test steps so drift fails fast:

```yaml
    - name: Install PostgreSQL 17 Client
      run: |
        sudo apt-get update
        sudo apt-get install -y postgresql-common
        yes | sudo /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh
        sudo apt-get install -y postgresql-client-17
        pg_dump --version

    - name: Install schemachecker
      run: |
        mkdir -p "$(go env GOPATH)/bin"
        curl -fL -o "$(go env GOPATH)/bin/schemachecker" \
          https://github.com/visdomtech/schemachecker-go/releases/download/v1.0.1/schemachecker-linux-amd64
        chmod +x "$(go env GOPATH)/bin/schemachecker"

    - name: Schema drift check
      run: task schemachecker:check
```

Notes:

- The PGDG script (`apt.postgresql.org.sh`) adds the official PostgreSQL apt repository; `yes |` accepts its prompts non-interactively. The runner gets a native `pg_dump` from `postgresql-client-17`.
- Match the client major version to production Postgres.
- The runner must still have Docker available for schemachecker testcontainers (GitHub-hosted `ubuntu-latest` does).
- Keep the schemachecker version pin in sync with the local install instructions.

## 8. Directory conventions and index.txt format

### Layout

```
schema/
├── SETTINGS.sql              # Global pg settings
├── SCHEMAS/                  # CREATE SCHEMA statements
├── EXTENSION/                # CREATE EXTENSION statements
├── index.txt                 # Ordered manifest consumed by schemachecker
└── {schema}/
    ├── TYPE/                 # Custom enum/composite types
    ├── FUNCTION/             # PL/pgSQL and SQL functions
    ├── TABLE/                # CREATE TABLE + PRIMARY KEY
    ├── SEQUENCE/             # Sequence definitions
    ├── DEFAULT/              # ALTER TABLE ... ALTER COLUMN ... SET DEFAULT
    ├── INDEX/                # CREATE [UNIQUE] INDEX
    ├── TRIGGER/              # CREATE TRIGGER
    └── FK_CONSTRAINT/        # ALTER TABLE ... ADD CONSTRAINT ... FOREIGN KEY
```

### File rules

- Exactly one DDL statement per file; filename matches the object name (`{schema}/TABLE/objects.sql` holds `CREATE TABLE objects ...`).
- Standard PostgreSQL DDL as emitted by `pg_dump`.
- Tables: `CREATE TABLE` + `ALTER TABLE ONLY ... ADD CONSTRAINT ... PRIMARY KEY` in the same file.

### index.txt

- One relative path per line (e.g. `orca/TABLE/objects.sql`); lines starting with `--` are comments; blank lines allowed.
- Order defines replay order. Use: `SETTINGS.sql` → `SCHEMAS/` → `EXTENSION/` → `TYPE/` → `FUNCTION/` → `TABLE/` + `SEQUENCE/` → `DEFAULT/` → `INDEX/` → `TRIGGER/` → `FK_CONSTRAINT/`.
- Update it in the same commit as any file add/remove. Verify with `schemachecker orphaned schema/index.txt`.

## 9. Useful schemachecker subcommands

| Command | Purpose |
|---|---|
| `check <index.txt> <migrations-dir>` | The drift check used in CI. Exit 0 in sync, 1 drift, 3 infra, 99 usage. |
| `orphaned <index.txt>` | Report files on disk missing from the index and index entries missing on disk. |
| `split <dump.sql> <out-dir>` | Split a pg_dump file into the per-object schema/ layout + index.txt. |
| `merge <index.txt> <out.sql>` | Concatenate index-referenced files into one migration (FKs deferred). |
| `dump <migrations-dir> <out.sql>` | Provision a DB, apply migrations, pg_dump to a file. |
| `validate <dir-a> <dir-b>` | Compare two migration directories. |
| `dirdiff <dir-a> <dir-b>` | Diff two already-split directory trees. |
| `diff <migrations-dir> <baseline.sql> <out-dir>` | Compare migrations against a baseline SQL dump. |

Environment variables: `DUMP_DATA` (set to include data in dumps; default schema-only), `DB_URL_TEMPLATE` (override testcontainer provisioning with an external database URL template).
