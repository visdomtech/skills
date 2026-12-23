# Schemachecker Troubleshooting

Failure catalog for the schema/ + migrations/ + Atlas + schemachecker system. Match the symptom, apply the fix, then re-run the full verification pipeline (`task atlas:hash` → `task atlas:validate` → `task schemachecker:check`).

## Contents

1. Drift — `schemachecker check` exits 1
2. Duplicate migration versions — startup panic `index out of range [0] with length 0`
3. Non-monotonic timestamps — Atlas "added out of order" error
4. atlas.sum checksum mismatch
5. Orphaned files — index.txt ↔ filesystem mismatch
6. Infra failures — exit 3 (Docker, pg_dump, testcontainers)
7. `atlas migrate validate` failures

---

## 1. Drift — `schemachecker check` exits 1

**Symptom:** `task schemachecker:check` prints a report with `Added`, `Removed`, or `Changed` sections and exits 1.

**Meaning:** Replaying `schema/` (via index.txt merge) and replaying `migrations/` produce different end-state databases.

- **Added** = object produced by migrations but missing from schema/ → the schema/ file was never created.
- **Removed** = object in schema/ but not produced by migrations → the migration was never written (or drops it).
- **Changed** = both sides have the object but definitions differ (unified diff shown).

**Fix — decide which side is correct, then bring the other in line:**

- schema/ is the source of truth. If the schema/ file is right, write/adjust the migration that produces it.
- If the migration is right (schema/ file is stale), update the schema/ file to match what the migration produces.
- Never "fix" drift by editing only one side's history without checking intent — drift means a previous change updated one side without the other.

**After fixing:** `task schemachecker:check` must exit 0. No `atlas:hash` needed unless migration files changed.

**Diff-reading tip:** the report paths are `{schema}/{TYPE}/{name}.sql` in the normalized split layout, which maps 1:1 onto the `schema/` directory layout.

## 2. Duplicate migration versions — startup panic

**Symptom:** Server crashes at startup with `panic: index out of range [0] with length 0` inside `atlas/sql/migrate`. `atlas migrate hash` passed fine.

**Cause:** Two files in `migrations/` share the same 14-digit version prefix (e.g. `20260712100000_a.sql` and `20260712100000_b.sql`). Atlas applies the first, clears `PartialHashes`, then the second reads the revision and panics on the empty slice. This is an upstream Atlas invariant violation — preventing duplicates is the only fix.

**Detect:**

```bash
ls migrations/*.sql | sed 's|.*/||;s/_.*//' | sort | uniq -d
```

Output must be empty. Run this after adding or renaming any migration.

**Fix:** Rename one colliding file to the next free timestamp (must also be strictly greater than the current maximum — see §3), then `task atlas:hash` and `task atlas:validate`.

## 3. Non-monotonic timestamps — "added out of order"

**Symptom:** Startup fails with:

```
migrate: list pending: migration file 20260715190000_xxx.sql was added out of order.
```

**Cause:** A new migration's timestamp is lower than one already applied to the target database. Typical trigger: branch A adds `...16_foo.sql` and deploys; branch B (forked earlier) adds `...15_bar.sql` and merges after.

**Prevent:** before choosing a timestamp, check the current maximum and exceed it:

```bash
ls migrations/*.sql | sed 's|.*/||;s/_.*//' | sort -n | tail -1
```

Never backdate, even if the branch was forked earlier.

**Fix after the fact:**

```bash
git mv migrations/20260715190000_bar.sql migrations/<newer-ts>_bar.sql
task atlas:hash
ls migrations/*.sql | sed 's|.*/||;s/_.*//' | sort -c   # must print nothing
task atlas:validate
```

## 4. atlas.sum checksum mismatch

**Symptom:** Atlas refuses to run: `checksum mismatch` / `atlas.sum file does not match the migration directory`.

**Cause:** A `.sql` file under `migrations/` was added, modified, renamed, or deleted without regenerating `atlas.sum` — or `atlas.sum` was hand-edited.

**Fix:**

```bash
task atlas:hash        # atlas migrate hash --env local
git diff migrations/atlas.sum   # confirm the expected line changed and h1: hash updated
task atlas:validate
```

Rules:

- **Never** hand-edit `atlas.sum` — hashes are computed from exact file contents.
- Always `git add migrations/atlas.sum` in the same commit as the migration change.
- `atlas:hash` only checksums — it does NOT execute SQL. A file can pass `hash` and still fail `validate`.

## 5. Orphaned files — index.txt ↔ filesystem mismatch

**Symptom:** `schemachecker check` behaves oddly, or a schema file seems ignored. Root cause: `schema/index.txt` and the files on disk disagree.

**Detect:**

```bash
schemachecker orphaned schema/index.txt
```

Reports both directions: files on disk not listed in the index (silently skipped during merge → drift), and index entries pointing at missing files (merge fails).

**Fix:** Add missing paths to `index.txt` in the correct dependency position (SETTINGS → SCHEMAS → EXTENSION → TYPE → FUNCTION → TABLE/SEQUENCE → DEFAULT → INDEX → TRIGGER → FK_CONSTRAINT), or delete stray files / remove stale entries. Commit index and file changes together.

## 6. Infra failures — exit 3

Exit 3 means the comparison never happened; the environment is broken.

| Symptom | Cause | Fix |
|---|---|---|
| `Cannot connect to the Docker daemon` | Docker not running | Start Docker Desktop / the daemon; re-run |
| `executable file not found in $PATH` (pg_dump) | No Postgres client | Install `postgresql` client locally (`brew install libpq && brew link --force libpq`); in CI run the `Install PostgreSQL 17 Client` step from assets/github-actions-schema-check.yml |
| Testcontainer pull timeout | Image missing / network | `docker pull postgres:17.5-alpine` (or the configured image) ahead of time |
| `pg_dump: error: ... server version` | pg_dump older than server | Match pg_dump major version to the Postgres version in atlas.hcl / testcontainers |
| Port/connect errors in CI | Stale `pg_dump` (Ubuntu default apt ships an older client) | Install `postgresql-client-17` from the PGDG repo; verify with `pg_dump --version` |

## 7. `atlas migrate validate` failures

`validate` replays every migration against a real (Docker) PostgreSQL. Failures are SQL-level and the error message names the file and statement:

- **Duplicate index/constraint name** — two migrations create the same named object; rename one.
- **PL/pgSQL syntax error** — the function body is only parsed at apply time; test functions via validate, not just hash.
- **Invalid `ON CONFLICT` clause** — conflict target must match a unique constraint/existing columns.
- **Type mismatch / missing dependency** — statement order inside the migration is wrong, or a prior migration is missing.

Fix the SQL in the migration (safe if undeployed — amend in place; if deployed, write a new corrective migration), then `task atlas:hash` and re-validate.

**Amend-vs-new rule:** amend an existing migration only if it has not been deployed anywhere. Deployed migrations are append-only history — express fixes as new migrations, and update `schema/` to the desired end state either way.
