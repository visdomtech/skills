# Gotchas

Facts that are not discoverable by reading one file, and probes that lie. Load
before Phase 3 and again before trusting any gate result.

Anything here that carries a number or a line was measured, not recalled, and the
measurement is from a specific tree: `dev` at `e50601a8e` unless another commit is
named. When a figure here and a figure you measure disagree, yours is correct and
this file is the stale one. Line numbers rot faster than symbols, so prefer
grepping the symbol.

Two habits this file exists to enforce:

- **Quote the predicate with the number.** `68,527` is not "the size of upstream's
  `pkg cmd`". It is the size of `pkg cmd` under
  `find pkg cmd -name '*.go' ! -name '*_test.go' ! -name 'zz_generated*' ! -path '*/generated/*'`.
  One tree, one tag, three honest answers: 86,949 (all non-test), 81,522 (drop
  `zz_generated*`), 68,527 (also drop `*/generated/*`). A figure pasted without its
  exclusion set cannot be re-derived, and the first agent who re-derives it will
  conclude the document is lying.
- **A closure count is platform-gated.** `go list -deps ./cmd/traefik` resolves
  build-constrained files, so its count differs by GOOS/GOARCH. Every closure
  figure in this skill was measured on darwin/arm64 with go1.27.0. Re-measure on
  the CI platform before writing a new number into the skill, and say which
  platform you measured on when you do.

---

## 1. Packages that must be shrunk, not deleted

Each row is a package where the *type surface* is live even though the
*implementation* is gone, or where reachability protects a body a size argument
would delete.

| Package | Why it survives | Surface to keep |
|---|---|---|
| `pkg/plugins/` | `plugins.Constructor` names the middleware ctor type in `pkg/server/middleware/plugins.go`; `*plugins.Builder` is the return type of `cmd/traefik/plugins.go`; `dynamic.HTTPMiddleware.Plugin` (`pkg/config/dynamic/middlewares.go:53`) still marshals plugin config | `types.go` **only** — measured: `ls pkg/plugins` prints exactly that. `type Builder struct{}` is an empty stand-in *in that same file*; there is no separate stub to delete |
| `pkg/provider/configuration.go` | `Normalize` is live twice: registered as the `normalize` template func in `pkg/provider/file/file.go:132` and called by `pkg/provider/traefik/internal.go:191` | whole file — it is a helper set, not a provider |
| `pkg/middlewares/ingressnginx/snippet/` | 2,185 non-test lines (parent `ingressnginx` = 2,745), in the binary's dependency closure. Reachable ⇒ keep | — |
| `pkg/proxy/fast/` | 1,348 non-test lines, reachable ⇒ keep. `2,947` was its pre-R1 count *including* the four test files R1 deletes | — |

Ruling **D7** deleted two rows that used to lead this table — `pkg/observability/
tracing/` (9 importing files, 23 references) and `pkg/observability/metrics/` (7
importers, 51 `metrics.Counter`). They are not here because the *callers* went
with them: the protected middlewares kept their behaviour and lost the telemetry
emitter. **R11/D8** deleted a third, `internal/release/`, whose only justification
was `.github/workflows/release.yaml` — a workflow E3 deleted. If you find yourself
adding a row here for a package "because something imports it", check whether that
something is itself residue.

The signature-preservation pattern that the two observability rows used to
illustrate survives in exactly one place, and it is no longer a good example:

```go
// cmd/traefik/plugins.go — the whole file.
func createPluginBuilder(_ *static.Configuration) (*plugins.Builder, error) {
	return nil, nil
}
```

`createPluginBuilder` now has **zero callers**: `cmd/traefik/traefik.go:237` passes
a literal `nil` for the `pluginBuilder` positional argument of
`server.NewRouterFactory`. So the body was gutted and the signature kept, and then
even the caller went — leaving a function whose only purpose is to compile.
Deleting it is a one-file edit; the reason it is not deleted by a rule is that the
Plugin middleware arm is an open ruling.

And the claim that used to sit here — "the nil-return half of that pattern has to
be *guarded* where it is consumed, and it is" — was **false**: the guard was itself
the bug, because `reflect.ValueOf(nilInterface).IsNil()` panics on the zero Value.
§5's plugin item has the reproduction; `5775af6ae`/`4db3d816c` fixed it by
short-circuiting the nil before the reflect call and rejecting the middleware by
name, so the arm is now inert-and-rejecting rather than panicking.

---

## 2. Probes that lie

| Probe | What it actually measures | Correct form |
|---|---|---|
| `grep -r X pkg/observability` | **nothing, and exit 0.** On a tree where the directory was deleted, an absence probe on the deleted path is satisfied by the deletion itself. Every path-absence rule needs a companion probe on a *surviving reader*, or it passes an untouched upstream tree too | `hasnt` the path **and** `grep` a surviving consumer of the capability |
| `ls pkg/middlewares \| wc -l` | 37 — the 32 subdirectories plus the five top-level `.go` files. It drifts on *file additions*, not capability loss | `find pkg/middlewares -maxdepth 1 -type d \| tail -n +2 \| wc -l` → 32; `go list ./pkg/middlewares/... \| wc -l` → 43 packages |
| `ls pkg/provider/` | lists `configuration.go`, `merge.go`, `provider.go` as if they were providers | `ls -d pkg/provider/*/` → acme aggregator constraints file rest traefik |
| `comm -23 A B` | garbage if either input is unsorted — with an unsorted second input it returns the **entire** package list instead of the difference | pipe both through `sort -u` |
| `go build ./cmd/traefik` | production code only. Misses every `_test.go`, which is how a `pkg/api` import in nine integration tests survived the API removal and only surfaced at `go mod tidy` | `go vet ./...` **and** `go mod tidy` |
| `go test ./...` after R1 | exits **0** while running nothing (`no test files` for every package). A green job over an empty suite is an absent gate | retarget at `task e2e`, or delete the job |
| `go vet ./...` | covers 38,782 non-test lines in `pkg`+`cmd` (35,618 once the 3,164 `zz_generated*` lines are excluded). Upstream's same-tag figure is 86,949. Worth running; state which number it gates | pair it with `go vet -tags e2e ./tests/...` (508 lines) |
| `go vet` without `-tags e2e` | **vacuous for e2e** — every file under `tests/e2e/` carries `//go:build e2e`, so the tool sees an empty package. Same trap in CI: a `go test ./tests/...` step **without** `-tags e2e` is green and compiles nothing | always pass `-tags e2e` for `./tests/...`; `verify-lite.sh` R8 fails on the untagged form |
| `grep -c '^replace' go.mod` → 2 | one bare `replace` line plus a 2-mapping `replace ( … )` block = 3 mappings | `grep -c '=>' go.mod` → 3 |
| `ls -lh traefik` | a stale artifact from before the removal satisfies "the binary exists". This very checkout has an ignored `/traefik` and a `/dist` sitting next to it right now | build into a fresh `mktemp -d`, or check the release stamp equals `git rev-parse HEAD` |
| "middleware present because `middlewares.go` imports it" | the naive builder-import probe gives **10 false negatives** — chain builders reach middlewares through `alice`, not through a literal import in one file | `comm -23 <(go list ./pkg/middlewares/... \| sort -u) <(go list -deps ./cmd/traefik \| sort -u)` → empty |
| `grep 'providerName=probe.acme' traefik.log` | **zero matches on a line that contains it.** With no TTY Traefik still logs through zerolog's console writer, which emits `\x1b[36mproviderName=\x1b[0mprobe.acme` — the escape sits between the key and the value, so any `key=value` grep fails | strip first: `sed -e 's/\x1b\[[0-9;]*m//g' log > clean.log` then grep the copy. Matches on the message *text* still work, because the escapes wrap the whole message |
| `grep -E '^target:' Makefile` as "the workflow runs a target that exists" | `make multi-arch-image-experimental-${GITHUB_REF##*/}` is satisfied by the **pattern rule** `multi-arch-image-%:`. A naive exact-name probe reports a false FAIL | generalises to any runner: strip trailing hyphen-separated segments and test each against `^prefix-%:`. The Makefile itself is gone (R11), so `matches_make` is gone with it — the lesson is the pattern, not the helper |
| Deleting a workflow step, then trusting the diff | removing the last substantive step of a job leaves a job that checks out, sets up Go, restores caches, saves nothing and **passes** | when a tooling tree is deleted, delete whole jobs; when a runner target is trimmed, check the survivor does *real work* on files that still exist |
| A module-versioned grep (`lego/v4/…`) | returns **0** and reads as "DNS-01 is not in the closure". Traefik v3 pins lego **v5**: `github.com/go-acme/lego/v5/providers/dns` is 393 packages. A major-version suffix is part of the import path, so a stale one is a silent empty result, not a miss | grep the tail of the path (`providers/dns`), or read the requirement: `grep go-acme/lego go.mod` |
| `du`/`du -k` totals for "how big is this directory" | block-rounds every file up to the filesystem's block size, so a tree of many small files inflates: `docs webui CHANGELOG.md` measured 21.6 MB by `du` and 17.0 MiB of an 18.8 MiB tracked tree by bytes — i.e. 91%, not "18 of 21.6" | sum real bytes: `git ls-files … \| xargs stat -f%z \| awk '{s+=$1} END{print s}'` (Linux: `stat -c%s`) |
| `find … -name '*.go' \| xargs wc -l \| tail -1` | **reports the last batch only.** `xargs` splits at the argument limit, each batch gets its own `total`, and `tail -1` silently drops everything before the final one. Measured artifact in this file's own history: the access log's "957 lines" vs a batched 1,057 | `find … -print0 \| xargs -0 cat \| wc -l` — one stream, one number |
| `cd $t && count` inside `$( … )` | the `cd` scopes to what the command substitution wraps, not to the rest of the line. `echo $(cd /tmp && pwd) && ls` lists the *original* directory | put every command that depends on the `cd` **inside** the same `$( … )`, as the script's Gate 4 does: `up=$(cd "$t" && count_lines)` |
| A `FAIL` from the checker itself | `verify-lite.sh --full` reported `FAIL go vet ./...` twice for a session because its own helper deleted the temp dir between the build and the vet, so the redirect target did not exist and vet **never ran**. A rule FAIL means the check executed and disagreed; an infrastructure error looks identical in the summary | read the FAIL's body before acting: `No such file or directory` / `command not found` / empty output means the probe broke. Fix the probe, re-run, and quote the new number |
| A claim copied from a commit message | `chore: … (lite R6)` said the `pkg/types` dependency was `ptypes.Duration`. `ptypes` is `github.com/traefik/paerser/types`, and upstream's `pkg/types` never had a duration file at all. Commit messages are prose written under diff pressure | re-derive from `go list -deps -json` or a symbol grep. Several paragraphs of this skill were corrected that way, not by reading the map |

---

## 3. Deletion-order traps

- **Some of R1's *keepers* are fork code.** Upstream has zero files under
  `tests/e2e/` and no `Taskfile.yml`; `tests/e2e/harness` (371 lines),
  `tests/e2e/visdom` (137) and go-task's `e2e`/`go:release` recipes (`Taskfile.yml`,
  68 lines) all arrive with "fix: local e2e test"
  (`1e118e38b`). Upstream's own e2e layer is `integration/` (354 files, Docker +
  Tailscale), which R1 deletes. Skip that cherry-pick on a re-derivation and every
  deletion rule still passes while `task e2e` — the only check that runs the
  binary — does not exist. `verify-lite.sh` R1 now fails on either path missing.
- **Grep for the path in every file type, not only Go imports.** `pkg/provider/file/fixtures/toml/dir01_file03.toml`
  hard-codes `certFile = "integration/fixtures/https/snitest1.com.cert"`. Deleting
  `integration/` while keeping that fixture leaves a config fixture pointing at
  certificates that no longer exist. R1 deletes `pkg/provider/file/fixtures` and
  the integration suite together, which is the only reason it is safe.
- **`go mod tidy` only resolves on a tree that type-checks**, and it goes stale on
  every capability, not once at the end. Run it after each removal that changes
  the import graph — the tidy for a deleted backend and the tidy for the config
  option that named it are usually the same commit's job. It is also the cheapest
  completeness proof: a half-removed import makes it fail.
- **Two modules, not one.** `pkg/config/dynamic/ext/` is its own module
  (`github.com/traefik/traefik/dynamic/ext`, replaced locally in the root
  `go.mod`), imported by `pkg/config/dynamic/http_config.go`. Root `go mod tidy`
  does not tidy it. `task go:check` runs the diff check **twice** for that reason;
  a single pass is how drift hid for an iteration.
- **A dead file in a live package is worse than a live package.** `pkg/types` is
  unavoidable — **15 packages** import it (25 files) for `Domain`,
  `FileOrContent`, `HostResolverConfig`, `HTTPCodeRange` and the TLS option types,
  which is why R6 could not delete it — and `pkg/types/k8sdetector.go`, 70 lines,
  dragged 258 of the 259 `k8s.io/*` packages into the binary's dependency closure.
  Deleting `pkg/provider/kubernetes/` changed nothing there. Probe the *closure*,
  then ask which file imports it: `go mod why -m k8s.io/client-go` names `pkg/types`
  in one line.
- **The map called `k8sdetector.go` uncalled, then it had two callers, then it had
  zero.** Upstream's OTLP resource builders passed `resource.WithDetectors(
  ttypes.K8sAttributesDetector{})` from `pkg/observability/types/tracing.go` and
  `pkg/observability/types/logs.go`, which made R6 a capability decision (deleting
  the file drops in-cluster `k8s.pod.name` / `k8s.pod.uid` / `k8s.namespace.name`
  attributes) rather than a dead-code edit. D7 deleted both registrations
  (`c5f536c32`, `6d745b657`), so the file became genuinely dead and its deletion
  stopped being a ruling. The lesson is not which of those was true — it is
  **check callers before writing "zero callers" anywhere**, because the answer
  moves when the capability around it does.
- **`k8s.io/utils/ptr` outlives `pkg/provider/kubernetes/`.** Two surviving
  middlewares imported it (`pkg/middlewares/headers/secure.go`,
  `pkg/middlewares/customerrors/custom_errors.go`). After `k8sdetector.go` goes,
  that single package is all that remains — inline those two `ptr.Deref` call sites
  to reach 0. `k8s.io/` in the closure is 0 at `e50601a8e` and there is no `k8s.io`
  requirement left in `go.mod`. Inlining is permitted here only because the import
  is what is being removed, not the behaviour.
- **testify is in the production closure** (3 packages), via lego's DNS-01
  registry: `providers/dns` → `providers/dns/edgedns` → the Akamai SDK's
  `pkg/dns` → `testify/mock` → `testify/assert`. There is no `akamaidns` package.
  `go mod tidy` **keeps** it — after the tidy it merely moves to the `// indirect`
  comment block. Do not add a tidy-will-remove-it assumption; the only route to
  dropping testify is dropping DNS-01 (open ruling).
- **Re-read the imperatives, not only the numbers.** After deleting a provider,
  "regenerate the CRD clientset" (`make generate-crd` → `script/code-gen.sh`) is
  an instruction to run a tool whose input no longer exists. `generate.go` with
  its `//go:generate go run ./internal/` is the same trap in Go form: `go
  generate ./...` fails on a package with no `main`. Commands rot faster than
  figures — `verify-lite.sh` R8 now probes the *surviving tooling*, and R11 probes
  the deleted tree's absence.
- **A runner target that succeeds over deleted input is worse than one that
  fails.** `make generate-crd` with no `pkg/provider/kubernetes/` returned 0. So
  does `go test ./pkg/...` with no tests. Probe the definitions and delete the
  target; do not wait for a red build. The surviving runner is `Taskfile.yml` and
  the same test applies to it: each of its six tasks (`dist`, `go:release`,
  `go:fmt`, `go:lint`, `go:check`, `e2e`) must do real work on paths that exist.
- **`.golangci.yml` rules are code that reads paths.** It survived R11, but 131 of
  its lines excluded directories the removals had deleted — `ac79a6d36` cut them,
  taking the file from 355 lines to 224. A linter configured to ignore `docs/`,
  `webui/` and `pkg/observability/` is not broken, it is **inert**, which is why
  only a path-resolution probe finds it: the config is valid either way and the
  lint run is identical. R8's dangling-`path:` grep is that probe.
- **`grep -v` ends a `&&` chain when it filters everything.** `grep -r X . | grep -v Y && something`
  skips `something` with exit 1 when nothing survived the filter. Pipe into
  `wc -l` (always exit 0) or compare to a variable instead. Several R7/R13 probes
  would silently stop reporting if written the other way.
- **macOS has no `timeout`, and no GNU `cat -A`.** `timeout 300 make e2e` is
  `command not found` — this file re-hit that trap while reproducing a bug in
  October 2026. Use the runner's own timeout, or run in the background and
  `kill "$pid"` after a `sleep`. `cat -A` for inspecting trailing whitespace is
  `cat -v`+`sed` at best — `awk '{print length" | "$0}'` answers the question
  (commit-message line length) that prompted it.
- **A killed-by-`pkill -f` process needs a pattern in its command line.** Traefik
  launched as `./traefik --configFile=/tmp/x/config.yml` does **not** match
  `pkill -f /tmp/x/traefik`. Orphaned probe binaries then hold the entrypoint
  port and the next run reports `bind: address already in use`, which reads like
  a broken ACME wiring. Capture `$!` and `kill "$pid"` (as the script does), and
  treat the bind error as a SKIP, never a FAIL.
- **Never `git stash` in a shared worktree.** If you must stash, use a unique
  tag and restore with `git stash apply` on that entry, not `pop`.

---

## 4. Rejected alternatives — do not re-argue these

| Idea | Why it was rejected |
|---|---|
| Delete `pkg/middlewares/ingressnginx/snippet` because it is the biggest single block left | It is reachable and the keep-list says *all* middlewares. Size is never a reason |
| Add a `//go:build lite` tag instead of removing | The goal is hard removal. A tag keeps the code, the deps and the maintenance |
| Delete `pkg/observability/tracing/` outright, "9 protected middleware files call it" | The rejection this replaced was correct at the time and is now superseded: D7 deleted the *call sites*, so the package had no reason to survive. Restoring the shrink-not-delete shape for tracing would re-add a capability under cover of a cleanup |
| Keep a no-op metrics registry so the middleware contract still compiles | That is D2's answer, and it produced ~4,500 lines recording into a global no-op meter. E1 ruled the capability out; a no-op is not a capability, it is scaffolding |
| Remove `GetTracingInformation` from the middleware interface as part of D7 | It is 30 definitions and 0 call sites, so it is provably inert — and deleting it edits 30 files across the *protected* middleware set, which is a tree-wide refactor the removal rule does not authorize. R12 reports it as info, not FAIL, on purpose: gating it would teach agents to leave the call sites in |
| Keep `pkg/api` as a stub for the dashboard | The dashboard needs `webui/static`, which is out of scope; a stub API with no consumer is dead code with a route |
| Reuse upstream's `integration/` suite as the e2e layer | It requires Docker + Tailscale and is fragile on macOS. `tests/e2e/` builds and launches the binary itself |
| Merge upstream into the fork on the next release | The fork has one removal commit touching 1,292 files. Re-derive from the tag and re-run the rules; treat the removal commit as an output, not a patch |
| Meet the line-count target by deleting whichever packages are largest | 35,618 lines against a ≤45,684 target is met, but the target can be met by deleting protected code. R10 exists to catch that; prefer the dependency-closure metric (`go list -deps ./cmd/traefik \| wc -l` → 1,977) over the line count |
| Keep `Makefile` next to `Taskfile.yml` because other people's muscle memory | Two runners means two sources of truth and a stale one. E2 ruled the Makefile out; R14 asserts one runner and that every `task <name>` AGENTS.md documents resolves |
| Keep `LICENSE.md` "for legal safety" while deleting the other nine root files | The licence text is not the licence grant; AGPL-3.0 obligations attach to the distributed binary regardless of whether the file is in this checkout, and the fork is not redistributing upstream. E4 ruled it out. Do not re-litigate this in a removal commit — it is the owner's call and it has been taken |
| Leave `ruleSyntax: v2` falling through to the v3 parser with a warning | It is a silent behaviour change for a documented option, and the fallthrough is invisible in the diff. Ruled: remove v2 and reject the option loudly |
| Re-derive onto the newest upstream tag instead of repairing the current tree | Proposed and declined by the owner: repair `dev` in place. Re-derivation remains the default for the *next* tag; it was not the task here |

---

## 5. Behaviour that changed silently — status per item

The class worth internalising: **a removed capability whose config surface
survives is invisible to the operator who is still configuring it.** paerser does
not reject unknown keys. Measured at `e50601a8e`: a static config carrying
`accessLog: {format: json}` and a dynamic config carrying
`forwardAuth.headerField` both boot the binary **clean** — no error, no warning,
no log line. Both options name code that no longer exists (`6ed2d4375` deleted the
access log; the same commit deleted `dynamic.ForwardAuth.HeaderField` and its
reader). "Fail loudly at startup" is therefore never automatic: it is an explicit
edit at each boundary, and R7/R5 probe for it.

- **v2 rule syntax — fixed, and now probed.** `matcher_v2.go` is gone from both
  muxers (`find pkg -name matcher_v2.go` → 0; `pkg/muxer` measures 1,111
  non-test lines, down from the 1,591 it carried with the two 480-line matchers),
  and both places that used to *fall through* now reject: `core.defaultRuleSyntax:
  v2` fails startup with exit 1 (`pkg/config/static/static_config.go`), and a
  router with `ruleSyntax: v2` is refused at `AddRoute` in the HTTP parser and the
  TCP muxer, so it never matches traffic. The unknown-syntax fallback to v3 is
  deliberately untouched for `""` and `"default"` — that is upstream's shape, not a
  loophole. `verify-lite.sh` C-v2 checks both halves.
- **SemConv / OTel metrics — ruled out by D7, not left no-op.** The registry, the
  five backend encoders and the option struct are deleted; `metrics.Registry` /
  `SemConvMetricsRegistry` have **0** references in `pkg cmd` now, which is what
  killed the "go-kit's `NewMultiRegistry` stays with zero backends" item that used
  to sit in this list. But **44 `go.opentelemetry.io/*` packages are still linked**
  (36 under `…/otel*`), reached from `pkg/provider/acme/firestore.go` →
  `firebase.google.com/go/firestore` → `cloud.google.com/go/storage`. That subtree
  is ruling C1's stake, not a missed removal — so R12 asserts only exporters,
  OTLP payloads and the log/trace bridges (all 0), never the API packages. A green
  R12 does **not** mean "OTel is gone".
- **A `plugin` middleware in dynamic config *used to* take down every router in
  the process.** Reproduced at `e50601a8e`: `config.Plugin != nil` was checked
  before the guard, so `pkg/server/middleware/middlewares.go:430` evaluated
  `reflect.ValueOf(b.pluginBuilder).IsNil()` on the nil interface that
  `cmd/traefik/traefik.go:237` passes, which panicked with `reflect: call of
  reflect.Value.IsNil on zero Value`. `pkg/safe.GoWithRecover` caught it, the
  panic landed mid-`BuildHandlers`, and the entrypoint kept serving the default
  "no route matched" handler. Control: one router, no plugin middleware → the
  backend is reached. Same config, one added plugin middleware → that router *and*
  every unrelated router returned 404, with two ERROR lines as the only signal.
  `5775af6ae`/`4db3d816c` fixed it: the guard now short-circuits on
  `b.pluginBuilder == nil ||` before the reflect call and rejects the middleware
  with a message naming it, so one `plugin:` middleware fails one router, not the
  generation. What is left is the *deletion* ruling — delete the arm and the
  `Plugin` config field, or ship a real builder. The R5 probe used to call the nil
  builder "reflect-guarded" (exactly backwards); it now WARNs while the inert arm
  is present and **FAILs if the short-circuit goes missing** — which is precisely
  the regression this bullet describes, and the reason the probe reads the guard.
- **`api.insecure: true` on a lite build — fixed.** It used to produce the routers,
  then die in `InternalHandlers.get` with `"api is not enabled"`: a *rejected
  dynamic configuration* instead of a clear startup message. The dashboard config
  surface went with it (R5, `ff231eb4a`), and `/api/providers` is still served
  because the REST provider is the point of the fork.
- **`metrics.prometheus: {}` — fixed, and it is the template.** `prometheus-
  Configuration()` emitted a `PathPrefix(\`/metrics\`)` router pointing at
  `prometheus@internal` while `managerfactory.go` passed nil in the metrics
  position, so the option produced a rejected dynamic configuration. `f9a0f054a`
  deleted the router **and** the static option in one commit. That is what closing
  this class looks like: the config surface goes with the code that read it.
- **`dynamic.ForwardAuth.HeaderField` — deleted, silently.** Unlike the two rows
  above this one has no surviving surface to reject: the field is gone from the
  struct (`pkg/config/dynamic/middlewares.go`), so a config that sets
  `headerField` under `forwardAuth` is an *unknown key* and paerser drops it. `BasicAuth`
  and `DigestAuth` still have and use their own `HeaderField`
  (`auth/basic_auth.go:57`, `auth/digest_auth.go:40`), so the option is not gone
  from the product — it is gone from one middleware. Any future lite note that
  says "`headerField` still works, it's a ForwardAuth-only change" is arguing from
  the wrong struct.
- **Agent-facing prose is a contract — and it *used to* lie.**
  `.claude/skills/review/SKILL.md` is upstream-owned and survives R11 (only
  `.claude/skills/release` was deleted). It told a reviewer that every new
  `pkg/config/dynamic` field must be mirrored in
  `pkg/provider/kubernetes/crd/traefikio/v1alpha1` and wired through
  `crd/kubernetes.go` (both deleted by R3/R6), to flag CRD schemas under
  `traefik.io/v1alpha1` as a breaking surface, to consult `integration/fixtures/`
  (deleted by R1), and to write testify table-driven unit tests (none exist, D1).
  No probe sees any of it: R11 asserts paths are *absent*, R14 asserts `task`
  names resolve — neither reads prose *truth*. `8e9996802` corrected all four
  bullets to name the `zz_generated.deepcopy.go` hand-port and `tests/e2e/` as the
  live obligations. The lesson survives the fix: when you delete a subsystem, grep
  the agent-facing `.md` files for it, because a lying review guide files a
  Critical finding against a correct change.
- **`checkNewVersion()` *used to* claim the binary collects usage data.**
  `cmd/traefik/traefik.go` logged "It also collects usage data during this process"
  and linked `doc.traefik.io/traefik/contributing/data-collection/`, while
  `pkg/collector` is deleted and `version.CheckNewVersion()` only lists releases
  through `https://update.traefik.io/`. `4bbf894fe` reworded line 415 to say the
  request is a release-list fetch and this build reports no usage statistics — one
  of the three message/prose residues listed at the top of R5 (with the
  `pkg/version/version.go` `"error":null` field from `85e2ec06f` and the
  `pkg/cli/deprecation.go` OTel tail from `ab096b2ff`). Nothing probes message
  *truth*, so a re-derivation must reproduce all three by hand.
- **Generated-code obligations that no longer have a generator.** With
  `make generate` gone, the three surviving `zz_generated.deepcopy.go` files
  (`pkg/config/dynamic` 2,936 lines, `pkg/tls`, `pkg/types`) are **not**
  regenerated: a new field on a dynamic configuration type needs its `DeepCopyInto`
  extended by hand, and nothing in this tree will tell you that you forgot.
  `AGENTS.md` carries the same warning. R4's access-log removal had to hand-port
  the deletion; so will you.

---

## 6. What `verify-lite.sh` reports on the lite tree today

Measured at `e50601a8e`: **0 failed rules and 2 warnings in fast mode** (default adds
`R7`'s parsed-but-never-read config surface, for **3**), exit 0. Both fast-mode warnings
are outstanding owner rulings, not unfinished removals, and WARN does not count
toward the exit code for exactly that reason:

- `R11` — `contrib/grafana/*.json` are Prometheus dashboards for a capability D7
  deleted. Nothing in Go or in a config file reads them, so deleting them is the
  owner's call.
- `R5` — the `Plugin` middleware arm is reachable while its builder is always nil.
  The guard that reached it used to panic (§5); `5775af6ae`/`4db3d816c` made it reject
  every `plugin:` middleware by name instead. What is left is a ruling, not a bug:
  deleting the arm (and the `Plugin` config field) edits the middleware chain, and
  shipping a real builder re-adds the runtime D8 deleted.

| Metric | Value at `e50601a8e` |
|---|---|
| Rules | R1–R15 + C-v2 + Gate 3 + Gate 4; R11 (tooling/prose), R12 (observability), R13 (log-field keys), R14 (single runner) and R15 (deep-copy arms) are new since `86094cf7d` |
| Tracked tree | 239 files, 1.55 MiB by bytes (was 802 files / 18.82 MiB at `86094cf7d`) |
| Source | 35,618 lines non-test non-generated, against `v3.7.12`'s 68,527; the two-thirds target is 45,684 |
| Middleware | 32 dirs, 43 packages, all in the closure (was 36/47 before D7 deleted the three observability middlewares + `capture`) |
| Providers | acme aggregator constraints file rest traefik |
| Closure | 1,977 packages (was 2,040); 0 `k8s.io/`; 0 OTel exporters/OTLP/bridges; 44 `go.opentelemetry.io/*` API packages still linked via Firestore; 3 `testify` |
| DNS-01 stake | 562 of 1,977 (28%) — printed by Gate 4 on default-mode runs, from the predicate quoted in `decisions.md`'s open-rulings table |
| Log contract | `pkg/logs/{fields,log,oxy}.go`, 10 field keys, all referenced (R13) |
| ACME | files + registration + init + `--acme-probe` wiring; the Gate 3 issuance record is still **out of band** and outstanding |

Four of the Phase 0 baseline's 11 failures were errors in *these documents*, not in
the tree, and this cycle found six more — which is the whole argument for running
the probes instead of trusting the record:

- §3 claimed `pkg/types/k8sdetector.go` had **zero callers**. It had two live OTLP
  registrations, so R6 was a capability decision, not a dead-code deletion — and
  the plan's fix (delete the directory) would not have moved the counter either way.
- §1 claimed 60 `metrics.Counter` and 30 `metrics.Gauge` references; the tree had 51
  and 21, and 7 metrics importers rather than 6. Both files are now deleted, so the
  correction only matters as evidence that the original numbers were never run.
- The keep-list's two headline sizes were misattributed in the direction that made
  deleting them look attractive: `6,085` was the **parent** `pkg/middlewares/
  ingressnginx`, not `snippet/`, and `pkg/proxy/fast`'s `2,947` counted the four
  test files R1 deletes. Both survive on reachability, not size.
- The v2 share of `pkg/muxer` was recorded as ~6% when the two matchers were 480 of
  1,591 lines. Understating it made the removal look trivially safe.
- DNS-01's cost was "~42% of the closure", read off a grep for lego's **v4** module
  path on a tree that pins **v5**. The v4 grep returns 0, which reads as "absent"
  rather than "wrong". Now 562/1,977 (28%), with the script's own predicate printed on default-mode runs so the two can never drift apart again.
- Gate 4's own baseline quoted **75,914** upstream lines for a tag that holds
  **68,527** under the same predicate — a remembered number that could not be
  re-derived. The probe now measures the base tag out of `git describe` at run time
  instead of carrying a figure across a repair.
- `docs/`, `webui/`, `CHANGELOG.md` were "~18 MB of the 21.6 MB tracked tree" — `du`
  block-rounding. The byte sums were 17.0 MiB of 18.8 MiB, so the claim understated
  the share (91%) while overstating the total.
- `removal-map.md` claimed `pkg/server/middleware/middlewares.go` had lost eight
  `case` arms to R4. It has never had a `case` for metrics or the access log — both
  trees measure 0 — because the builder dispatches on `if config.X != nil`. A
  future agent told to "restore the switch" would be inventing code.
- The R5 note in `verify-lite.sh` called the nil plugin builder "reflect-guarded".
  It was not: the bare `reflect.ValueOf(...).IsNil()` panicked on the zero Value
  (§5), which is exactly what `5775af6ae` then fixed.
- `.golangci.yml`'s surviving size, `pkg/logs`' key count and the `Taskfile.yml`
  line count all moved once the removals landed, and each had been quoted without a
  command attached.

Two habits this section exists to break:

- Do not read a PASS as earned. The R5 residue was invisible for a full iteration
  because the probe looked for `pkg/api` *imports*, and imports were gone while
  *configuration* was not. Probe the consumer, not the package name.
- Do not carry a number forward after a repair. `11 failures` was true for two
  days, `43,252 source lines` and `2,040 closure packages` were true for a commit,
  and the `18.82 MiB tracked tree` this file quoted is now 1.55 MiB. Re-run the
  script and quote what it prints *now* — including the figures in this file, which
  are as stale as any.
