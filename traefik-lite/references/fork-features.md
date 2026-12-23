# Fork Features

The lite tree is upstream plus five commits of its own, then a derived series of
removals. Phase 1 replays the five onto the new tag **before** any deletion.
Nothing here is inferable from the tree once the removals have run — that is why
it is a file rather than a `git log` grep away.

The series is no longer one commit: 36 derived commits carry the removals, of
which 21 landed in the cycle that dissolved the observability capability (ruling
D7) and deleted the tooling and prose trees (D8). The five features are still the
only things to replay.

The fifth is not a `feat:` commit and is easy to miss, and it is the one every
gate in this skill depends on: upstream has **zero** files under `tests/e2e/` and
no `Taskfile.yml` (its e2e layer is `integration/`, 354 files, Docker-and-Tailscale
based). So `tests/e2e/harness`, `tests/e2e/visdom` and `task e2e` — what R1
protects and Gate 1 runs — are fork-authored, and a re-derivation that does not
replay `1e118e38b` has no test gate at all.

## Hashes move; subjects do not

The lite branch has been rebased at least once, so **only the five replayed
commits below have stable hashes** — everything derived from them rotates. On the
tree this was written against (`dev` at `e50601a8e`) the four features are still
`d8fae6768`, `cab99e478`, `29c645ac7`, `e82e168f1` and the harness commit is
`1e118e38b` (once `85ec40799`), but the removal commit is `01cc6b063` where older
documents say `c67c70caa`, and the report/docs commits are gone entirely.

Find the real set every time; never trust a hash copied out of a document, and
never take the merge base from a tag:

```bash
base=$(git merge-base HEAD origin/master) \
  || { echo 'no merge base with origin/master — fetch it first (git fetch origin); an empty base turns the range into nothing' >&2; exit 1; }
git log --oneline "$base"..HEAD
# the four features carry a `feat:` prefix and the harness fix a plain `fix:`;
# every derived commit in this fork is marked `(lite Rn)` in its subject so it is
# recognisable after a rebase.
```

**`origin/<tag>` does not resolve in this repo, and the failure is silent.**
`remote.origin.fetch` is `+refs/heads/*:refs/remotes/origin/*`, so tags exist only
under `refs/tags/`. `git merge-base HEAD origin/v3.7.12` dies with
`fatal: Not a valid object name`, the `$( )` expands to nothing, and the range
still exits 0 with zero commits in it:

```bash
out=$(git log --oneline "$(git merge-base HEAD origin/v3.7.12 2>/dev/null)..HEAD" 2>/dev/null)
echo "rc=$? lines=$(printf '%s\n' "$out" | grep -c .)"   # rc=0 lines=0 — reads as "the fork has no history"
```

An agent that sees that output skips Phase 1 entirely and ships a tree that
passes every rule while losing prerouting, apikey, jwtHeaders, the Firestore
store and the e2e suite. The bare tag is the second trap: `git cherry -v v3.7.12
HEAD` counts the upstream commits *between the tag and the fork point* as
fork-only — 52 against 47 on the tree this was measured on. Take the base from
the branch, and treat both counts as of-the-moment: the fork-only number grows by
one with every commit landed here.

## Remote names

In this repo `origin` **is** upstream (`ssh://git@github.com/traefik/traefik`) and
`github` is the fork (`visdomtech/traefik`). Do not assume `upstream` exists —
read `git remote -v` first and substitute. Fetch the tags separately from the
refs they land in: `git fetch origin --tags` writes `refs/tags/*`, never
`refs/remotes/origin/v3.7.12`, which is why the tag form of the command above
cannot work no matter how up to date the clone is.

```bash
git remote -v
git fetch origin --tags && git fetch github
```

## Finding the fork-only commits

```bash
git cherry -v "$(git merge-base HEAD origin/master)" HEAD
# '+' = not present upstream. On the tree this was measured on that is 47 commits:
# the five replayed ones, and 42 derived ones — the removal/tooling series marked
# `(lite Rn)` plus the tidy, gofmt and comment-repair commits that follow each
# removal. None of the derived ones is replayed, and the total is not a constant:
# it is one larger after every commit landed on this branch.
```

Fork point of record: `43bc3aff6` ("Fix sticky cookie expiration per request",
`v3.7.12-5`), which is `git merge-base HEAD origin/master`. The base is a `master`
commit, not a tag — `v3.7.12` is the closest tag, so re-derivation *starts* at
whatever the newest tag is while the fork-only set is still measured from the
branch point. Those are two different refs and conflating them is the bug above.

## The five commits, in replay order

Replay parent-first. `29c645ac7` is the parent of `e82e168f1`, so it goes before
it — the removal report's §3.1 replay table lists them in the opposite order,
which cherry-picks fine but is not the real topology. Prefer the order below.

### 1. `d8fae6768` — feat: add prerouting support using static config

+55/−4 over 4 files. Adds a middleware chain that runs **before** routing,
configured per entrypoint in *install* config rather than dynamic config.

| File | Change |
|---|---|
| `pkg/config/static/entrypoints.go` | `PreRoutingMiddlewares []string` on `EntryPoint` |
| `pkg/config/runtime/runtime.go` | `PreRoutingMiddleware` type + `Configuration.PreRoutingMiddlewares map[string][]string` |
| `pkg/server/router/router.go` | `extendWithPreRoutingChain(ctx, entryPointName, epChain)` — builds the chain and `preRoutingChain.Extend(c)` so it wraps the default handler; the commit's own follow-up note is "make the prerouting chain insert before the obs chain" |
| `cmd/traefik/traefik.go` | threads the static list into the runtime configuration |

Why it survives every later phase: it edits the request path, which is the one
thing the lite tree never trims.

### 2. `cab99e478` — feat: visdom specific middlewares

+2,497/−2 over 17 files. Two middlewares, both using a **named-configs** shape
(`*Xs` holding `map[string]X`) that differs from upstream's flat middleware
structs:

| Path | Lines | Notes |
|---|---|---|
| `pkg/middlewares/apikey/{middleware.go,api_key.go}` | 513 | `ApiKeyAuth` in dynamic config is `*ApiKeyAuths` → `map[string]ApiKeyAuth`; built by the `case "apiKeyAuth"` arm in `pkg/server/middleware/middlewares.go` |
| `pkg/middlewares/jwtHeaders/{jwt_header_provider.go,jwt_headers.go,rsa.go}` | 653 | `JWTHeaders` in `pkg/config/dynamic/middlewares.go` |
| `pkg/config/dynamic/middlewares.go` | +71 | the two new config types |
| *not in this commit:* `pkg/config/dynamic/zz_generated.deepcopy.go` | +88 | the deep copy of those two types, landed separately in `247179e02` and therefore **absent from a replay of #2 alone**. Nothing generates it in this tree, so the gap is silent: `Middleware.DeepCopyInto` begins with `*out = *in` and then overwrites each pointer field, so with no arm for `ApiKeyAuth`/`JWTHeaders` the copy keeps the *same* pointer — one `*ApiKeyAuths` shared by every configuration generation the watcher and the aggregator pass between providers. Apply that one hunk with the replay; see "Never replayed" |
| `pkg/server/middleware/middlewares.go` | +22 | two `if config.X != nil` arms + 2 imports — there is no `switch` here, so "add a `case`" is the wrong mental model |
| `pkg/server/router/router.go` | +1/−1 | a one-line touch to the same function `d8fae6768` rewrites; this is replay pair #1↔#2 colliding before any rule runs |
| `pkg/provider/kubernetes/crd/kubernetes.go`, `crd/traefikio/v1alpha1/middleware.go` | +2 each | **deleted later by R3** — replay them anyway, do not hand-strip the commit |
| `integration/visdom_test.go` | +97 | **deleted later by R1** |
| `pkg/middlewares/{apikey,jwtHeaders}/*_test.go` | 1,044 | deleted by R1 — ruling D1 granted no exemption. Their behaviour is covered by `tests/e2e/visdom` instead |
| `.go-version` | 1 | will conflict on every re-derivation — take upstream's |
| `visdom/conf/jwt_header_test.yaml`, `visdom/test.md` | +91 | root `visdom/`, which R1 explicitly keeps |

`buildConstructor` dispatches on `if config.X != nil` in one long function, so this
commit and every middleware-touching removal edit the same body — that is what
makes replay order matter.

It also leaves two files **unformatted** — `apikey/middleware.go` and
`jwtHeaders/jwt_header_provider.go`, which is why `13e1682b8` exists in this
tree's history. After replaying #2, run `task go:fmt` before the first build, or
`task go:lint` (which lints changed lines only) will flag the fork's own code.

### 3. `29c645ac7` — feat: ci/cd for visdom traefik

+82/−267 over 16 files. Release plumbing, not runtime code.

- Adds `cloudbuild.yaml`, `cloudbuild_publish.yaml`, `.dockerignore`,
  `.gcloudignore`, a `release-please.yaml` job (+13).
- Deletes upstream's issue and PR templates (`.github/ISSUE_TEMPLATE*`,
  `PULL_REQUEST_TEMPLATE*`, `FUNDING.yml`) — −207 lines.
- Edits `Dockerfile` (13), `Makefile` (4), `script/crossbinary-default.sh` (2).

Replay it third, because it is `e82e168f1`'s parent and the order in this file is
the order the fork actually happened. Measured at `e50601a8e`, **nothing this
commit adds survives**: R11 deletes every path it touches — `.github/` (including
the −207 of upstream issue and PR templates it removed), `Dockerfile`,
`cloudbuild*.yaml`, `.dockerignore`, `.gcloudignore`, `script/` and the `Makefile`
(rulings E2/E3/E6). So skipping it is safe in a way skipping #2 or #5 is not. It is
still replayed by default, for two reasons: keeping Phase 1 mechanical is the whole
point of this file, and a rule whose predicate is "this path is absent" is
satisfied either way, so there is nothing to gain by deciding per-tag which
fork commits "matter". What is *not* safe is hand-stripping a commit to its
surviving parts — that is re-deriving by memory, the failure mode this file exists
to prevent.

### 4. `e82e168f1` — feat: cert store implementation based on firestore

+653/−36 over 6 files. The multi-node ACME certificate store.

| Path | Notes |
|---|---|
| `pkg/provider/acme/firestore.go` (333) | `FireStore` implementing the store iface; `SyncCertificates` takes a `resolverName` for interface compatibility but ignores it — certs are keyed globally by domain |
| `pkg/provider/acme/store.go` (+37/−1) | `StoreType` enum: `LocalStore` / `FireStore`; `FireStoreConf` |
| `pkg/provider/acme/provider.go` (+128/−28) | the store selection + renewal path |
| `pkg/provider/acme/local_store.go` (+36) | in-memory cert accessor used by the sync |
| `cmd/traefik/traefik.go` (+24/−7) | construction — **#1 edits this file too, and so do R4/R11/R12**, so replay first |
| `pkg/provider/acme/firestore_test.go` (95) | deleted by R1 — ruling D1 granted no exemption |

This is the fork's biggest external dependency (`firebase.google.com/go/firestore`
in the closure) and the subject of ruling C1. It is also the reason **44
`go.opentelemetry.io/*` packages are still linked** in a tree where R12 deleted the
whole observability capability — `firestore.go` → `cloud.google.com/go/storage`.
Answering C1 changes that number; a green R12 does not.

### 5. `1e118e38b` — fix: local e2e test

+560/−26 over 7 files, and the name undersells it: this commit **creates the
whole end-to-end layer**, which upstream does not have (`git ls-tree` at the merge
base shows zero files under `tests/e2e/` and no `Taskfile.yml` — upstream's
equivalent is `integration/`, 354 files that need Docker and Tailscale).

| Path | Notes |
|---|---|
| `Taskfile.yml` (+50) | defines `task e2e`, `task go:release` — every gate in this skill invokes go-task through this file |
| `tests/e2e/harness/harness.go` (+294) | builds and launches the binary, waits for readiness, tears it down |
| `tests/e2e/harness/runmain.go` (+44), `doc.go` (+33) | `TestMain` entry the e2e packages call |
| `tests/e2e/visdom/main_test.go` (+77), `jwt_headers_test.go` (+60) | the only tests that survive R1, and the only check that executes the binary |
| `Makefile` (+2/−26) | deletes `test-integration`, the two conformance targets and `pull-images`; `test:` stops calling `test-integration` |

Replay it **last** of the five: it is the newest, and its `Makefile` half edits the
same lines the tooling rules touch. Where it conflicts with a newer tag, take the
**fork** side for the deleted integration targets — removing them is R1's intent,
not an accident of this commit. R11 then deletes the `Makefile` outright (ruling
E2), which is why this commit's Taskfile half is the survivor: `Taskfile.yml` is 68
lines now, and `e2e`, `go:release`, `go:fmt`, `go:lint`, `go:check` and `dist` are
its only tasks.

If this commit is not replayed, R1 has nothing to keep, Gate 1's `task e2e` fails
with "task not found", and the tree passes every remaining rule while never
running the proxy. That is the silent failure mode to watch for after a
re-derivation.

## Where the five collide

Not after the replay — *during* it, and again when the rules run. Measured from the
numstats above:

| Hot file | Replayed by | Then edited by | What to expect |
|---|---|---|---|
| `cmd/traefik/traefik.go` | #1 (+8/−3), #4 (+24/−7) | R4 (`f9a0f054a`, `6ed2d4375`, `6d745b657`), R12 (`1833d9f65`, `c5f536c32`), R11 | three parties in one `main`. Replay #1 before #4 (they are not adjacent in the branch), then let the rules delete the observability wiring *around* the fork's calls. If a rule runs first, #4's context lines — which assume `setupTracing` and `registerMetricClients` exist — do not match |
| `pkg/server/router/router.go` | #1 (+38/−1), #2 (+1/−1) | R12 (`1833d9f65`, `8d275089c`) | #1 and #2 collide with **each other** on the same function on a pristine tag, before any rule exists. #2's one line is a context change to the chain #1 builds |
| `pkg/server/middleware/middlewares.go` | #2 (+22) | R4/R12 removed the observability imports, not the arms | the fork's two arms must survive the capability deletion. Gate 2 (`comm -23 <(go list ./pkg/middlewares/...) <(go list -deps ./cmd/traefik)`) is the check; 6 references to `ApiKeyAuth`/`JWTHeaders` are expected here |
| `pkg/config/dynamic/middlewares.go` | #2 (+71) | `6ed2d4375` deleted `ForwardAuth.HeaderField` from the same file | a type-set edit and its `zz_generated.deepcopy.go` hand-port are **adjacent commits** — there is no generator in this tree to do it for you |
| `Makefile` | #3 (+2/−2), #5 (+2/−26) | R11 (`fb100ef1a`) deletes the file | replay both, then delete it. Never skip #5 to avoid the `Makefile` conflict: its Taskfile and `tests/e2e/` halves are Gate 1 |
| `.go-version` | #2 (+1/−1) | — | conflicts on every re-derivation; take upstream's |

The two follow-ups this table implies are already in history and will recur:
`13e1682b8` gofmts the two files #2 leaves unformatted, and `86094cf7d` gofmts two
files the removal commit left. Run `task go:fmt` after the replay and again after
each rule, rather than carrying a formatting commit forward.

## Never replayed

| Commit (subject to match) | Why |
|---|---|
| "fix: simplify codebase — remove non-core providers, API, plugins, metric backends while keeping middlewares and ACME" (`01cc6b063`, was `c67c70caa`; 1,292 files, −271,449) | It is the **output** of rules R1–R9, not an intent. Replaying it onto a newer tag conflicts everywhere and deletes files the new tag renamed. Re-run the rules instead |
| "chore: fix go mod and generate crd resources" (`247179e02`) | **Except one hunk.** Its `pkg/config/dynamic/zz_generated.deepcopy.go` half (+88) is the `DeepCopyInto`/`DeepCopy` pair for `ApiKeyAuth`, `ApiKeyAuths` and `JWTHeaders` — the fork's own middleware types, added by replayed commit #2, with nothing in this tree to generate them. It survives R1 and R3 and no other commit carries it, so skipping this commit whole silently deletes it. Take the hunk alone: `git show 247179e02 -- pkg/config/dynamic/zz_generated.deepcopy.go \| git apply` (verified to apply clean onto `v3.7.12`'s copy of the file). Everything else in it is regenerated — go.mod and go.sum by `go mod tidy` — or deleted by a rule: docs by R11, `pkg/provider/kubernetes/crd/**` by R3, `integration/**` by R1, `script/code-gen.sh` by R11 |
| the 42 remaining derived commits | R1, R2, R4, R5, R6, R8, R9, R11, R12, R13 and C-v2 labelled commits, plus the tidy-drift, gofmt and dangling-comment repairs that follow each removal. `git log --oneline "$(git merge-base HEAD origin/master)"..HEAD` prints them; every one is a rule or a consequence of a rule, and replaying a consequence onto a fresh tag is double-deleting |

Two of those derived commits are labelled `chore:` with **no** `(lite Rn)` marker —
`60bae5c28` (align AGENTS.md with the surviving tooling) and `86094cf7d` /
`13e1682b8` (gofmt repairs). The rule of thumb still sorts them: if the diff is the
consequence of a rule, re-derive it; if it is a capability the fork added, replay
it. Match on **subject**, not hash — the hashes rotate on every rebase, and this
file has already had to correct one (`c67c70caa` → `01cc6b063`).

## Post-replay checklist

After the five cherry-picks, before Phase 2. These are probes on the *features*, run
against a tree that still has all of upstream in it — the removal rules have not
run yet, so nothing here can fail for absence:

```bash
go build ./cmd/traefik                       # green, still the full upstream tree
grep -rn 'ApiKeyAuth\|JWTHeaders' pkg/config/dynamic/middlewares.go | wc -l    # 9
grep -rn 'ApiKeyAuth\|JWTHeaders' pkg/server/middleware/middlewares.go | wc -l # 6
grep -rn 'PreRoutingMiddlewares' pkg/config/static/entrypoints.go | wc -l       # 1
grep -rn 'FireStore' pkg/provider/acme/store.go | wc -l                         # 8
ls Taskfile.yml tests/e2e/harness/harness.go visdom/test.md                     # all must exist
task go:fmt                                                                    # #2 lands unformatted
task e2e                                                                       # the one gate that runs the proxy
```

Then, after the rules have run, re-run the feature probes: the dynamic and
middleware counts above must survive R4 and R12 (they did at `e50601a8e`: 9 and 6),
`FireStore` must survive R3 and R6, and `visdom/` must survive R1. A feature probe
that returns 0 after a removal means the removal ate a fork capability — that is a
ruling, not a cleanup, and Gate 2's closure probe is what catches the middleware
half of it.

If a cherry-pick conflicts in `pkg/server/middleware/middlewares.go` or
`cmd/traefik/traefik.go`, resolve it by taking **both** sides — the fork's added
arm and upstream's reordering. Do not "simplify" during the replay: that is a
refactor of untouched code and it makes the next re-derivation harder, because
the conflict you skipped today recurs identically every release only if you
resolved it mechanically.
