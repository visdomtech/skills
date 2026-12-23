# Decisions

The ADR log for the lite tree. These are the rulings that turn a *removal* into
an *edit plus a probe* — the ones an agent cannot infer from the code, because
the code is exactly what they change.

**Why they live here and not in the repo.** This tree has no ADR convention: no
`docs/adr/`, no `docs/decisions/`, no `.adr-dir`, and neither `AGENTS.md` nor the
(now deleted) `CONTRIBUTING.md` ever defined one. The case was stronger before
this cycle: `docs/` was then 48,737 lines of MkDocs describing features the lite
tree had already deleted, and writing the record into it would have put the
decisions inside the thing under decision. D8 deleted `docs/` outright, so the
only surviving in-repo prose is `AGENTS.md` — which is a *guide*, not a log, and is
itself re-derived. The skill directory is the durable home: it is loaded before
every re-derivation, which is precisely when the decisions matter.

**Naming.** Earlier planning documents labelled these questions `C1`–`C8` and
`D1`. They are numbered `D1`… here, once and permanently, with the old label kept
in each entry's *Ruling* line so the existing references still resolve.

**Lifecycle.** `Accepted` → `Superseded by Dn` or `Deprecated`. A decision is
never deleted, including the ones that were wrong: D3's entry records that the
plan's own R6 fix was incorrect, and that record is what stops the next pass from
re-applying it.

---

## D1 — Fork-authored unit tests are deleted with the rest of the suite

- **Status:** Accepted
- **Date:** 2026-10-02
- **Ruling:** the "D1 exemption question" in the removal report. Landed as `b9e5045b4`.

### Context

R1 deletes every `*_test.go` under `pkg/` and `cmd/`. Four of those files were
written by the fork, not upstream: `pkg/middlewares/apikey/apikey_test.go`,
`pkg/middlewares/jwtHeaders/jwt_header_provider_test.go`,
`pkg/middlewares/jwtHeaders/jwt_headers_test.go` (all from `cab99e478`) and
`pkg/provider/acme/firestore_test.go` (from `e82e168f1`) — 1,139 lines that test
code the fork intends to keep. Exempting them would leave a tree with exactly four
unit tests, whose `make test-unit` target and CI job would then exist again,
whose goldens and `pkg/testhelpers` dependencies would have to be partly retained,
and whose R8 probe ("a CI job running `go test` over zero files is a failure")
would flip meaning every release depending on whether upstream touched those four
files.

### Decision

Delete all four. The lite tree has **no** unit tests, by design, and `tests/e2e/`
is the only layer that executes the binary.

### Alternatives considered

- **Exempt the four** — rejected: it re-introduces the whole test-support surface
  (harness, fixtures, `make test-unit`, the CI job) for four files, and it makes
  R1 a rule with exceptions, which is the form that rots.
- **Port them into `tests/e2e/`** — rejected: they are white-box tests of
  unexported behaviour (`buildHeaderMap`, key hashing), and the e2e harness starts
  a binary rather than calling into a package. Porting them is a rewrite, not a
  move.
- **Keep them as `_test.go` files but delete the CI job** — rejected: a test suite
  nothing runs is documentation that lies, and `go vet ./...` would still cover
  them while `verify-lite.sh` R1 would FAIL on them forever.

### Consequences

- The apikey and jwtHeaders behaviours are covered by `tests/e2e/visdom`
  (`TestJwtHeaders` runs in `task e2e`); the Firestore store has **no** automated
  coverage at all. Its correctness rests on the Gate 3 record.
- `verify-lite.sh` R1 has no exemption list to maintain, and R8's retargeted test
  tooling stays a single rule.
- A regression in `apikey` key hashing or Firestore sync will surface in
  production, not in CI. That is the accepted price of "one test layer".

**Amended by D8, on the wording only.** `make test-unit` and the CI job this entry
argues against are both deleted now (E2/E3), so the counterfactual is "a unit-test
task added back to `Taskfile.yml`, running `go test` over zero files". The
decision is unaffected: the rule it protects (R8's "a gate over nothing is a
failure, not a pass") survives the tooling change, which is why it is a rule and
not a file list.

---

## D2 — SemConv / OTel metrics stay, reachable and inert

- **Status:** **Superseded by D7** (2026-10-03)
- **Date:** 2026-10-02
- **Ruling:** formerly **C8** (SemConv). No commit; the state was already this.

### Context

`pkg/observability/metrics/semconv.go` and `pkg/middlewares/observability/semconv.go`
are in the binary's dependency closure and compile cleanly, but nothing installs an
SDK `MeterProvider`, so `metrics.SetMeterProvider` leaves the OTel global **no-op**
meter in place and every instrument records nowhere. R4 deleted the five backend
implementations. The question was whether SemConv should follow, be finished, or
stay as it is.

### Decision

Keep as-is. Do not remove it, do not finish it, and do not describe the current
state as "metrics work".

### Alternatives considered

- **Remove SemConv with the backends** — rejected: it is used by *protected* code
  (`pkg/middlewares/metrics`, `pkg/proxy/httputil/builder.go` takes a
  `*metrics.SemConvMetricsRegistry`), so deleting it means editing the request
  path. That is a capability decision disguised as cleanup.
- **Finish it by installing an SDK `MeterProvider`** — rejected: that is a
  **feature**, and the ground rules are remove-only.
- **Leave `otypes.Metrics` fields pointing at deleted backends** — accepted as a
  known inconsistency, on the same grounds as above: touching them is a refactor
  of untouched code.

### Consequences

- `grep -c 'Prometheus\|Datadog\|Statsd\|InfluxDB2' pkg/observability/types/metrics.go`
  stays ≥ 1 and R4 does not probe it to zero. Do not "fix" that.
- A user configuring `metrics.prometheus` gets *no* metrics, and the failure is
  silent — which is precisely the residue class R5 now FAILs on for
  `prometheus@internal`. Those two facts are the same complaint arriving from two
  directions; if a future ruling resolves one, re-read this entry.

### Superseded by D7 (2026-10-03)

The owner ruled E1+E5 the next day: observability is **one** capability, and the
middlewares that only emit telemetry are not protected by "keep all middlewares".
Everything this entry kept was deleted — `pkg/observability/metrics/` including
`semconv.go`, `pkg/middlewares/metrics/`, `pkg/middlewares/observability/`, the
`otypes.Metrics` static option type, and the `*metrics.SemConvMetricsRegistry`
parameter on `pkg/proxy/httputil/builder.go`. The `grep -c
'Prometheus\|Datadog\|Statsd\|InfluxDB2' pkg/observability/types/metrics.go` probe
in the first bullet resolved to a deleted file and is struck; R4 now probes the
*config surface* to zero instead, which is the opposite instruction. The second
bullet's silent residue was closed by `f9a0f054a` deleting
`prometheusConfiguration()` and the option together.

Why the entry stays readable: its **rejected alternative** — "remove SemConv with
the backends, because deleting it means editing the request path, which is a
capability decision disguised as cleanup" — was correct reasoning. D7 is that same
capability decision arriving through the front door instead of being inferred. The
pattern is the durable part: when a removal requires editing the request path, that
is the signal to *ask*, not the signal to skip.

---

## D3 — The v2 rule syntax is removed, and every path that accepted it rejects it

- **Status:** Accepted
- **Date:** 2026-10-02
- **Ruling:** formerly "v2 rule syntax" in the Phase 5 table. Landed as `c04280f81`.

### Context

Traefik v3 kept a v2-compatible parser (`pkg/muxer/http/matcher_v2.go`,
`pkg/muxer/tcp/matcher_v2.go`, ~480 lines) for pre-v3 rule grammars. The lite tree
has no v2 configs to migrate. The important part is the fallback: both muxers
resolve an unknown syntax key by falling through to the v3 parser, so deleting the
v2 files *alone* would not break the build — it would silently re-parse every
`ruleSyntax: v2` rule as v3, changing which requests match.

### Decision

Delete both matchers **and** convert each accept-site into a hard rejection:
`core.defaultRuleSyntax: v2` fails startup with exit 1, and a router carrying
`ruleSyntax: v2` is refused at `AddRoute` so it never matches traffic.

### Alternatives considered

- **Delete the files, leave the fallthrough** — rejected. It is a silent behaviour
  change for a documented option and it is invisible in the diff.
- **Warn and continue with v3** — rejected for the same reason, in a quieter font.
- **Keep v2 forever** — rejected: it is compatibility code for a version this fork
  never ran, and it was 480 of the 1,591 lines in `pkg/muxer` (~30%).
- **Add a `lite` build tag around it** — rejected by the ground rules (a tag is not
  a removal).

### Consequences

- Any existing config that explicitly set v2 **stops starting** or **stops
  matching**, and the operator gets a message naming the syntax and the fix
  (`rewrite the rule with the v3 syntax`). That is the intent, not a side effect.
- Three sites now carry the rejection and `verify-lite.sh` C-v2 requires all
  three, so a future re-derivation that deletes the files and forgets an arm fails
  the gate instead of shipping a silent rematch.
- `""` and `"default"` still fall through to v3 — that is upstream's alias for the
  v3 syntax, and hardening it would be a behaviour change nobody asked for.
- Verified on a running binary: a v3 `PathPrefix` router still proxies, the v2
  router on the same entrypoint yields Traefik's own 404.

---

## D4 — Repair `dev` in place rather than re-derive onto the newest tag

- **Status:** Accepted, **single-cycle** — this does not change the default
- **Date:** 2026-10-02

### Context

At Phase 0 the tree failed 11 checks. The assistant recommended re-deriving onto
`v3.7.13` (the fork had drifted one base commit behind, and re-derivation is the
skill's premise). The owner chose to close the 11 failures on the existing
`v3.7.12` base instead.

### Decision

Run Phases 2–4 against the current tree; do not fetch a new tag, so Phase 1 has
nothing to replay — the tree already carries the fork's own commits, including the
e2e harness that every gate in this skill runs.

### Alternatives considered

- **Re-derive onto the new tag** — rejected by the owner, not on the merits: the
  immediate need was a conforming tree, and re-derivation would have re-opened the
  replay conflicts before the existing ones were understood.
- **Partial repair (only the failing rules that are bugs)** — rejected: R1/R2 were
  unfinished *planned* work, and leaving them out would have kept the baseline
  number ambiguous.

### Consequences

- **The default is unchanged.** A re-derivation onto a new tag is still
  features-first, removals-last (SKILL.md Phase 1). D4 is one cycle's mode choice,
  not a revision of the procedure, and the next tag should re-derive.
- `references/fork-features.md` was not *executed* this cycle, but it was
  re-measured against history — and it was wrong: it listed four replayed commits
  where the fork has five, and parked "fix: local e2e test" in the never-replayed
  table even though it creates `tests/e2e/harness`, `tests/e2e/visdom` and
  `Taskfile.yml`, i.e. the entire gate layer. Read that file as corrected before
  the next re-derivation, and probe `task e2e` afterwards rather than assuming it
  survived.
- Several of the eleven failures turned out to be **wrong in the planning
  documents** rather than unfinished in the tree (the R6 "zero callers" claim, the
  R9 tidy claim, the R5 residue scope, the keep-list sizes, the DNS-01 closure
  share). Repairing in place — and re-measuring instead of quoting — is what found
  them; see `references/gotchas.md` §6.

### Granted a second time (2026-10-03)

The next cycle — the observability, tooling and prose removals that became D7 and
D8 — also ran in place on the `v3.7.12` base, with no fetch and no Phase 1 replay.
Two consequences of repeating the mode, neither of which the first entry predicted:

- **The hash markers drifted once more and the subjects did not.** The removal
  commit that the skill used to call `c67c70caa` is `01cc6b063` on this tree, so
  every hash in these references is evidence of *which* change, never an address.
  SKILL.md Phase 1 states the matching procedure (`git log --oneline
  "$(git merge-base HEAD origin/master)..HEAD"`). The base comes from the branch,
  never from a tag: `origin/<tag>` does not resolve in this clone, the command
  substitution expands to nothing and the range still exits 0 empty, which reads
  as "this fork has no history" — see `references/fork-features.md`.
- **Two cycles of in-place repair is a pattern, not a single-cycle exception.** The
  status line still says single-cycle, and the default is still re-derive: the
  fork is one tag behind, and the next re-derivation must replay five feature
  commits onto a tree where the fork's own `apikey`/`jwtHeaders` middlewares have
  to be re-added to `pkg/server/middleware/middlewares.go` (a chain of
  `if config.X != nil` blocks, not a `switch`) *after* D7 deleted
  `pkg/server/middleware/observability.go` and the dynamic `Observability` arms in
  `pkg/config/dynamic/middlewares.go`. That conflict surface is now *larger* than
  when D4 was first granted, which is the point SKILL.md makes about
  features-first, removals-last — and the reason a third in-place grant should be
  recorded with the cost stated.

---

## D5 — The test tooling is retargeted at the e2e suite, not deleted

- **Status:** Accepted, **amended by D8** (the two artifacts it names are deleted)
- **Date:** 2026-10-02
- **Landed as:** `e8a82fe2e` (Makefile + `test-unit.yaml` → `e2e.yaml`), with the
  codegen half in `f44075119`/`452eca551`/`dd778423b`/`071631c3c`.

### Context

After R1 there are no unit tests. `go test ./pkg/... ./cmd/...` prints `no test
files` for every package and **exits 0**. The `test-unit` Makefile target and
`.github/workflows/test-unit.yaml` therefore became green jobs over nothing, which
is indistinguishable from a passing gate in the UI and worse than no gate at all.

### Decision

Delete the unit-test target and its workflow, and move both names to the suite
that still executes the binary: `make test: e2e`, and
`git mv .github/workflows/test-unit.yaml .github/workflows/e2e.yaml` running
`go test -tags e2e -count=1 -v -timeout 120s ./tests/e2e/...`.

### Alternatives considered

- **Leave the jobs in place** — rejected: an always-green check trains reviewers
  to ignore it.
- **Delete the test tooling with no replacement** — rejected: then nothing in CI
  runs `task e2e`, and the only executing layer becomes optional.
- **Restore a handful of unit tests to give the job meaning** — rejected by D1.

### Consequences

- `-tags e2e` is now load-bearing in three places (Makefile, workflow, `go vet`).
  Without it the package is empty and everything passes: `verify-lite.sh` R8 FAILs
  on any `go test ./tests/...` that omits the tag.
- CI needs the toolchain the e2e harness expects, so the runner profile changed
  with the job name. The suite builds and launches the binary itself; it does not
  need Docker.
- `make validate-files` does not run the e2e suite, so a change can be
  lint-clean and still fail `task e2e`. Run both.

### Amended by D8 (2026-10-03)

Rulings E2 and E3 deleted both artifacts this decision retargeted: the `Makefile`
went in `fb100ef1a` and `.github/` (including the renamed `e2e.yaml`) went in
`39a576c2f`. The **command survived unchanged** — `task e2e` runs exactly
`go test -tags e2e -count=1 -v -timeout 120s ./tests/e2e/...`, the line `e8a82fe2e`
put into the workflow — and `1e118e38b` had already put it in `Taskfile.yml`, which
is why the retarget survived the tooling sweep rather than being re-decided.

What changed as a result:

- "Nothing in CI runs `task e2e`" is now true **by design**. There is no CI (E3),
  so the suite is run by the human or agent at the gate, and SKILL.md's Gate 1 is
  the only place that order exists. The rejected alternative "delete the test
  tooling with no replacement" was rejected because CI would stop running it; D8
  removed CI, so the risk moved onto the discipline of whoever reads Gate 1.
- `-tags e2e` is load-bearing in **two** places now (`Taskfile.yml` and `go vet
  -tags e2e ./tests/...`), not three. `verify-lite.sh` R8/R14 still FAIL on a
  `./tests/...` command that omits the tag.
- "`make validate-files` does not run the e2e suite" is now "`task go:lint` +
  `task go:check` + `go vet ./...` do not run it". Same warning, new names: a
  lint-clean tree can still fail `task e2e`, and nothing runs automatically.

---

## D6 — ACME conformance stays an out-of-band human record; the probe proves wiring only

- **Status:** Accepted
- **Date:** 2026-10-02
- **Related:** `scripts/verify-lite.sh --acme-probe`

### Context

Gate 3 requires the ACME provider to still work after R3/R4/R5 deleted most of
what it could have depended on. Restoring unit tests for it is barred by D1, and
no Go test can reach a real CA anyway. Meanwhile an automated check *can* prove
the wiring — that a router with `tls.certResolver` reaches the resolver and the
resolver attempts a directory fetch — without contacting anyone.

### Decision

Split the gate in two. The **probe** (`--acme-probe`) builds the binary, runs it
with a file-provider config whose `caServer` is `https://127.0.0.1:1/dir`
(loopback, closed) and asserts the log line carries both `providerName=probe.acme`
and `routerName=probe@file`. **Issuance** remains a human act: a real certificate
obtained against `acme-staging-v02` on or after the commit, recorded somewhere the
reviewer can see.

### Alternatives considered

- **Restore `pkg/provider/acme/*_test.go`** — rejected by D1, and it proves the
  wrong thing (mocked client, not the wiring through providers and the TLS manager).
- **Point the probe at `acme-staging-v02`** — rejected: CI would then depend on and
  rate-limit against a third party, and a green result would be a partial
  issuance, not a real one. Registration against a live CA is not a *test*.
- **Skip the live probe entirely** — rejected: the file-provider→resolver path is
  exactly what a provider removal can break, and `go build` cannot see it.

### Consequences

- **The probe is not Gate 3.** A PASS on `--acme-probe` says nothing about
  issuance, renewal, challenge solving, or the Firestore store. Gate 3 is only
  satisfied when the human record exists.
- **The outstanding record is dated.** As of `e50601a8e` no issuance has been
  recorded against the repaired tree, so Gate 3 is open. Do not report the tree as
  fully conforming on the strength of the probes. D7 makes it *more* important, not
  less: the access-log capability that used to print the ACME operator's
  diagnostics is gone, and the log fields the probe greps now come from
  `pkg/logs/fields.go` (R13).
- The probe needs a rule carrying a domain: `watchNewDomains` derives the request
  from `ParseDomains(route.Rule)`, so a `PathPrefix` router produces "No domain
  parsed in provider ACME" and the probe would pass vacuously. It uses
  `Host(`probe.example.invalid`)` for that reason.
- The probe needs an entrypoint port. An orphaned run holds it, and
  `bind: address already in use` is reported as a SKIP, never as a broken ACME.
- The log is ANSI-coloured by zerolog's console writer even without a TTY, so the
  probe greps a `sed`-stripped copy. See gotchas §2.

---

## D7 — Observability is deleted as a capability, and the core runtime is edited to accept it

- **Status:** Accepted — **supersedes D2**, and supersedes two ground rules within its scope
- **Date:** 2026-10-03
- **Rulings:** E1 (`pkg/observability/` goes as a directory *and* a capability) and
  E5 (`pkg/middlewares/{accesslog,metrics,observability}` go; Gate 2 re-baselined).
  Landed as `1833d9f65` `8d275089c` `f9a0f054a` `6ed2d4375` `c5f536c32` `6ea19a2f0`
  `6d745b657`, each capability commit followed by its own `go mod tidy`.

### Context

Under R1–R10 the instruction for `pkg/observability/{tracing,metrics}` was "**shrink,
do not delete**": keep the signature, blank the parameters, because deleting them
means editing the request path — which is precisely the reasoning D2 used to keep
SemConv alive. The result was a tree that carried ~4,500 lines of machinery
recording into nothing: `registerMetricClients()` returned `nil` while the gauges
and the SemConv recorder stayed live, `setupTracing()` returned `(nil, nil)`,
`pkg/middlewares/metrics` was a middleware that wrapped every handler to sample a
no-op meter, and the access log wrote fields no operator could configure because
its static option had no consumer. The owner was asked the capability question
directly, in the form D2 said could not be answered by inference, and answered:
**this tree is a reverse proxy, not a telemetry emitter.**

### Decision

Delete the umbrella and the four middlewares whose only job is emitting telemetry,
and **edit every call site** — the chain builder, the server wiring, the signal
handlers, the request logger, the aggregator — so each *loses a hook* rather than
gaining a no-op. Two ground rules are narrowed for this scope, and the narrowing is
the ruling rather than a side effect of it:

- "Keep **all** middleware implementations" now reads "keep every middleware that is
  not a telemetry emitter". E5 names exactly four: `metrics`, `accesslog`,
  `observability`, and `capture`, which exists only to measure status and duration
  for the access log. Nothing else in `pkg/middlewares/` is in scope — `apikey` and
  `jwtHeaders` are fork features and `ingressnginx/snippet` stays despite its size.
- "Do not refactor the core runtime" — these call-site edits are removals, not
  refactors. No behaviour other than the deleted capability changes, and Gate 1's
  `task e2e` is what proves that claim rather than the diff's size.

The same "do not refactor" rule later took a second, far narrower exception, under R5:
this build ships no plugin runtime, so `createPluginBuilder` is nil *by construction*,
and the guard that consumed it was edited (`5775af6ae`, message quoted by `4db3d816c`)
to reject a `plugin:` middleware with a message naming it rather than call
`reflect.IsNil` on the zero Value and drop every router. That edit fixes a panic, not
the capability, so *deleting* the arm is still the owner's open ruling: the R5 probe
WARNs on a guarded arm and FAILs only if the short-circuit regresses.

### Where the non-telemetry logging helpers land

`pkg/observability/logs/{fields,log,oxy}.go` are zerolog plumbing that never was
telemetry. `6ea19a2f0` moves them to `pkg/logs/`. **Not `pkg/log`** — upstream's
`56f7515ec` ("New logger for the Traefik logs", 2022-11-22) deleted `pkg/log`, which
was the deprecated logrus global shim, and created `pkg/logs` as its replacement. So
`pkg/logs` is the name upstream chose for exactly this content; the fork had already
deleted that package's *adapter* files (`aws.go`, `datadog.go`, `logrus.go`, …) in
`01cc6b063`, which is why the move recreates three files rather than a directory
copy. `pkg/observability/types/logs.go`'s surviving log-format option landed in
`pkg/config/static/logs.go` (`6d745b657`): the format is a configuration concern, not
telemetry.

### Alternatives considered

- **Shrink, do not delete (the pre-D7 plan)** — rejected by the owner. It kept
  ~4,500 lines that record nowhere and it weakened every probe: a stub returning
  `nil` satisfies "still compiles" without satisfying "still works".
- **Keep the access log, delete only metrics** — rejected by E5. The access log is a
  per-request log line this tree cannot configure or rotate (SIGUSR1 rotation was the
  only reason `pkg/server` listened for signals at all).
- **`//go:build lite` around the capability** — rejected by the ground rules; a
  guarded file is still in the tree and still compiled by another tag.
- **Delete `GetTracingInformation()` from the middleware contract** — *not* taken.
  It is defined on 30 middleware types and called by nothing now that the tracer is
  gone, and removing it edits every file in the protected set. Reported as `info` by
  `verify-lite.sh`, never gated. If a future pass wants it gone, that is a new
  ruling, and it is not evidence that tracing survived.

### Consequences

- 4,532 line-deletions across five capability commits (`947` + `49` + `347` for
  tracing and OTLP logs, `1,341` for metrics, `1,848` for the access log), each with
  **its own** adjacent tidy commit. One tidy at the end would have mixed four
  unrelated module changes into one commit and made the drift unattributable.
- Gate 2's count moves from 36 middleware directories to 32 (43 packages), and the
  dependency-closure figure — 1,977 packages, down from 2,040 — is the number to
  compare across trees, not the line count.
- `dynamic.ForwardAuth.HeaderField` is deleted with `ClientUsername`, which is
  user-visible: `forwardAuth.headerField` in an existing config is now an unknown
  key. Basic and digest auth keep their own `headerField` because it also names the
  header they set for the backend.
- `checkNewVersion()` used to log "It also collects usage data during this process."
  while `pkg/collector` was deleted — D7 made a truthful sentence false. `4bbf894fe`
  reworded the notice to say this build has no collector and reports no usage
  statistics; closed.
- Nothing imports `go.opentelemetry.io` directly (0 references in `pkg`/`cmd`), yet 44
  packages under that domain stay linked through Firestore's transport. R12's probe
  names exporters/OTLP/bridges only, because asserting the API packages are absent
  would be a lie the gate would enforce.
- `pkg/logs/fields.go`'s 10 keys are now the entire log contract. R13 fails on a key
  nobody emits, and Gate 3's probe greps the *values* in real output — the one place
  a deleted access log cannot hide.

---

## D8 — Upstream tooling and prose are deleted; `task` is the only entry point

- **Status:** Accepted
- **Date:** 2026-10-03
- **Rulings:** E2 (root `Makefile` deleted, `Taskfile.yml` sole), E3 (all of
  `.github/` deleted), E4 (all ten root files deleted, `LICENSE.md` included), E6
  (release machinery deleted), and the answer to what used to be the open
  `docs/`/`webui/`/`CHANGELOG.md` ruling. Landed as `bcdfbf47d` `505c784a3`
  `d644eeecf` `39a576c2f` `fb100ef1a`, then the dangling-reference sweep
  `9bf80abff` `ac79a6d36` `e50601a8e`.

### Context

The tree had two runners (`Makefile` and `Taskfile.yml`) and a CI directory that was
already lying: `.github/workflows/test-unit.yaml` had become `e2e.yaml` in D5, and
the remaining workflows called `make` targets that had been deleted one by one
through R8. `docs/` was 48,737 lines describing providers, the dashboard and the
metrics backends this tree removed; `webui/` 24,274 lines with no Go importer and no
build target. All of it is *reachable* from an upstream tag by re-derivation and none
of it is compiled, so no gate could see the problem except a path-absence rule.

### Decision

Delete the whole upstream tooling and prose layer. `task` is the only entry point,
`AGENTS.md` is the only instruction prose, `contrib/systemd/` stays because the
binary still speaks systemd, and there is **no CI** — the local gate in SKILL.md
(Gate 1, seven commands) is the gate.

### Evidence that deletion is not a `rm`: the dangling-reference sweep

Every one of these was found *after* the deletes, by reading what survived rather
than by compiling:

| Reference | Where it survived | Closed by |
|---|---|---|
| 131 lines of `exclude-rules` naming `pkg/tracing`, `pkg/observability`, `pkg/api`, the Kubernetes providers, `testify` and every deleted `*_test.go`; an `importas` table for `k8s.io/*` | `.golangci.yml` | `ac79a6d36` |
| A code comment instructing the reader to run a deleted script | `Taskfile.yml`'s `go:check` docstring | `e50601a8e` |
| Two comments describing removed subsystems | `pkg/` | `9bf80abff` |
| A build/test section documenting `make` targets and a CI that no longer exists | `AGENTS.md` | `60bae5c28`, then again for this pass |
| `prometheus.yml`-shaped dashboards for a deleted capability | `contrib/grafana/` | **left open** as a WARN |

The lint sweep is the one that could have gone wrong silently, and it is why the
entry records a *method*: run `golangci-lint run` before and after and compare
`(linter, text, basename, line, column)` tuples. On this tree both runs reported the
same **332** pre-existing issues (281 of them `exhaustruct_v5`, a linter newer than
this configuration), so the sweep was proven inert rather than assumed to be.

### Alternatives considered

- **Keep `.github/` and repoint it at `task e2e`** — rejected by E3. Every remaining
  workflow called deleted targets (`generate-webui`, `crossbinary-*`,
  `build-docs`, goreleaser templates), so keeping CI meant *re-authoring* it: a
  feature, not a removal. With no runners configured for this fork, a green badge
  over nothing is the exact failure mode D5 was written to prevent.
- **Keep `README.md` and `LICENSE.md`** — rejected by E4. The README describes the API,
  the dashboard, the plugin runtimes and the Kubernetes providers. Recording the
  consequence plainly: **the tree no longer carries a licence file**, which is the
  owner's determination for a fork that does not distribute patches upstream; it is
  not an oversight to "fix" by restoring one.
- **Rewrite `docs/` to match the lite tree** — rejected: 48,737 lines describing
  features that no longer exist. Rewriting is authoring.
- **Keep `Makefile` as a shim over `task`** — rejected by E2: two runners means two
  places for a target to be stale, and R8's whole lesson is that a stale target
  exits 0.

### Consequences

- Tracked content goes from **802 files / 18.82 MiB** to **239 files / 1.55 MiB**. The
  old 17.0 MiB-of-stale-prose figure in the open-rulings table became this ruling.
- `verify-lite.sh` R11 is 17 path-absence probes plus a root-`*.md` census, and R14
  checks that every `task` name in `AGENTS.md` resolves. Each absence probe is paired
  with a presence probe (R8/R14), because grepping a deleted file exits 0 and prints
  nothing.
- There is no automatic quality gate. `task go:lint` runs `--new-from-rev`, so a
  formatting or lint regression in a file no one touches again never surfaces; two
  gofmt commits (`13e1682b8`, `86094cf7d`) were needed precisely because of this.
- Nothing regenerates `zz_generated.deepcopy.go` (12,995 lines excluded from the size
  census). A new field on a dynamic type needs its `DeepCopyInto` arm extended by
  hand and no check will notice the omission.
- `contrib/grafana/*.json` is the one known member of the residue class with no rule
  to own it: WARN, not FAIL, by design.

---

## Open rulings — ask, do not assume

These are reachable code whose loss is a capability decision. None of them is in the
rule order; each needs the owner's answer first, and the answer changes an *edit*,
not a `rm`. Two of the five rows that used to be here are now rulings: D7 answered
SemConv/metrics, D8 answered `docs/`/`webui/`/`CHANGELOG.md`, and the
`metrics.prometheus` residue was closed by `f9a0f054a` deleting the emitter and the
option in one commit.

| Ruling | Stakes | What "no answer" means today |
|---|---|---|
| **ACME DNS-01** (formerly C2) | Reproduce it with **the script's own predicate** — Gate 4 prints this on every default-mode run (`--fast` skips it), so quote the grep rather than the memory: `go list -deps ./cmd/traefik \| grep -cE 'lego/v[0-9]+/providers/dns\|aws-sdk-go\|google\.golang\.org/api\|AlibabaCloud\|azure\|cloudflare\|akamai\|fastly\|gandi\|linode\|ovh\|hcloud\|dnspod\|tencentcloud\|gophercloud\|ns1/\|selectel\|transip\|designate\|digitalocean\|dnsimple'` → **562 of 1,977 packages (28%)**. Component counts under that predicate: `providers/dns` 393, `aws-sdk-go` 61, `azure` 36, `google.golang.org/api` 19, `gophercloud` 15, `ns1/` 11, `tencentcloud` 8, `selectel` 8, `transip` 7, `akamai` 6, and a long tail of 4 or fewer. (The components sum to more than 562 because a package can match two alternatives.) Not all of it is DNS-01-**only** (`google.golang.org/api` is also Firestore's transport), and an earlier version of this row quoted 42% off a grep for lego's **v4** module path when Traefik pins **v5** — the stale grep matched nothing and the claim could not be reproduced. In exchange: wildcard certs. HTTP-01 and TLS-ALPN-01 are unaffected. It is also the **only** route to dropping `testify`, which reaches the binary through `providers/dns/edgedns` → the Akamai SDK → `testify/mock` | DNS-01 stays; `testify` stays in the closure (3 packages) after `go mod tidy`, under the `// indirect` comment |
| **Firestore ACME store** (formerly C1) | Multi-node certificate persistence, and the fork's biggest external dependency (`firebase.google.com/go/firestore`). The ground rule demands at least one backend store besides local, so answering "remove" means naming a replacement. Since D7 this row carries a second stake nobody noticed before: **it is the only reason 44 `go.opentelemetry.io/*` packages are still linked** (`firestore.go` → firebase → `cloud.google.com/go/storage` → 36 of them under `…/otel*`), so "remove the store" is also the cheapest route to a genuinely OTel-free binary. `verify-lite.sh` prints the figure on every default-mode run so nobody mistakes the remaining `otel` links for the deleted exporters | `pkg/provider/acme/firestore.go` stays, unprotected by any test since D1 |
| **`pkg/provider/constraints`** (formerly C3) | Provably unwired — it is the only package R2's probe still reports — but named in the goal file's keep-list | Kept; `verify-lite.sh` R2 whitelists exactly this one line |
| **`GetTracingInformation() (string, string)`** | Defined on **30** middleware types, called by nothing since D7 deleted the only reader. Removing it means editing every middleware in the *protected* set, which is exactly the shape D7 says needs an owner answer rather than an inference from "it is dead code" | Scaffolding stays. `verify-lite.sh` reports it as `info`, never gated |
| **`contrib/`** | `contrib/grafana/{traefik,traefik-kubernetes}.json` are Prometheus dashboards for a capability D7 deleted, referenced by no Go or config file. `contrib/systemd/traefik.service` is **not** residue — `sd_notify` and socket activation still live in `cmd/traefik` and `pkg/server` | Grafana dashboards tracked and stale; `verify-lite.sh` R11 WARNs, which is the designed channel for an open ruling |
