#!/usr/bin/env bash
# verify-lite.sh — executable form of rules R1-R15 for the lite Traefik tree.
# Run from the repo root. Exit code = number of failed checks, so it works as a
# pre-push gate on its own; there is no wrapper target for it in this tree.
#
#   bash scripts/verify-lite.sh                # static + dependency probes
#   bash scripts/verify-lite.sh --fast         # skip anything that runs the go tool
#   bash scripts/verify-lite.sh --full         # also go vet, a clean build and tidy
#   bash scripts/verify-lite.sh --acme-probe   # also boot the binary against a dead CA
#   MIN_MIDDLEWARES=40 bash scripts/verify-lite.sh
#   ACME_PROBE_PORT=28443 bash scripts/verify-lite.sh --acme-probe
#
# WARN lines do not count toward the exit code. They are findings that need the
# owner's ruling, not unfinished removals — see references/decisions.md.
set -uo pipefail

MOD='github.com/traefik/traefik/v3'
MIN_MIDDLEWARES="${MIN_MIDDLEWARES:-32}"
ACME_PROBE_PORT="${ACME_PROBE_PORT:-18443}"
FAST=0; FULL=0; ACME_PROBE=0
for a in "$@"; do
  case "$a" in
    --fast) FAST=1 ;;
    --full) FULL=1 ;;
    --acme-probe) ACME_PROBE=1 ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) echo "unknown flag: $a (try --help)" >&2; exit 130 ;;
  esac
done

fails=0
warns=0
pass() { printf 'PASS  %-4s %s\n' "$1" "$2"; }
fail() { printf 'FAIL  %-4s %s\n' "$1" "$2"; fails=$((fails + 1)); }
warn() { printf 'WARN  %-4s %s\n' "$1" "$2"; warns=$((warns + 1)); }
skip() { printf 'SKIP  %-4s %s\n' "$1" "$2"; }
info() { printf '      %s\n' "$1"; }
hdr()  { printf '\n== %s ==\n' "$1"; }

eq() { # eq <rule> <desc> <want> <got>
  if [ "$3" = "$4" ]; then pass "$1" "$2 ($4)"; else fail "$1" "$2 — want $3, got $4"; fi
}
ge() { # ge <rule> <desc> <min> <got>
  if [ "$4" -ge "$3" ] 2>/dev/null; then pass "$1" "$2 ($4 >= $3)"; else fail "$1" "$2 — want >= $3, got $4"; fi
}
has() { [ -e "$2" ] && pass "$1" "$3: present" || fail "$1" "$3: MISSING ($2)"; }
hasnt() { [ -e "$2" ] && fail "$1" "$3: still present ($2)" || pass "$1" "$3: absent ($2)"; }

count() { find "$@" 2>/dev/null | wc -l | tr -d ' '; }

# ---------------------------------------------------------------- R1: tests
hdr 'R1 — no tests, fixtures or goldens outside tests/e2e/'
n=$(count pkg cmd -name '*_test.go')
eq R1 'test files under pkg/ and cmd/' 0 "$n"
n2=$(count pkg cmd -type d '(' -name fixtures -o -name testdata ')')
eq R1 'fixture/testdata dirs under pkg/ and cmd/' 0 "$n2"
hasnt R1 'pkg/testhelpers' 'test-only support package'
n3=$(count tests/e2e -name '*_test.go')
if [ "$n3" -ge 1 ]; then pass R1 "tests/e2e/ still has tests ($n3 files)"; else fail R1 "tests/e2e/ is empty — R1 over-deleted"; fi
# The e2e layer is fork-authored: upstream has no tests/e2e/ and no Taskfile.yml,
# so a re-derivation that skips the harness commit loses the only gate that runs
# the binary while every deletion rule still passes.
has R1 'tests/e2e/harness/harness.go' 'the fork harness (upstream has none)'
has R1 'Taskfile.yml' 'go-task definitions — task e2e / task go:release are Gate 1'

# ------------------------------------------------------- R2: reachability
if [ "$FAST" = 1 ]; then
  hdr 'R2 — unreachable first-party packages'
  skip R2 'needs the go tool (--fast)'
else
  hdr 'R2 — no first-party package unreachable from the binary'
  # Inputs MUST be sorted: comm with an unsorted second input returns the whole
  # package list instead of the difference.
  all=$(go list ./pkg/... ./cmd/... 2>/dev/null | sed "s|^$MOD/||" | sort -u)
  deps=$(go list -deps ./cmd/traefik 2>/dev/null | sed "s|^$MOD/||" | sort -u)
  if [ -z "$all" ] || [ -z "$deps" ]; then
    fail R2 'tree does not build — go list returned nothing, fix the build first'
  else
    orphans=$(comm -23 <(printf '%s\n' "$all") <(printf '%s\n' "$deps"))
    # constraints is protected by ruling C3; everything else here is deletable.
    extra=$(printf '%s\n' "$orphans" | grep -v '^pkg/provider/constraints$' | grep -v '^$' | tr '\n' ' ')
    if [ -z "$extra" ]; then pass R2 'unreachable set is only the C3-protected package'
    else fail R2 "unreachable and unprotected — delete: $extra"; fi
    printf '%s\n' "$orphans" | grep -v '^$' | sed 's/^/      /'
  fi
fi

# ------------------------------------------------------- R3: provider set
hdr 'R3 — the provider set is closed'
want='acme aggregator constraints file rest traefik'
got=$(ls -d pkg/provider/*/ 2>/dev/null | xargs -n1 basename | tr '\n' ' ' | sed 's/ $//')
eq R3 'pkg/provider/ subdirectories' "$want" "$got"

# ------------------------------------- R4: metrics and access logs are removed
hdr 'R4 — metrics and access logs are not capabilities of this tree (rulings E1+E5)'
# A re-derivation restores pkg/observability/metrics/ from the upstream tag with
# zero conflicts, so this is a path-absence predicate plus a config-surface probe:
# the compiler cannot see the difference between a live capability and a dead one.
hasnt R4 'pkg/observability/metrics' 'the metrics registry'
hasnt R4 'pkg/middlewares/metrics' 'the request-metrics middleware'
hasnt R4 'pkg/observability/types/metrics.go' 'the metric backend config types'
hasnt R4 'pkg/middlewares/accesslog' 'the access-log middleware'
hasnt R4 'pkg/middlewares/capture' 'the handler that fed the access log its status and duration'
hasnt R4 'pkg/middlewares/observability' 'the per-router access-log/trace status writer'
hasnt R4 'pkg/server/middleware/observability.go' 'the observability middleware factory'
hasnt R4 'pkg/server/server_signals.go' 'SIGUSR1 access-log rotation'
# The config probe is what keeps the rule honest: a grep confined to a deleted
# directory exits 0 with no output, so on its own it would pass an untouched
# upstream tree too.
n=$(grep -rn 'Metrics' pkg/config/static pkg/config/dynamic --include='*.go' 2>/dev/null | grep -v zz_generated | wc -l | tr -d ' ')
eq R4 'metrics configuration surface' 0 "$n"
n=$(grep -rniE 'accesslog|accessLogs' pkg cmd --include='*.go' 2>/dev/null | grep -v 'pkg/cli/deprecation\.go' | wc -l | tr -d ' ')
eq R4 'access-log configuration surface' 0 "$n"

# --------------------------------------------- R5: plugins / API / dashboard
hdr 'R5 — no plugin runtime, no API, no dashboard, no collector'
hasnt R5 'pkg/api' 'API package'
hasnt R5 'pkg/collector' 'collector package'
pleft=$(ls pkg/plugins 2>/dev/null | grep -v '^types.go$' | tr '\n' ' ')
if [ -z "$pleft" ]; then pass R5 'pkg/plugins/ holds types.go only'; else fail R5 "plugin runtime files remain: $pleft"; fi
n=$(grep -rn 'traefik/v3/pkg/api\|DashboardName' pkg cmd --include='*.go' 2>/dev/null | wc -l | tr -d ' ')
eq R5 'references to the API/dashboard surface' 0 "$n"
# pluginBuilder is threaded on purpose: the PluginsBuilder interface and the
# Plugin middleware arm compile against pkg/plugins/types.go. What it does NOT
# have is a non-nil builder — see the warning below.
n=$(grep -rn 'pluginBuilder' pkg cmd --include='*.go' 2>/dev/null | wc -l | tr -d ' ')
info "pluginBuilder references: $n (9 expected: the interface, the field, the ctor and the routerfactory threading)"
# The Plugin arm is the one member of this class that was a bug and not merely a
# decision. traefik.go has no builder to pass, and the guard used to read
# reflect.ValueOf(b.pluginBuilder).IsNil(), which panics on the zero Value rather
# than reporting the nil: "reflect: call of reflect.Value.IsNil on zero Value".
# Reproduced against the built binary — one plugin middleware in a file-provider
# config made *every* router in that configuration generation 404, because the
# panic landed mid-BuildHandlers and pkg/safe.GoWithRecover swallowed it. Fixed by
# 5775af6ae/4db3d816c: the guard now short-circuits on `b.pluginBuilder == nil ||`
# before the reflect call, and rejects the middleware with a message that names it
# (pkg/server/middleware/middlewares.go:438). What is left is the capability
# question, still the owner's: delete the arm, or ship a builder. So a guarded,
# still-present arm is a WARN (open ruling), not a FAIL — reaching it was never the
# bug, the bare IsNil was. An unguarded one IS a FAIL: reverting the short-circuit
# is a regression, not a decision, and the probe below is what tells them apart.
if grep -q 'Plugin map\[string\]PluginConf' pkg/config/dynamic/middlewares.go 2>/dev/null \
   && grep -A3 'func createPluginBuilder' cmd/traefik/plugins.go 2>/dev/null | grep -q 'return nil, nil'; then
  if grep -q 'b\.pluginBuilder == nil' pkg/server/middleware/middlewares.go 2>/dev/null; then
    warn R5 'the Plugin arm is inert: every plugin: middleware is rejected at handler-build with a message naming it; deleting the arm (and the Plugin config field), or shipping a builder, remains an open owner ruling'
  else
    fail R5 'the nil plugin builder reaches a bare reflect.ValueOf(...).IsNil(); that panics on the zero Value and drops every router in the generation — restore the `b.pluginBuilder == nil ||` short-circuit (5775af6ae)'
  fi
else
  if grep -q 'config\.Plugin != nil' pkg/server/middleware/middlewares.go 2>/dev/null; then
    warn R5 'the chain builder still dispatches on config.Plugin but the R5 predicate no longer holds: re-verify by hand whether createPluginBuilder returns a nil or a real builder'
  else
    pass R5 'no Plugin dispatch remains in the chain builder, so no plugin middleware can be built on this path'
  fi
fi
# The residue class: config surface whose consumer was deleted but whose readers
# were not, which turns a removed capability into a rejected configuration
# instead of a startup error. The API/dashboard half of this was fixed in
# ff231eb4a; the probes below are the remaining members of that class.
res=""
grep -q '^type API struct' pkg/config/static/static_config.go 2>/dev/null && res="$res static-config-API-type"
grep -q 'func (i \*Provider) apiConfiguration' pkg/provider/traefik/internal.go 2>/dev/null && res="$res apiConfiguration()"
if [ -z "$res" ]; then pass R5 'no orphaned API/dashboard config surface'; else fail R5 "orphaned API config surface still read:$res"; fi
# The residue class in its general form: the built-in provider emits a router for
# an @internal service that InternalHandlers.get() cannot serve. The operator
# cannot delete a router this tree generates, so such a name is a configuration
# that loads and is then refused as bad dynamic configuration — the shape
# prometheusConfiguration() had. Names the *operator* can write are not probed
# here: get() answers those with a clear error, which is the loud failure the
# rule wants. The previous form of this probe grepped managerfactory.go for a
# literal nil in the third argument slot, which lite moved (pingHandler sits
# there), so it could not fire on any tree; never anchor a probe on an argument
# position a removal is free to change.
gen=$(grep -ohE '"[a-z][a-z0-9-]*@internal"' pkg/provider/traefik/internal.go 2>/dev/null | tr -d '"' | sort -u)
unservable=''
for name in $gen; do
  block=$(awk -v n="case \"$name\"" 'index($0,n){f=1;next} f&&(index($0,"case \"")||index($0,"default:")){exit} f' pkg/server/service/internalhandler.go 2>/dev/null)
  if [ -z "$block" ]; then unservable="$unservable $name(no-case)"
  elif ! printf '%s' "$block" | grep -q 'return m\.\|return http.HandlerFunc'; then unservable="$unservable $name(errors-only)"; fi
done
if [ -z "$gen" ]; then fail R5 'pkg/provider/traefik/internal.go emits no @internal service at all — either the noop router is gone or this probe lost its path; check before trusting the pass'
elif [ -n "$unservable" ]; then fail R5 "the built-in provider emits a router no handler can serve:$unservable — delete the router or wire the handler"
else pass R5 "every @internal service the built-in provider emits has a handler ($(printf '%s' "$gen" | wc -w | tr -d ' ') names)"; fi
# The dashboard's routes went with pkg/api, and the last one still defined in Go
# was /api/version, hand-deleted in the same pass as the umbrella. Route strings
# are grepped, not files, so the probe survives a re-derivation that moves them.
# The second probe is the pair that keeps the first honest: /api/providers is the
# one HTTP surface this tree does expose, and if that grep ever goes empty the
# first probe's zero means nothing.
n=$(grep -rnE '/api/(version|raw|overview|dashboard)' pkg cmd --include='*.go' 2>/dev/null | wc -l | tr -d ' ')
eq R5 'dashboard API route strings in Go' 0 "$n"
n=$(grep -rn '/api/providers' pkg cmd --include='*.go' 2>/dev/null | wc -l | tr -d ' ')
ge R5 '/api/providers is still served (the kept surface, so the probe above is not vacuous)' 1 "$n"

# ------------------------------------------------ R6: Kubernetes / cloud SDKs
hdr 'R6 — no Kubernetes surface in the binary'
if [ "$FAST" = 1 ]; then
  skip R6 'needs the go tool (--fast)'
else
  n=$(go list -deps ./cmd/traefik 2>/dev/null | grep -c '^k8s.io/')
  eq R6 'k8s.io/ packages in the dependency closure' 0 "${n:-0}"
  if [ "${n:-0}" != 0 ]; then
    # 258 of these came from pkg/types/k8sdetector.go, which is NOT uncalled —
    # the OTLP trace and log exporters register it as a resource.Detector.
    # Deleting the provider changes nothing; delete the file and both
    # resource.WithDetectors registrations (92b0a1809).
    info 'the cause is a file in a live package, not a package: go mod why -m k8s.io/client-go names it in one line'
    grep -rn 'K8sAttributesDetector' pkg cmd --include='*.go' 2>/dev/null | sed 's/^/      /'
    info 'then inline any k8s.io/utils/ptr call site (two middlewares used ptr.Deref) — otherwise go.mod keeps a k8s.io requirement the binary never earns'
  fi
fi

# -------------------------------------------------- R7: orphaned config fields
hdr 'R7 — every static-config field has a reader'
if [ "$FAST" = 1 ]; then
  skip R7 'greps the tree (fine) but grouped with go-dependent rules'
else
  orphans=''
  for f in $(sed -n '/^type Configuration struct {/,/^}/p' pkg/config/static/static_config.go | awk '/^\t[A-Z][A-Za-z0-9_]*[ \t]/{print $1}'); do
    # A field is orphaned when nothing outside its declaring file mentions it.
    n=$(grep -rn "\b$f\b" pkg cmd --include='*.go' 2>/dev/null | grep -v 'pkg/config/static/static_config.go' | wc -l | tr -d ' ')
    [ "$n" = 0 ] && orphans="$orphans $f"
  done
  if [ -z "$orphans" ]; then pass R7 'no top-level Configuration field without a reader'
  else fail R7 "fields with zero readers outside their declaring file:$orphans"; fi
  # The nested half. A field of an option struct is reached through its parent, so
  # the top-level loop above never looks at it — and a nested field nothing reads
  # is the residue class itself: the flag parses, the file provider decodes it,
  # and no code acts on it. That is an acceptance surface for a capability that
  # is gone. WARN because deleting one is the owner's call: it converts silently
  # ignored configuration into a startup rejection, which is a behaviour change.
  #
  # Two known blind spots, both from matching on the bare name: a field whose name
  # collides with a type or with another struct's field reads as live
  # (Experimental.Plugins is matched by the plugins package and the Compress
  # middleware), and a comment mentioning the name counts as a reader unless it is
  # the only mention (stripped below). So this list is a floor, not a census.
  nested=''
  for file in $(find pkg/config/static -name '*.go' 2>/dev/null); do
    for f in $(awk -v fl="$file" '/^[[:space:]]*type[[:space:]].*struct[[:space:]]*\{/{ins=1;next} ins&&/^\}/{ins=0} ins&&/^[[:space:]]+[A-Z][A-Za-z0-9_]*[[:space:]]/{print $1}' "$file"); do
      n=$(grep -rn "\b$f\b" pkg cmd --include='*.go' 2>/dev/null \
            | grep -vF "$file:" \
            | grep -vE ':[0-9]+:[[:space:]]*(//|/\*)' | wc -l | tr -d ' ')
      [ "$n" = 0 ] && nested="$nested ${file##*/}:$f"
    done
  done
  if [ -z "$nested" ]; then pass R7 'every nested static option is mentioned by live code'
  else warn R7 "parsed but never read — inert config surface:$nested"; fi
fi

# ------------------------------------------------------- R8: build tooling
hdr 'R8 — the surviving tooling points only at paths that exist'
# Tooling here means Taskfile.yml and .golangci.yml. Makefile, script/, .github/
# and webui/ are R11 path-absence probes: grepping a deleted file matches nothing,
# so those checks would read as green gates while proving nothing.
for f in Taskfile.yml .golangci.yml; do
  n=$(grep -nE 'integration/|generate-crd|gateway-api-conformance|knative|webui|script/|pkg/provider/kubernetes|pkg/observability|pkg/tracing|pkg/api/' "$f" 2>/dev/null | wc -l | tr -d ' ')
  eq R8 "$f names of deleted paths or targets" 0 "$n"
done
hasnt R8 'generate.go' 'the root go:generate file (its only target had no main package)'
n=$(grep -rn 'go generate' Taskfile.yml .golangci.yml 2>/dev/null | wc -l | tr -d ' ')
eq R8 'callers of go generate (nothing regenerates anything any more)' 0 "$n"
# A target that generates code whose generator is gone is worse than dead code:
# it succeeds. Probing the definition, not a reference.
stale=''
for t in generate generate-crd generate-genconf generate-webui build-webui-image clean-webui test-ui-unit test-unit test-integration; do
  grep -Eq "^[[:space:]]*$t:" Taskfile.yml 2>/dev/null && stale="$stale $t"
done
if [ -z "$stale" ]; then pass R8 'the codegen and unit-test targets are gone'
else fail R8 "Taskfile still defines targets over deleted input:$stale"; fi
# Every tooling command that shells out to a local package must still resolve:
# `go run ./cmd/internal/gen` outlived its own directory once already.
broken=''
for p in $(grep -rhoE 'go run \./[a-zA-Z0-9_/.-]*' Taskfile.yml 2>/dev/null | sed 's|^go run \./||' | sort -u); do
  [ -d "$p" ] || broken="$broken $p"
done
if [ -z "$broken" ]; then pass R8 'every `go run ./path` in the Taskfile resolves'
else fail R8 "Taskfile commands pointing at deleted packages:$broken"; fi
# `go test ./pkg/...` over a tree with zero unit tests exits 0 over nothing.
ut=$(grep -lE 'go test.*[.]/(pkg|cmd)' Taskfile.yml 2>/dev/null | tr '\n' ' ')
if [ -n "$ut" ] && [ "$(count pkg cmd -name '*_test.go')" = 0 ]; then
  fail R8 "the Taskfile runs unit tests over zero files: $ut — retarget at tests/e2e"
elif [ -n "$ut" ]; then
  info "unit-test command present ($ut) — R1 has not landed yet, so it still has work to do"
else
  pass R8 'no tooling runs the deleted unit suite'
fi
# Every e2e file carries //go:build e2e, so `go test ./tests/...` without the tag
# reports "no test files" and exits 0: a green job that compiled nothing.
vt=$(grep -n 'go test' Taskfile.yml 2>/dev/null | grep '\./tests' | grep -v 'tags e2e' | wc -l | tr -d ' ')
eq R8 'go test over ./tests/... carries -tags e2e (without it the command is vacuous)' 0 "${vt:-0}"

# --------------------------------------------------------- R9: module graph
hdr 'R9 — module graph resolves, required pins survive'
if [ "$FAST" = 1 ]; then
  skip R9 'go mod tidy skipped (--fast)'
else
  # `go mod tidy -diff` exits non-zero both when it would edit the module and
  # when it cannot read it, and the second case prints nothing on stdout at all.
  # Counting stdout lines therefore reported a clean module graph for a go.mod
  # that failed to parse; branch on the status and on stdout being empty.
  drift=$(go mod tidy -diff 2>/dev/null); rc=$?
  if [ "$rc" = 0 ]; then
    pass R9 'go mod tidy -diff is empty'
  elif [ -z "$drift" ]; then
    fail R9 "go mod tidy errored rather than reporting a clean graph: $(go mod tidy -diff 2>&1 >/dev/null | head -2 | tr '\n' ' ')"
  else
    fail R9 'go mod tidy would change go.mod or go.sum'
    printf '%s\n' "$drift" | head -12 | sed 's/^/      /'
    info 'run `go mod tidy` in the root AND in pkg/config/dynamic/ext — never edit go.mod by hand'
  fi
  if [ -f pkg/config/dynamic/ext/go.mod ]; then
    drift2=$( (cd pkg/config/dynamic/ext && go mod tidy -diff 2>/dev/null)); rc2=$?
    if [ "$rc2" = 0 ]; then pass R9 'nested dynamic/ext module tidy -diff is empty'
    elif [ -z "$drift2" ]; then fail R9 'go mod tidy errored in pkg/config/dynamic/ext rather than reporting a clean graph'
    else fail R9 'go mod tidy would change pkg/config/dynamic/ext'; printf '%s\n' "$drift2" | head -6 | sed 's/^/      /'; fi
  fi
fi
eq R9 'replace mappings (grep -c =>)' 3 "$(grep -c '=>' go.mod 2>/dev/null)"
eq R9 'exclude directives' 1 "$(grep -c '^exclude' go.mod 2>/dev/null)"
if [ "$FAST" = 0 ]; then
  n=$(go list -deps ./cmd/traefik 2>/dev/null | grep -c testify)
  info "testify in the production closure: $n packages (expected: 3, via lego DNS-01 -> edgedns -> Akamai SDK -> testify/mock; drops only with ruling C2)"
fi

# -------------------------------------------- ruled removals (decisions.md)
hdr 'C-v2 — the v2 rule syntax is removed, and removal is loud'
for f in pkg/muxer/http/matcher_v2.go pkg/muxer/tcp/matcher_v2.go; do
  hasnt V2 "$f" 'v2 matcher implementation'
done
# The failure mode this guards: an unknown syntax key falls through to the v3
# parser, so deleting matcher_v2.go alone would silently rematch v2 rules.
n=$(grep -rlF 'the "v2" rule syntax has been removed' pkg 2>/dev/null | wc -l | tr -d ' ')
ge V2 'v2 rejected at the static config, the HTTP parser and the TCP muxer' 3 "${n:-0}"
if [ "${n:-0}" != 0 ]; then
  grep -rlF 'the "v2" rule syntax has been removed' pkg 2>/dev/null | sed 's/^/      /'
fi

# --------------------------------------------------------- R10: keep-list
hdr 'R10 — protected capabilities still present'
n=$(find pkg/middlewares -maxdepth 1 -type d 2>/dev/null | tail -n +2 | wc -l | tr -d ' ')
ge R10 'middleware subdirectories' "$MIN_MIDDLEWARES" "$n"
info 'NOT `ls pkg/middlewares | wc -l` — that counts the five top-level .go files too (returns 37 today)'
has R10 'pkg/middlewares/ingressnginx/snippet' 'largest reachable middleware, frequently deleted by mistake'
has R10 'pkg/proxy/fast' 'reachable hot path'
has R10 'pkg/provider/rest' 'restored by 669a2c3b5 after iteration 1 deleted it'
# Fork features: replayed in Phase 1, so a re-derivation that drops one silently
# is a regression no upstream diff will show.
n=$(grep -c 'PreRoutingMiddlewares' pkg/config/static/entrypoints.go 2>/dev/null || true)
eq R10 'pre-routing entrypoint hook (fork commit d8fae6768)' 1 "${n:-0}"
has R10 'pkg/middlewares/apikey' 'fork middleware (cab99e478)'
has R10 'pkg/middlewares/jwtHeaders' 'fork middleware (cab99e478)'
has R10 'pkg/provider/acme/firestore.go' 'the backend certificate store (ground rule: one besides local)'
if [ "$FAST" = 1 ]; then
  skip R10 'middleware reachability probe needs the go tool'
else
  missing=$(comm -23 <(go list ./pkg/middlewares/... 2>/dev/null | sort -u) <(go list -deps ./cmd/traefik 2>/dev/null | sort -u))
  if [ -z "$missing" ]; then pass R10 'every pkg/middlewares/... package is in the binary dependency closure'
  else fail R10 "middleware packages compiled into nothing:"; printf '%s\n' "$missing" | sed 's/^/      /'; fi
fi

# ------------------------------------------- R11: upstream tooling and prose
hdr 'R11 — the upstream tooling and prose trees are gone'
# A re-derivation restores every one of these from the upstream tag with zero
# conflicts and the tree still builds, so the rule is a path-absence predicate
# rather than anything a compiler would notice.
for p in Makefile flake.nix flake.lock webui docs script .github Dockerfile \
         .dockerignore .gcloudignore cloudbuild.yaml cloudbuild_publish.yaml \
         .goreleaser.yml.tmpl internal/release .claude/skills/release; do
  hasnt R11 "$p" 'upstream tooling, prose or release path'
done
has R11 'AGENTS.md' 'the root agent guide the whole rule contract depends on'
md=$(ls *.md 2>/dev/null | grep -v '^AGENTS\.md$' | tr '\n' ' ')
if [ -z "$md" ]; then pass R11 'no upstream root markdown file survives'
else fail R11 "upstream root prose survives: $md"; fi
# contrib/ is the prose residue R11 did not sweep: two Grafana dashboards for a
# metrics capability D7 deleted, and the systemd unit that still matches the
# binary (go-systemd/daemon survives in cmd/traefik). No Go or config file
# references either path, so this is an open ruling, not a removal a rule owns —
# which is exactly what WARN is for.
if [ -d contrib/grafana ]; then
  sz=$(cat contrib/grafana/*.json 2>/dev/null | wc -c | tr -d ' ')
  warn R11 "contrib/grafana/*.json ($sz bytes) are Prometheus dashboards for a capability this tree does not have — see the open rulings in decisions.md"
fi

# ------------------------------------ R12: observability is not a capability
hdr 'R12 — no telemetry umbrella and no OTel bridge (ruling E1)'
hasnt R12 'pkg/observability' 'the telemetry umbrella'
# Three probes, three different ways a re-derivation can bring the capability
# back, and none of them implies another: the directory can be absent while a
# vendored or `replace`d copy is still importable (probe 2), the import path can
# be unreachable while the code lives under a new name (probe 3), and the source
# can be clean while an exporter is linked anyway (probe 4).
n=$(grep -rn "$MOD/pkg/observability" pkg cmd tests --include='*.go' 2>/dev/null | wc -l | tr -d ' ')
eq R12 'importers of the telemetry umbrella' 0 "$n"
n=$(grep -rn 'go.opentelemetry.io' pkg cmd --include='*.go' 2>/dev/null | wc -l | tr -d ' ')
eq R12 'direct OTel imports in Traefik code' 0 "$n"
if [ "$FAST" = 1 ]; then
  skip R12 'the closure probe needs the go tool'
else
  n=$(go list -deps ./cmd/traefik 2>/dev/null | grep -cE 'otel/exporters|proto/otlp|otel/sdk/log|otlptrace|otlplog|otellogrus')
  eq R12 'OTel exporters, OTLP payloads and the log/trace bridges in the closure' 0 "${n:-0}"
  # What that zero does NOT mean: otel, otel/sdk, sdk/metric, otelhttp and
  # otelgrpc are still linked, reached from pkg/provider/acme/firestore.go ->
  # firebase -> cloud.google.com/go/storage. That subtree is ruling C1's stake,
  # not a missed removal — so this probe asserts the bridge and exporter
  # packages only, and never the API ones.
  info "otel/* packages still linked: $(go list -deps ./cmd/traefik 2>/dev/null | grep -c 'go\.opentelemetry\.io/otel') — held by the Firestore store, see decisions.md C1"
fi
# What dissolving the capability left in the middleware contract: every HTTP
# middleware still carries a GetTracingInformation method, and nothing calls it.
# Deleting it edits 30 files across the protected set, so it is reported, not
# gated — a FAIL here would only teach agents to leave the call sites in place.
defs=$(grep -rc 'func (.*) GetTracingInformation' pkg cmd --include='*.go' 2>/dev/null | awk -F: '{s+=$2} END {print s+0}')
calls=$(grep -rn 'GetTracingInformation' pkg cmd --include='*.go' 2>/dev/null | grep -vc 'func (.*) GetTracingInformation')
info "GetTracingInformation: $defs definitions, ${calls:-0} call sites — the tracing interface method survives as scaffolding; removing it is a tree-wide middleware edit, not a missed removal"

# ----------------------------------------- R13: log field keys are all emitted
hdr 'R13 — every log-field key is referenced'
# The keys are the contract with whoever reads the logs, so a constant nobody
# emits is how a deleted capability survives as prose. Gate 3's live probe greps
# the values (providerName=, routerName=) in real output; this walks the names.
if [ ! -f pkg/logs/fields.go ]; then
  fail R13 'pkg/logs/fields.go is gone — restore it or move this probe to its replacement'
else
  dead=''
  # Two things the previous extractor got wrong: it required leading blank, so a
  # key declared outside the block in its own `const Name = "key"` line was never
  # checked at all, and it stripped the blank with tr -d afterwards. Accept both
  # forms and drop the keyword here.
  for f in $(sed -nE 's/^[[:space:]]*(const[[:space:]]+)?([A-Z][A-Za-z0-9_]*)([[:space:]]*=[[:space:]]*").*/\2/p' pkg/logs/fields.go | sort -u); do
    n=$(grep -rn "\blogs\.$f\b" pkg cmd --include='*.go' 2>/dev/null | wc -l | tr -d ' ')
    [ "$n" = 0 ] && dead="$dead $f"
  done
  if [ -z "$dead" ]; then pass R13 'no unreferenced log-field key'
  else fail R13 "log-field keys no code emits:$dead"; fi
fi

# ------------------------------------------------------ R14: one task runner
hdr 'R14 — the task runner is single and its names resolve'
has R14 'Taskfile.yml' 'the task runner'
hasnt R14 'Makefile' 'a second runner (ruling E2)'
# Prose that tells an agent to run `task foo` is a contract with the Taskfile, and
# AGENTS.md is the fork's only surviving instruction file. A name that does not
# resolve is the difference between a documented gate and a suggestion.
missing=''
for t in $(grep -ohE '\btask [a-z][a-zA-Z0-9_]*(:[a-zA-Z0-9_-]+)?' AGENTS.md 2>/dev/null | sed 's/^task //' | sort -u); do
  grep -Eq "^[[:space:]]*\"?$t\"?:" Taskfile.yml 2>/dev/null || missing="$missing $t"
done
if [ -z "$missing" ]; then pass R14 'every `task <name>` AGENTS.md documents is defined'
else fail R14 "AGENTS.md documents tasks the Taskfile does not define:$missing"; fi

# ------------------------- R15: the hand-maintained deep copy covers every field
hdr "R15 — Middleware's deep copy has an arm per pointer field"
# deepcopy-gen is wired to no target in this tree, so zz_generated.deepcopy.go is
# maintained by hand. DeepCopyInto starts with `*out = *in`, so a field with no
# arm is not dropped — it is SHALLOW COPIED, aliasing one middleware's config
# object into every route that references the same middleware. Two providers
# then mutate one struct. Nothing compiles differently and no test sees it.
dyn=pkg/config/dynamic/middlewares.go
gen=pkg/config/dynamic/zz_generated.deepcopy.go
if [ ! -f "$dyn" ] || [ ! -f "$gen" ]; then
  fail R15 "$dyn or $gen is gone; the probe cannot run"
else
  # A reference field is one whose type is a pointer, a map or a slice.
  fields() {
    awk '/^type Middleware struct/,/^}$/' "$dyn" \
      | awk '$1 ~ /^[A-Z][A-Za-z0-9_]*$/ && ($2 ~ /^\*/ || $2 ~ /^map\[/ || $2 ~ /^\[/) { print $1 }' \
      | sort -u
  }
  arms() {
    awk '/^func \(in \*Middleware\) DeepCopyInto/,/^}$/' "$gen" \
      | grep -oE 'in\.[A-Z][A-Za-z0-9_]*' | sed 's/^in\.//' | sort -u
  }
  unhandled=$(comm -23 <(fields) <(arms))
  # An arm whose field no longer exists is dead code, and the usual cause is a
  # rename that updated one file and not the other.
  stale=$(comm -13 <(fields) <(arms))
  if [ -n "$unhandled" ]; then
    fail R15 "fields deep-copied by assignment only (aliased): $(echo $unhandled)"
  elif [ -n "$stale" ]; then
    fail R15 "deep-copy arms for fields that no longer exist: $(echo $stale)"
  else
    pass R15 "$(fields | wc -l | tr -d ' ') reference fields each have a deep-copy arm"
  fi
fi

# ------------------------------------------------------------- ACME (Gate 3)
hdr 'Gate 3 — ACME intact'
for f in provider.go store.go local_store.go challenge_http.go challenge_tls.go; do
  has ACME "pkg/provider/acme/$f" "ACME $f"
done
grep -Eq 'ACME[[:space:]]+\*acmeprovider\.Configuration' pkg/config/static/static_config.go 2>/dev/null \
  && pass ACME 'ACME is an option of CertificateResolver ' \
  || fail ACME 'no ACME field in pkg/config/static/static_config.go'
grep -q 'initACMEProvider' cmd/traefik/traefik.go 2>/dev/null \
  && pass ACME 'initialised by cmd/traefik' \
  || fail ACME 'cmd/traefik does not initialise the ACME provider'
info 'out-of-band requirement no probe can check: a human recorded a real issuance against acme-staging-v02 on or after this commit'
if [ "$ACME_PROBE" = 1 ]; then
  # Wiring proof only: the CA address is loopback and closed, so nothing leaves
  # the machine. It shows a router with tls.certResolver reaches the resolver,
  # which is the part the provider removals could have broken.
  hdr 'Gate 3 (live) — ACME wiring against a dead CA (no outbound traffic)'
  d=$(mktemp -d)
  if ! CGO_ENABLED=0 go build -o "$d/traefik" ./cmd/traefik 2>"$d/build.err"; then
    fail ACME 'probe build failed'; sed 's/^/      /' "$d/build.err" | head -10
  else
    mkdir -p "$d/dyn"
    # tlsCertConfig is deliberately absent: the file provider's directory mode
    # needs no default certificate, and naming one is how this probe once got
    # rejected with "field not found, node: tlsCertConfig".
    printf 'entryPoints:\n  probeep:\n    address: ":%s"\nproviders:\n  file:\n    directory: %s/dyn\ncertificatesResolvers:\n  probe:\n    acme:\n      email: probe@example.invalid\n      caServer: https://127.0.0.1:1/dir\n      storage: %s/acme.json\n      httpChallenge:\n        entryPoint: probeep\n' "$ACME_PROBE_PORT" "$d" "$d" > "$d/config.yml"
    # The rule must carry a domain: acme.Provider.watchNewDomains derives the
    # request from ParseDomains(route.Rule), so a PathPrefix router reaches
    # "No domain parsed in provider ACME" and the probe proves nothing.
    printf 'http:\n  routers:\n    probe:\n      rule: Host(`probe.example.invalid`)\n      service: whoami\n      entryPoints: [probeep]\n      tls:\n        certResolver: probe\n  services:\n    whoami:\n      loadBalancer:\n        servers:\n          - http://127.0.0.1:1\n' > "$d/dyn/routes.yml"
    "$d/traefik" --configFile="$d/config.yml" >"$d/traefik.log" 2>&1 &
    pid=$!
    i=0
    while [ "$i" -lt 40 ] && ! grep -q 'Unable to obtain ACME certificate' "$d/traefik.log" 2>/dev/null; do
      sleep 0.5; i=$((i + 1))
    done
    kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
    # The console writer colourises every field *key*, so the raw log reads
    # "providerName=<esc>[0mprobe.acme" and a grep for the pair never matches.
    sed -e 's/\x1b\[[0-9;]*m//g' "$d/traefik.log" > "$d/clean.log"
    # A bind failure is this probe's own fault, not the tree's: an orphaned
    # earlier run still holds the port. Report it as a skip so it never reads as
    # a broken ACME wiring.
    if grep -q 'bind: address already in use' "$d/clean.log" 2>/dev/null; then
      skip ACME "live probe — port $ACME_PROBE_PORT is taken; re-run with ACME_PROBE_PORT=<free port>"
    elif grep -q 'providerName=probe.acme' "$d/clean.log" 2>/dev/null \
       && grep -q 'routerName=probe@file' "$d/clean.log" 2>/dev/null; then
      pass ACME 'the file-provider router reached the ACME resolver (directory fetch attempted, refused)'
      grep -m1 'Unable to obtain ACME certificate' "$d/clean.log" | cut -c1-200 | sed 's/^/      /'
    else
      fail ACME 'no certificate request from probe@file — the ACME wiring is broken, or the probe config was rejected'
      head -20 "$d/clean.log" | sed 's/^/      /'
    fi
    if grep -Eq 'config error|field not found' "$d/clean.log" 2>/dev/null; then
      fail ACME 'probe configuration was rejected — the static/dynamic ACME keys changed, update this probe'
      grep -E 'config error|field not found' "$d/clean.log" | head -3 | sed 's/^/      /'
    fi
  fi
  rm -rf "$d"
fi

# ---------------------------------------------------------- size (Gate 4)
hdr 'Gate 4 — size, reported not gated'
# The baseline is measured from the tag this tree is based on, with the same
# predicate, because every remembered figure in this domain has been obsolete at
# least once (this line quoted 75,914 for v3.7.12, which holds 68,527 by this
# count). Generated code is excluded on both sides: this tree has no */generated/
# directory and its two zz_generated.deepcopy.go files are hand-maintained, so
# leaving either in would credit a deletion of machine output. Counted through
# `cat`, not `wc -l | tail -1` — xargs splits into batches above ~2k files and
# tail then reports the last batch as the whole tree.
count_lines() {
  find pkg cmd -name '*.go' ! -name '*_test.go' ! -name 'zz_generated*' ! -path '*/generated/*' -print0 \
    | xargs -0 cat 2>/dev/null | wc -l | tr -d ' '
}
src=$(count_lines)
base=$(git describe --tags --abbrev=0 2>/dev/null)
up=''
if [ "$FAST" = 0 ] && [ -n "$base" ]; then
  t=$(mktemp -d)
  git archive "$base" pkg cmd 2>/dev/null | tar -x -C "$t"
  up=$(cd "$t" && count_lines)
  rm -rf "$t"
fi
if [ -n "$up" ] && [ "$up" != 0 ]; then
  info "non-test, non-generated source lines: ${src:-0} against ${base}'s ${up} — the lite target is two thirds of the tag, i.e. $(( up * 2 / 3 ))"
else
  info "non-test, non-generated source lines: ${src:-0} (--fast, or no base tag reachable: nothing measured against, so read no target into this number)"
fi
if [ "$FAST" = 0 ]; then
  clo=$(go list -deps ./cmd/traefik 2>/dev/null)
  info "dependency-closure packages: $(printf '%s\n' "$clo" | wc -l | tr -d ' ') — prefer this over the line count as the removal metric"
  # The DNS-01 ruling (open, C2) is argued from a share of the closure. Measure it
  # every run instead of quoting a remembered percentage: lego is pinned at v5, so
  # a grep for the v4 module path silently returns nothing.
  dns=$(printf '%s\n' "$clo" | grep -cE 'lego/v[0-9]+/providers/dns|aws-sdk-go|google\.golang\.org/api|AlibabaCloud|azure|cloudflare|akamai|fastly|gandi|linode|ovh|hcloud|dnspod|tencentcloud|gophercloud|ns1/|selectel|transip|designate|digitalocean|dnsimple')
  tot=$(printf '%s\n' "$clo" | wc -l | tr -d ' ')
  [ "$tot" != 0 ] && info "DNS-01 provider subtree + vendor SDKs: $dns of $tot packages ($(( dns * 100 / tot ))%) — the stake behind the open DNS-01 ruling"
fi

# ----------------------------------------------------- full: build + vet
if [ "$FULL" = 1 ]; then
  hdr 'Gate 1 — build and vet'
  d=$(mktemp -d)
  if CGO_ENABLED=0 go build -o "$d/traefik" ./cmd/traefik 2>"$d/build.err"; then
    pass G1 "go build ./cmd/traefik ($(du -h "$d/traefik" | awk '{print $1}'))"
  else
    fail G1 'go build ./cmd/traefik'; sed 's/^/      /' "$d/build.err" | head -20
  fi
  if go vet ./... 2>"$d/vet.err"; then pass G1 'go vet ./...'; else fail G1 'go vet ./...'; sed 's/^/      /' "$d/vet.err" | head -20; fi
  if go vet -tags e2e ./tests/... 2>"$d/vet2.err"; then pass G1 'go vet -tags e2e ./tests/...'; else fail G1 'go vet -tags e2e ./tests/...'; sed 's/^/      /' "$d/vet2.err" | head -20; fi
  # Empty `go mod tidy -diff` is the completeness proof that no half-removed
  # import survives a deletion pass, and the nested module is invisible to a root
  # tidy, so both are checked.
  for m in . pkg/config/dynamic/ext; do
    if (cd "$m" && go mod tidy -diff) >"$d/tidy.err" 2>&1; then pass G1 "go mod tidy -diff ($m)"
    else fail G1 "go mod tidy would change $m — the tidy lands as its own commit, never by hand"; sed 's/^/      /' "$d/tidy.err" | head -6; fi
  done
  rm -rf "$d"
fi

printf '\n-------------------------------------------------------\n'
wtxt=''; [ "$warns" != 0 ] && wtxt=" ($warns warning(s) needing a ruling)"
if [ "$fails" = 0 ]; then
  echo "CONFORMS: 0 failed rules$wtxt."
else
  echo "$fails rule check(s) failed$wtxt. On a clean upstream checkout that is expected — this is the Phase 0 baseline. On the lite tree, each FAIL is either unfinished removal or a protected capability that went missing."
fi
exit "$fails"
