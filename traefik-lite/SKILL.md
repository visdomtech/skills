---
name: traefik-lite
description: Re-derive and verify the "lite" Traefik tree — an upstream Traefik checkout trimmed to the core reverse proxy, keeping every middleware that is not a telemetry emitter, the ACME provider, the file/REST providers and the tests/e2e suite, and dropping the whole observability capability plus the API, dashboard, plugin runtimes and all upstream tooling (no Makefile, no CI, no docs, no release machinery). Use when asked to make, refresh, re-derive or audit the lite version of Traefik, to re-apply the simplification after a new upstream release (v3.7.x tags), or to check whether a Traefik tree still conforms to the lite rules. Triggers include "generate the lite codebase", "re-derive lite from the new upstream tag", "is this still the lite Traefik", "traefik-lite".
argument-hint: [upstream-tag]
---

# Traefik Lite

## Overview

The lite tree is upstream Traefik minus everything that is not a reverse proxy:
non-core providers, the API/dashboard, plugin runtimes, the integration suite,
**all unit tests**, the whole observability capability (tracing, the metric
backends, the access log, OTLP log export — ruling D7, not just the packages
that implemented them), and every piece of upstream tooling and prose: `Makefile`,
`script/`, `.github/`, `docs/`, `webui/`, `internal/release/`, the release
machinery, `flake.*` and the root `*.md` files. What must survive is the full
request path (entrypoint → router → middleware chain → service → backend), every
middleware implementation *that is not a telemetry emitter*, ACME certificate
issuance and renewal, and the `file` + `rest` config providers.

The tree is **re-derived from an upstream tag, never merged into it**. This
skill is the procedure plus the probes that make re-derivation deterministic.

## When to use

- In a clean upstream `traefik` checkout → produce the lite tree.
- In the lite fork after `git fetch --tags` → re-derive onto the new tag.
- Anywhere → verify an existing tree still conforms (`scripts/verify-lite.sh`).

Re-derivation is the default for a tag refresh. Repairing the fork in place is an
exception the owner grants **per cycle** (ruling D4 in `references/decisions.md`):
it has been granted twice — once for the R1–R10 pass, once for the R11–R14 pass —
and the result both times is a commit series labelled `(lite R1)` `(lite R2)`
`(lite R4)` `(lite R5)` `(lite R6)` `(lite R8)` `(lite R9)` `(lite R11)` `(lite
R12)` that a later re-derivation must **not** replay, because the rules
re-implement it. The label names the rule a commit serves, not a sequence: R3 rode
the bulk removal commit, and R7, R10, R13, R14 are probe-only. Two quoting traps
live here: `grep 'lite R1'` also matches R11 and R12 (prefix), and R1's own commit
subject is missing its closing paren, so `grep '(lite R1)'` matches nothing.

## Ground rules (non-negotiable, inherited from the goal file)

- Remove only. **Do not refactor the core runtime, do not add features, do not
  add build tags** — a `//go:build lite` guard is not a removal. Ruling D7 is the
  primary exception the owner has granted: dissolving observability *does* edit the
  chain builder, the server wiring and the request logger, because there is no
  hook to leave in place once the capability is gone. A narrow second exception
  is R5's `Plugin` arm: because this build ships no plugin runtime, the builder is
  nil *by construction*, and the guard that consumed it was edited to reject the
  middleware with a message naming it rather than call `reflect.IsNil` on the zero
  Value and panic — completing the removal, not refactoring it (`5775af6ae`,
  `4db3d816c`). Nothing else in the runtime is open for that kind of edit.
- Keep every middleware implementation **that is not a telemetry emitter** —
  `pkg/middlewares/{accesslog,metrics,observability}` and `capture` (the wrapper
  that fed the access log a status and a duration) are deleted by ruling E5, and
  they are the only ones. Size is never a reason to delete a reachable
  middleware. Both of the largest survivors were almost deleted on the
  strength of a number: `pkg/middlewares/ingressnginx/snippet` (2,185 non-test
  lines, 2,745 for the parent `ingressnginx`) and `pkg/proxy/fast` (1,348) are
  both reachable and both stay. The figures this skill used to carry (6,085 and
  2,947) were pre-R1 and counted test files; 6,085 was the *parent* directory's.
- Keep the ACME provider, all challenge types and at least one backend
  certificate store besides the local one.
- Keep the `rest` provider — it was deleted once in iteration 1 and restored
  in `669a2c3b5`; dynamic config push without a restart is the point of this fork.
- Never hand-edit `go.mod` / `go.sum` (only `go mod tidy`) or `**/zz_generated*.go`.
  The one carve-out: **this tree has no generator**, so a field added to or
  removed from a config type must be hand-ported into its `DeepCopyInto`. Nothing
  will tell you that you forgot — `pkg/config/dynamic/zz_generated.deepcopy.go` is
  checked by eye. (Upstream paths that a re-derivation may restore —
  `pkg/provider/kubernetes/crd/generated/`, `webui/static/` — are still never
  hand-edited, but they do not exist here; see R11.)
- Logging is `github.com/rs/zerolog` only — never `log`, `slog`, `logrus`.
- Comments answer *why* and end with a period. Commit messages in this fork carry
  **no** `Assisted-by:` trailer — `AGENTS.md` forbids it here (the upstream
  disclosure policy applies only to patches sent to `traefik/traefik`).

## Procedure

### Phase 0 — measure, before touching anything

Copy `scripts/verify-lite.sh` into the target repo (or
`bash <skill-dir>/scripts/verify-lite.sh` from its root) and run it. It prints
the current state against every rule; on a clean upstream checkout most rules
fail, and that baseline is what later passes are compared to. Exit code = number
of failed checks, and there is no wrapper target for it in this tree — `Taskfile.yml`
does not know it exists, so it is run by hand or from a pre-push hook.

The last measured state — the failure and warning counts, and which warnings are
open rulings rather than unfinished removals — is `references/gotchas.md` §6. Read
it for the record, then **run the script and quote what it prints now**. Never carry
a number across a repair.

Every figure in this domain was, at least once, measured before the change that
invalidated it. In the cycle that produced R1–R10, four of the eleven baseline
failures were errors in the planning documents rather than in the tree. §6 lists
which, and how each was caught.

A tree that has not had this cycle's removals yet will report several R11/R12/R14
failures on its first run; that is the expected signal, because those rules were
written after the deletions they describe.

### Phase 1 — replay the fork's own commits (re-derivation only)

**Features first, removals last.** Replay the five fork-only commits onto the new
tag before deleting anything, because the feature commits and the removal series edit
the same bodies in `buildConstructor`. `references/fork-features.md` lists each
commit, its files and the replay order. Start by finding the fork-only set:

```bash
base=$(git merge-base HEAD origin/master) \
  || { echo 'empty merge base — git fetch origin first' >&2; exit 1; }
git cherry -v "$base" HEAD                  # '+' = not upstream
```

Take the base from the **branch**, never a tag. `git fetch origin --tags` lands tags
in `refs/tags/`, so `git merge-base HEAD origin/<tag>` dies, `$( )` expands to
nothing, and the range still exits 0 with zero commits — an agent reads that as "the
fork has no history" and skips the phase. `references/fork-features.md` has the
reproduction.

Three traps, all detailed there:

- **Remote names.** `origin` is upstream and `github` is the fork; no remote named
  `upstream` exists. Read `git remote -v` first.
- **The fifth commit is load-bearing.** Four are `feat:`; the fifth — "fix: local e2e
  test" — adds `tests/e2e/` and `Taskfile.yml`, which upstream lacks. Skip it and
  every gate passes over nothing while the proxy never runs.
- **Replay the five; never replay the removal commit.** The rules re-implement it. One
  exception: hand-apply its `zz_generated.deepcopy.go` hunk
  (`git show … -- <file> | git apply`) — nothing here regenerates that file, and no
  other commit carries it.

Hashes rotate on every rebase; **subjects do not**. Match the `(lite Rn)` marker by
subject, and treat any SHA in these files as evidence of *which* change, never an
address.

### Phase 2 — deletions that need no edit anywhere else

Each is a predicate, not a file list, so it survives a version bump. None of
them requires an edit in application code — R8 and R11 edit tooling and prose
only. The removals that *do* need rewiring (R4, R5's API/dashboard surface, R12)
are in Phase 3, and R13/R14/R15 are probes that guard work done elsewhere. Full table
and the exact commands: `references/removal-map.md`.

- **R1 tests** — delete every `*_test.go` outside `tests/e2e/`, every
  `fixtures/`/`testdata/` dir under `pkg`+`cmd`, and `pkg/testhelpers`. Keep
  `tests/e2e/harness`, `tests/e2e/visdom` and root `visdom/` — those keepers are
  fork code, so their absence is a skipped cherry-pick, not an over-deletion.
- **R2 unreachable packages** — subtract `go list -deps ./cmd/traefik` from
  `go list ./pkg/... ./cmd/...`. A conforming tree returns exactly one line,
  `pkg/provider/constraints` (ruling C3).
- **R3 providers** — `pkg/provider/` contains exactly `acme aggregator
  constraints file rest traefik`.
- **R5 plugins / API / dashboard / collector** — the files go. The durable hazard is
  the **residue class**: a removed capability whose config surface survives yields a
  rejected dynamic configuration, not a startup error. The class is not closed.
- **R6 Kubernetes closure** — `go list -deps ./cmd/traefik | grep -c '^k8s.io/'`
  → 0. Deleting the provider does not move it; one 70-line file,
  `pkg/types/k8sdetector.go`, held 258 of the 259 up.
- **R7 orphaned config surface** — a static field that nothing reads is dead. The
  top-level probe FAILs; the nested half WARNs, and its list is a floor, not a
  census.
- **R8 tooling** — the surviving `Taskfile.yml` and `.golangci.yml` must do real work
  on paths that exist. Probe target *definitions*, not exit codes.
- **R15 the deep copy is complete** — the reference fields of `type Middleware
  struct` and the `in.<Field> != nil` arms of its `DeepCopyInto` are the same set, in
  both directions. Nothing regenerates that file on this tree.

R4, R9–R14 and the exact command set for every rule are in
`references/removal-map.md` §1. Load it before editing: the residue-class members,
the floor-not-census caveat, the Makefile **pattern-rule** false-fail, and the
fork-authored-test list (ruling D1) all live there.

### Phase 3 — deletions that require rewiring

These are the edits that took two iterations to get right. **Read
`references/removal-map.md` §2 first** — it lists, per removal, which production
files reference the capability and what the edit is (`static_config.go`,
`aggregator.go`, `cmd/traefik/traefik.go`, `cmd/traefik/logger.go`,
`traefik/internal.go`, `managerfactory.go`, `pkg/server/server.go`,
`pkg/server/middleware/middlewares.go`). Every task here is one commit and must
leave the tree compiling. Two traps survive the detail:

- **`go build ./cmd/traefik` green is necessary and insufficient.** It never reads a
  `_test.go` — that is how a removed package's import survived nine integration test
  files and surfaced only at `go mod tidy`. Judge each commit with `go vet ./...`.
- **Ruling D7 changed the shape.** The old instruction was "shrink, do not delete" —
  gut a function, keep its signature. D7 deletes the umbrella outright and edits
  every call site instead: the chain builder, the server wiring, the signal handlers
  and the request logger each *lose* a hook rather than gain a no-op.

Two files stay under that scrutiny: `pkg/provider/configuration.go` (its five
functions are live) and `pkg/plugins/types.go` (the type declarations, without the
Yaegi and WASM runtimes). Both are `references/gotchas.md` §1. What D7 knowingly
leaves behind — `GetTracingInformation()`, defined on 30 middleware types and called
by nothing — is reported by `verify-lite.sh` R12 as an `info` line, not a gate.

### Phase 4 — module graph and tooling

1. `go mod tidy` — it only resolves on a tree that type-checks, so it comes
   after Phases 2–3, and again after any later removal. **There are two modules**
   (root, and `pkg/config/dynamic/ext`, replaced locally in `go.mod`); tidy both
   or the nested one drifts unnoticed. `go mod tidy -diff` empty is the cheapest
   completeness proof for the whole tree: a half-removed import makes it fail
   where `go build` stays green.
2. Retarget the test *tooling*. There is no CI any more (ruling E3 deleted
   `.github/`), so `Taskfile.yml` is the only runner and `task e2e` the only gate
   that executes the binary. The reason has not changed: with zero unit tests,
   `go test ./pkg/...` reports `no test files` and **exits 0** — a step that
   passes over nothing. Keep `-tags e2e` load-bearing wherever `./tests/...` is
   compiled: without the tag every e2e file is excluded and the command is
   vacuous, not green. R14 checks that every `task <name>` `AGENTS.md` documents
   is actually defined.
3. Delete the build tooling that points at removed paths (`script/code-gen.sh`,
   the `generate*`/`test-ui-unit` targets, `generate.go`) — and, under rulings
   E2/E6, the rest of the upstream tooling tree: `Makefile`, `.github/`,
   `webui/`, `internal/release/`, `flake.nix`/`flake.lock`, `Dockerfile`, the
   `cloudbuild*.yaml` files, `.goreleaser.yml.tmpl` and `.claude/skills/release`.
   The old instruction to **keep `internal/release/`** is gone with the CI that
   invoked it: nothing in this tree publishes, and `dist/` is a build output.

Consequence of 3, and of R1: `zz_generated.deepcopy.go` has no generator on this
tree. A config-type change that upstream would have regenerated must be
hand-ported into `pkg/config/dynamic/zz_generated.deepcopy.go`, and **no check in
this tree will tell you that you forgot** — `make validate-files`' generated-files
check went with the Makefile. `AGENTS.md` records it as a known blind spot; the
only defence is reading the deepcopy file next to the struct you edited.

### Phase 5 — rulings, not removals

Some items are reachable code whose loss is a capability decision. They need the
owner's answer, not an inference from size. **Ask, don't assume**, and read
`references/decisions.md` first so an answered ruling is not re-litigated.

Answered for the current tree — the full context, stakes and consequences per entry
are in `references/decisions.md`:

- **D1** fork-authored tests — delete all four; no R1 exemption.
- **D2** SemConv/OTel metrics — **superseded by D7**. Its truthfulness rule still
  binds: never present an inert path as "works".
- **D3** v2 rule syntax — removed, and it fails **loudly** (startup, and at
  `AddRoute` for HTTP and TCP). Deleting `matcher_v2.go` alone was the bug: an
  unknown syntax key falls through to the v3 parser, so v2 rules would match
  differently. `""` and `"default"` keep falling through to v3.
- **D4** mode — repair `dev` in place, decided **per cycle**; granted twice so far.
- **D5** test tooling — retargeted at `task e2e`, not deleted.
- **D6** ACME gate — the offline `--acme-probe` proves *wiring* only; issuance stays
  a human act.
- **D7** observability is a capability, not a package — deleted outright, and the
  chain builder, server wiring and request logger are edited to accept it. This is
  the ruling that overrides "remove only / do not refactor the core runtime".
- **D8** upstream tooling and prose — `Makefile`, `script/`, `.github/`, `docs/`,
  `webui/`, the release machinery and every root `*.md` but `AGENTS.md` are gone;
  `task` is the single entry point.

Open — still the owner's call. Current figures are in `references/gotchas.md` §6;
the stakes are in `references/decisions.md`'s open-rulings table:

- **ACME DNS-01 (C2)** — the largest share of the dependency closure, in exchange for
  wildcard certs; also the only route to dropping `testify`. HTTP-01 and TLS-ALPN-01
  are unaffected.
- **Firestore ACME store (C1)** — multi-node certificate persistence, and since D7
  the only reason any `go.opentelemetry.io/*` packages stay linked.
- **`pkg/provider/constraints` (C3)** — provably unwired, but named in the goal file's
  keep-list, so R2 exempts it.
- **`GetTracingInformation()` scaffolding** — defined on 30 types, called by nothing;
  reported as `info`, not gated.
- **`contrib/`** — Grafana dashboards for a capability D7 deleted; nothing references
  them.

## Gates

**Gate 1 — build.** All seven, in order. A stale artifact can satisfy "the binary
exists", so check provenance, not existence:

```bash
d=$(mktemp -d) && CGO_ENABLED=0 go build -o "$d/traefik" ./cmd/traefik && du -h "$d/traefik"
task go:release && ./dist/darwin/arm64/traefik version   # Version == `git rev-parse HEAD`
go vet ./...                          # production code: 35,618 lines, not upstream's 68,527
go vet -tags e2e ./tests/...          # without the tag this is vacuous — every e2e file is tagged
task go:check                         # `go mod tidy -diff` in BOTH modules
task go:lint                          # golangci-lint over the lines changed since HEAD~1
task e2e                              # the only check that executes the binary
```

Do **not** put `go test ./...` in Gate 1. After R1 it reports `no test files`
for every package and exits 0; that is an absent gate, not a green one. The same
trap has a second shape: `go test ./tests/...` **without** `-tags e2e` also
exits 0 over an empty package, so check the tag wherever it appears.

**Gate 2 — middlewares intact.** Every `pkg/middlewares/...` package must be in the
binary's dependency closure:
`comm -23 <(go list ./pkg/middlewares/... | sort -u) <(go list -deps ./cmd/traefik | sort -u)`
→ empty. Sort **both** inputs — an unsorted second input returns the entire first
list and reads as a perfect pass. The probe, the correct package/directory counts,
and the `ls pkg/middlewares | wc -l` trap are `references/removal-map.md` (R10) and
`references/gotchas.md` §2/§6.

**Gate 3 — ACME intact.** `bash scripts/verify-lite.sh --acme-probe` builds the
binary, boots it against a dead CA with a `certificatesResolvers` stanza and a
`Host()` router, and asserts the log shows a registration and a certificate attempt.
**A probe PASS is not Gate 3** — it proves the wiring, not that a CA issued a
certificate. The gate itself is an **out-of-band** human record: a real issuance
against `acme-staging-v02` on or after this commit, written down. That record is
still outstanding. The probe's two ways of lying — a `PathPrefix` rule parses no
domain, and zerolog's console writer puts ANSI between key and value — and the full
ruling are `references/decisions.md` D6 and `references/gotchas.md` §2.

**Gate 4 — removal completeness.** Prefer the dependency closure over the line
count: `go list -deps ./cmd/traefik | wc -l`, and `grep -c '^k8s.io/'` over the same
list must be 0. A line target can be met by deleting code the fork wants to keep, so
the closure is the honest metric; `verify-lite.sh` prints it and the base-tag line
measure on every default-mode run. `go mod tidy -diff` empty in **both** modules is
the proof that no half-removed import survives. Current figures:
`references/gotchas.md` §6.

## Working the tree

- One logical change per commit; every commit leaves the tree compiling and
  `task e2e` passing. Tasks that cannot (a struct edit and its `tidy`) land as
  adjacent commits, in that order.
- **Never `git stash` in a shared worktree**; use a unique tag if you must.
- Before deleting a directory, grep for its path in **string literals**, not
  only in import blocks — that is how `integration/fixtures/https/` silently
  broke `pkg/tls` for an iteration.
- After a deletion, re-read every surviving *imperative* (regenerate X, run Y),
  not only every number. Commands go stale faster than figures.
- When a probe fails and you cannot explain it, read the code that produces the
  output instead of relaxing the probe. Every finding in `references/gotchas.md`
  §2 came from a check that was wrong before the tree was: the ACME probe needed
  a `Host()` rule, not a `PathPrefix()` one; its log needed ANSI stripped before
  grepping; and its cleanup needed `kill $!`, because `pkill -f acmeprobe/traefik`
  does not match a process launched as `./traefik` — the orphans held the port and
  the next run reported "ACME broken".
- A check that cannot distinguish "passed" from "never ran" is an absent gate.
  Four shapes seen here: `go test` over zero test files, `go test ./tests/...`
  without `-tags e2e`, a workflow **job** left behind after its only step is
  deleted, and a **`hasnt` path probe with no partner** — deleting the directory
  makes it green forever, so every "X is gone" check needs a companion on a
  surviving reader of X (R4's config-surface greps, R5's `/api/providers` probe).
  Prefer making the check fail loudly (a WARN line, then a FAIL) over leaving it
  green.
- Grepping a **deleted** file exits 0 and prints nothing. Since R11 deleted the
  Makefile, `script/` and `.github/`, any probe written against them must become a
  path-absence check, not a content check — otherwise the rule passes on an
  untouched upstream tree.
- Adding a probe that currently FAILs is safe here and is the honest option:
  `verify-lite.sh` is not installed into the repo and no task runner target calls
  it, so a red check breaks nothing while it documents the bug.

## Resources

- `scripts/verify-lite.sh` — executable R1–R15 + the four gates. Run from the
  target repo's root (`bash <skill-dir>/scripts/verify-lite.sh`, or copy it in).
  `--fast` skips anything that shells out to the go tool, `--full` adds
  `go vet`, a clean build and `go mod tidy -diff` in both modules, `--acme-probe`
  also boots the binary against a dead CA. Exit code = number of failed rules;
  **WARN lines do not count** — they are findings awaiting an owner's ruling, not
  unfinished removals. `MIN_MIDDLEWARES` and `ACME_PROBE_PORT` are the two knobs.
  Nothing in this tree calls it (there is no CI and no Makefile), so it is a
  pre-push habit or a Phase 0 measurement, never an automatic gate.
- `references/removal-map.md` — the delete/keep tables, the cross-reference fix
  tables per removal, and the exact command sets. Load before Phase 2.
- `references/gotchas.md` — dependency facts that are not discoverable by
  reading one file, the probes that lie (and their correct forms), and the
  alternatives already rejected (so they are not re-argued). §6 is the last
  measured state of this tree, with the planning-document errors it exposed.
- `references/fork-features.md` — the fork's own commits, what each adds, and
  the replay order for Phase 1. Read its "hashes move, subjects do not" note
  before quoting any commit SHA from these files.
- `references/decisions.md` — the decision log (D1…D8) for every ruling that was
  *not* a mechanical removal: context, alternatives, consequences, and which are
  still open. Check it before asking an owner a question that is already answered,
  and before re-arguing one that has been superseded (D2 is).
