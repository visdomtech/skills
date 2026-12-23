---
name: go-cicd
description: Scaffold CI/CD for Go projects — generate a go-task Taskfile.yml with common Go tasks (build, test, vet, lint, native release builds, optional macOS code signing) and GitHub Actions workflows (CI on push, matrix release on tags, release-please). Covers the service/container shape too: ko image builds to Google Artifact Registry with dev/prod split, WIF auth, GitOps (Tekton) revision bumps, private Go modules in CI, atlas/schema/OpenAPI drift guards, testcontainers e2e. Use when setting up or updating Taskfile-based task running, GitHub Actions CI/CD pipelines, release automation, macOS codesigning, cross-platform Go binary builds, or container-based Go service deployment.
---

# Go CI/CD

Scaffold a `Taskfile.yml` and `.github/workflows/` from the templates in `assets/`. The convention: GitHub Actions install go-task and delegate everything to `task`, so CI and local runs share one definition.

**Pick the project shape first — the templates target CLIs, and not every Go repo is one:**

- **CLI / binary** — ships versioned binaries per OS/arch. Everything below applies as-is: `assets/` templates, version encoding, release matrix, signing.
- **Service / container** — a long-running server deployed as an image (e.g. orcaagents builds `cmd/legal-rag-launcher` into a container). Keep the Taskfile conventions and `ci.yml`/`release-please.yml`, but replace `release.yml` and the ldflags version encoding with the **Service shape (container deploy)** section. Do not bolt `go:release`, artifact checksums, or `-X` ldflags onto a repo whose only publish target is an image tag.

**Default scope:** unless the user explicitly asks for a subset, you MUST do both — render the GitHub workflow files (step 3) and, for a CLI, apply the version encoding pattern below (adding `var Version`/`var GitSHA` and wiring them into `--version` output if the project lacks them).

## Workflow

1. **Gather project facts** (do not guess):
   - **Shape** — a service repo shows itself: `cmd/<name>` whose `main` starts a web/API server, `migrations/` + `atlas.hcl`, a deploy manifest (Cloud Build, ko, Helm).
   - `__BIN__` — binary name (CLI) or image name (service), usually the repo/CLI name.
   - `__CMD_PKG__` — main package path relative to repo root, e.g. `cmd/mytool`. Find with `grep -rl "func main()" --include="*.go" cmd/` or `go list ./...`. For a service, this is the image's entry package (`__SERVICE_CMD_PKG__` below), not a shippable artifact name.
   - `__VERSION_PKG__` — package (import path or `main`) holding `Version`/`GitSHA` string vars, e.g. `main` or `github.com/org/repo/internal/cli`. Find with `grep -rn "var Version" --include="*.go"`. If none exist, add them (default scope, CLI only).
   - `__BUNDLE_ID__` — reverse-DNS bundle identifier for macOS signing (e.g. `com.example.mytool`). Only needed if the signing tasks are kept; skip if they're deleted.
   - Service repos only: private module hosts for `GOPRIVATE` (e.g. `github.com/visdomtech`), the frontend directory if deploys are split, and which generated artifacts need drift guards in CI (OpenAPI spec, schema/migrations).
2. **Render `Taskfile.yml`**: copy `assets/Taskfile.yml` to the repo root, substitute `__BIN__`, `__CMD_PKG__`, `__VERSION_PKG__` (e.g. `sed -i '' 's|__BIN__|mytool|g' Taskfile.yml` on macOS), plus `__BUNDLE_ID__` when signing is kept.
3. **Render workflows**: copy `assets/github-workflows/*.yml` into `.github/workflows/`; substitute `__BIN__` in `release.yml` (checksum glob). For a service repo: skip `release.yml`, add `deploy.yml` from the **Service shape** section instead.
4. **Adapt**: library/multi-binary repos — point build/run/release tasks at the right packages; extra CI tools (bun, Docker) — add setup steps to `ci.yml` before `task ci`; CGo deps — uncomment/adjust the apt step in `release.yml`; no golangci-lint — remove `go:lint`.
5. **Verify**: run `task ci`; for a CLI confirm `task go:release` produces a binary in `dist/`. Lint workflows with `actionlint` (or `npx --yes yaml-lint .github/workflows/*.yml`).

### Optional adapt variants

**Local Linux cross-compile (purego):** when the project can build without CGo for Linux (e.g. robotgo files excluded under the `purego` build tag), add a cross-compile task alongside the native one:

```yaml
  go:release-linux:
    desc: Cross-compile for linux amd64 with purego tag
    cmds:
      - mkdir -p {{.DIST}}
      - CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -tags purego -trimpath -ldflags "{{.RELEASE_LDFLAGS}}" -o {{.DIST}}/{{.BIN}}-linux-amd64 ./__CMD_PKG__
```

**Frontend (bun):** for projects with a frontend SPA, add a `FRONTEND_DIR` var and frontend tasks:

```yaml
vars:
  FRONTEND_DIR: frontend/console

tasks:
  fe:install:
    desc: Install frontend dependencies
    dir: "{{.FRONTEND_DIR}}"
    cmds:
      - bun install

  fe:build:
    desc: Build frontend SPA
    dir: "{{.FRONTEND_DIR}}"
    cmds:
      - bun run build

  fe:dev:
    desc: Run frontend dev server
    dir: "{{.FRONTEND_DIR}}"
    cmds:
      - bun run dev

  fe:clean:
    desc: Clean frontend build output
    dir: "{{.FRONTEND_DIR}}"
    cmds:
      - rm -rf dist
```

Uncomment the `setup-bun` step in `ci.yml` to match.

## Version encoding pattern

CLI shape only — a service repo has no `--version` to stamp; the image tag carries its version (see **Service shape**).

Every binary bakes its version and git SHA in via ldflags, so an artifact always identifies itself instead of reporting an untagged `devel` build. Keep this intact when adapting:

```yaml
vars:
  GIT_SHA:
    sh: git rev-parse --short HEAD 2>/dev/null || echo unknown
  VERSION:
    sh: |
      if [ -f version.txt ]; then cat version.txt
      elif V=$(git describe --tags --abbrev=0 2>/dev/null); then echo "${V#v}"
      else echo 0.1.0
      fi
  LDFLAGS: >-
    -X __VERSION_PKG__.Version={{.VERSION}}
    -X __VERSION_PKG__.GitSHA={{.GIT_SHA}}
  RELEASE_VERSION: '{{.VERSION | default "dev"}}'
  RELEASE_LDFLAGS: -s -w -X __VERSION_PKG__.Version={{.RELEASE_VERSION}} -X __VERSION_PKG__.GitSHA={{.GIT_SHA}}
```

- Every `go:build`/`go:run`/`go:release*` command passes `-ldflags "{{.LDFLAGS}}"` (or `{{.RELEASE_LDFLAGS}}"` for releases).
- `__VERSION_PKG__` declares `var Version string` + `var GitSHA string`, wired into `--version` output.
- CI overrides the version by writing `version.txt` (not by exporting an env var — see **Known pitfalls**). `RELEASE_VERSION` falls back to `dev`.
- `-X` only injects into string vars — if the pattern is declined, drop the `-X` flags instead of guessing a package.
- Add `version.txt` to `.gitignore` so the CI scratch file is never accidentally committed — **but only for this CLI pattern**. With release-please `release-type: simple`, `version.txt` is the committed, release-please-owned version source and must NOT be gitignored.

## Service shape (container deploy)

Worked example: `/Users/jiangzhaohua/visdom/orcaagents`. A push to `main` builds a dev image tagged with the short SHA and bumps the dev GitOps repo; a `v*` tag (cut by release-please) builds a release image tagged with the version and bumps the prod GitOps repo. CI can't call a single `task ci` here — it composes named steps because drift guards and Docker image pre-pulls interleave with the test run.

### deploy.yml

```yaml
name: Deploy
on:
  push:
    branches: [main]
    tags: ['v*']
    paths-ignore: ['frontend/**']
permissions:
  contents: read
  id-token: write   # WIF OIDC token — no service-account key stored in CI
env:
  GAR_LOCATION: us-central1
  GAR_PROJECT: <gcp-project>
  IMAGE_NAME: <service-image>
jobs:
  deploy:
    runs-on: ubuntu-latest
    concurrency:
      group: deploy-${{ github.ref }}
      cancel-in-progress: true   # a newer push on the same ref supersedes
    steps:
      - uses: actions/checkout@v4
      - uses: google-github-actions/auth@v2
        with:
          workload_identity_provider: ${{ secrets.WIF_PROVIDER }}
          service_account: ${{ secrets.WIF_SERVICE_ACCOUNT }}
          token_format: access_token
      - run: gcloud auth configure-docker ${{ env.GAR_LOCATION }}-docker.pkg.dev --quiet
      - uses: ko-build/setup-ko@v0.8
      - name: Extract short SHA
        id: sha
        if: ${{ !startsWith(github.ref, 'refs/tags/') }}
        run: echo "short_sha=$(git rev-parse --short HEAD)" >> "$GITHUB_OUTPUT"
      - name: Publish to Dev
        if: ${{ !startsWith(github.ref, 'refs/tags/') }}
        env:
          KO_DOCKER_REPO: ${{ env.GAR_LOCATION }}-docker.pkg.dev/${{ env.GAR_PROJECT }}/dev/${{ env.IMAGE_NAME }}
        run: ko build --bare --tags=${{ steps.sha.outputs.short_sha }} ./__SERVICE_CMD_PKG__
      - name: Publish to Release
        if: ${{ startsWith(github.ref, 'refs/tags/') }}
        env:
          KO_DOCKER_REPO: ${{ env.GAR_LOCATION }}-docker.pkg.dev/${{ env.GAR_PROJECT }}/release/${{ env.IMAGE_NAME }}
        run: ko build --bare --tags=${{ github.ref_name }} ./__SERVICE_CMD_PKG__
```

- **ko beats a Dockerfile**: `ko build --bare` compiles the Go package itself — no Dockerfile or buildx to maintain. The image tag is the version stamp; nothing is ldflags-injected.
- **Separate dev vs release Artifact Registry repos**: dev images are immutable per-push SHAs; prod pulls only semver-tagged release images, so rollback is a tag bump.
- **Deploy by bumping a GitOps revision**, not `kubectl apply` — after publishing, start the cluster's Tekton bump task and let GitOps reconcile:

```yaml
      - name: Deploy to dev via Tekton
        if: ${{ !startsWith(github.ref, 'refs/tags/') }}
        run: |
          tkn task start gh-bump-pkg-revision --use-param-defaults -n ttcd \
            --param PKG_NAME="<app>" --param REPO_NAME=dev-deployments \
            --param REVISION="${{ steps.sha.outputs.short_sha }}" \
            --param SETTER_NAME=setters --param PR_ONLY=false --showlog
```

  Prod repeats it with `REPO_NAME=prod-deployments` and `REVISION=${{ github.ref_name }}`.

### CI steps a service repo needs

Beyond the CLI template's `task ci`:

- **Private modules** — set `GOPRIVATE` and authenticate git with a bot token before any go command, or `go build` fails on private imports with an opaque auth error:

```yaml
    env:
      GOPRIVATE: github.com/<org>
      GH_TOKEN: ${{ secrets.BOT_CICD }}
    steps:
      # first step, before any go command:
      - name: Setup Go Private Module
        run: gh auth setup-git
```

- **Drift guards as named steps** — anything generated must be re-checkable in CI: `task openapi:check` (regenerate and diff against the committed spec), `task schemachecker:check` (committed `schema/` vs `migrations/`), `atlas migrate hash`/`validate`.
- **Pin system clients** when the runner's build differs from the server's major — wrap `pg_dump` in a container so client and server versions always match:

```yaml
      - name: Install pg_dump 17 wrapper
        run: |
          docker pull postgres:17.5-alpine
          mkdir -p ~/.local/bin
          cat << 'WRAPPER' > ~/.local/bin/pg_dump
          #!/bin/sh
          exec docker run --rm --network host -v "$PWD:$PWD" -w "$PWD" \
            -e PGPASSWORD -e PGUSER -e PGDATABASE -e PGHOST -e PGPORT -e PGSSLMODE \
            postgres:17.5-alpine pg_dump "$@"
          WRAPPER
          chmod +x ~/.local/bin/pg_dump
          echo "$HOME/.local/bin" >> "$GITHUB_PATH"
```

- **Pre-pull testcontainers images** in parallel before the first container launch, or cold pulls eat the job timeout:

```yaml
      - run: |
          docker pull gcr.io/google.com/cloudsdktool/google-cloud-cli:emulators &
          docker pull fsouza/fake-gcs-server &
          docker pull postgres:17.5 &
          docker pull testcontainers/ryuk:0.14.0 &
          wait
```

- **Compile the tagged e2e tree** — see **Known pitfalls**, and pair `task e2e` with `go vet -tags e2e ./tests/e2e/...`.

### Service Taskfile tasks

`local` dev trio, migration/OpenAPI tasks, and an e2e lifecycle that cleans up after itself:

```yaml
env:
  GOPRIVATE: github.com/<org>

tasks:
  localbe:
    desc: Run local dev server
    cmds:
      - go run -tags local cmd/localdev/local.go web -port 8080 api ...
  localfe:
    dir: frontend/<app>
    cmds: [bun run local]
  local:
    desc: Run backend and frontend together
    deps: [localfe, localbe]

  openapi:
    cmds: [go run ./cmd/openapi-gen -out docs/openapi.yaml]
  openapi:check:   # CI drift guard
    cmds: [go run ./cmd/openapi-gen -check docs/openapi.yaml]

  atlas:hash:      # run after adding/editing files under migrations/
    cmds: [atlas migrate hash --env local]
  atlas:validate:
    cmds: [atlas migrate validate --env local]

  e2e:
    cmds:
      - defer: { task: e2e:stop-server }   # runs even when tests fail
      - task: e2e:start-server              # build ./cmd/e2eserver, background it, PID to /tmp
      - task: e2e:wait-for-server           # poll healthz up to 180s, dump server logs on timeout
      - go test -race -tags e2e -count=1 -v ./tests/e2e/...
```

- The e2e server is a dedicated `cmd/e2eserver` main that writes a JSON file (base URL handshake); the waiter polls it, then probes health — don't have the test process manage its own server port.
- `atlas.hcl` pins a `docker://postgres/<major>/dev` image per env so the migration dev DB always matches the server version.
- Composite `ci` (build → lint → test) and `modupdate` tasks carry over unchanged from the CLI template.

## Conventions to preserve

- `ci`/`default` tasks run build → vet → test (`-race -count=1`); workflows call only `task ci` (CLI shape; the service shape composes named steps — see above).
- Release flow: tag push `v*` → per-OS matrix (each runs `task go:release`) → merge artifacts → `sha256sum` checksums → `softprops/action-gh-release`.
- `release-please.yml` needs a `RELEASE_PAT` secret (a PAT, not `GITHUB_TOKEN`) so its tag pushes trigger the Release workflow — tell the user to create it. With `release-type: simple` (no manifest), release-please bumps the **committed** `version.txt` and tags `v<version>` — see **Known pitfalls**.
- Release builds are **native, not cross-compiled**: no `CGO_ENABLED=0`/`GOOS`/`GOARCH` overrides. The single `go:release` task runs on each matrix runner with CGo enabled, naming the artifact with go-task's built-in `{{OS}}`/`{{ARCH}}`. This keeps CGo dependencies (e.g. robotgo, sqlite) buildable — cross-compiling CGo needs per-target toolchains and is not worth it. If the project needs C libraries, install them on the runner (see the commented apt step in `release.yml`).
- The generic `go:release` task does **not** append `.exe` on Windows — the artifact is named `bin-windows-amd64` (not `.exe`). If Windows users need a `.exe` suffix, add a `go:release-windows` task that overrides the output name.
- Keep `-trimpath` and `-s -w` in release builds for reproducible, stripped binaries.
- **Split frontend and Go CI with paired path filters**: the backend workflow carries `paths-ignore: frontend/**` and a dedicated frontend workflow carries `paths: frontend/<app>/**` (plus `defaults.run.working-directory: frontend/<app>`). Without the pair, frontend-only pushes re-run the whole Go pipeline and vice versa.
- Set the Go version from `go-version-file: go.mod`, never a hardcoded `go-version` pin — a pin silently drifts from the module's real requirement.

## macOS code signing (optional)

The template includes self-signed codesign tasks, gated with `platforms: [darwin]` so they no-op off macOS:

- `task sign:cert` — one-time setup: generates a self-signed code-signing certificate (OpenSSL, `-legacy` PKCS#12 for OpenSSL 3.x), imports it into the login Keychain, and marks it trusted. Identity name comes from `SIGN_IDENTITY` (default `MyLocalCodeSign`).
- `task sign` — wraps a binary (`SIGN_BIN=path/to/bin`, default `dist/__BIN__-{{OS}}-{{ARCH}}`) in a `.app` bundle (`SIGN_APP`, default `dist/<bin>.app`): rebuilds `Contents/MacOS` + `Contents/Info.plist` (bundle ID from `__BUNDLE_ID__`, version from `RELEASE_VERSION`), lints the plist with `plutil`, then codesigns the **bundle** and verifies with `--deep --strict`.
- `task go:release:signed` — builds the release binary and signs it in one step.

Signing is a single bundle-level `codesign` with no `--deep` and no manual signing of the binary inside: codesigning a bundle automatically signs its primary executable (`CFBundleExecutable`). Only add an inside-out step (nested code first, bundle last) if the bundle later gains helpers, dylibs, or frameworks.

This is **local trust only**: a stable self-signed identity keeps TCC permissions (Accessibility, screen recording, etc.) attached across rebuilds and silences "damaged app" complaints on your own machine. Note the TCC identity is now the **bundle**, not the raw binary — permissions previously granted to the binary path attach to the `.app` and may need re-granting once. This does **not** pass Gatekeeper on other machines — distribution needs an Apple Developer ID certificate plus notarization, which is out of scope for these tasks. If the project doesn't need signing, delete the three tasks and the `SIGN_IDENTITY` var (then `__BUNDLE_ID__` needs no substitution).

## Known pitfalls

### Windows runners default to PowerShell

GitHub Actions `windows-latest` uses PowerShell as the default shell. Bash syntax (`export`, `${VAR#prefix}`, `source`, etc.) fails with `"The term 'export' is not recognized"`. Every `run:` step that uses bash syntax **must** declare `shell: bash` explicitly — Git Bash ships on all GitHub-hosted Windows runners.

### VERSION env var does not reach the Taskfile

The Taskfile computes its own `VERSION` variable via `sh:` at parse time, before any env override takes effect. Setting `VERSION` as a step-level `env:` var does **not** propagate into `RELEASE_LDFLAGS`. The correct override path is the `version.txt` file, which the Taskfile checks first in its resolution order:

```yaml
# ✅ Correct — writes to the file the Taskfile reads
- run: |
    echo "${VERSION#v}" > version.txt
    task go:release
  shell: bash

# ❌ Wrong — export has no effect on Taskfile vars, and bash syntax breaks on Windows
- run: |
    export VERSION="${VERSION#v}"
    task go:release
```

Resolution order: `version.txt` → latest git tag (`git describe`) → fallback `0.1.0`. Add `version.txt` to `.gitignore` so it is never accidentally committed — unless release-please `release-type: simple` owns it, in which case it must stay committed.

### GITHUB_TOKEN events don't chain-trigger workflows

A workflow run (or tag push) made with the default `GITHUB_TOKEN` never fires other workflows. So release-please cutting `v1.2.3` with `GITHUB_TOKEN` will **not** trigger the `on: push: tags: v*` deploy/release job. Use `RELEASE_PAT` (a PAT) in `release-please.yml` when downstream jobs must react to the tag; if it stays on `GITHUB_TOKEN`, prod releases deploy by manual re-run/dispatch — say so to the user instead of leaving a silently dead trigger.

### Build-tagged tests are invisible to default CI

`go build ./...`, `go vet ./...` and `go test ./...` all skip files behind `//go:build e2e`. A green `task ci` says nothing about `tests/e2e/` compiling or passing. CI must run the tagged tree explicitly: `task e2e` (which runs `go test -tags e2e`) plus `go vet -tags e2e ./tests/e2e/...`.

## Resources

- `assets/Taskfile.yml` — go-task template (`go:build`, `go:install`, `go:test`, `go:test:cover`, `go:vet`, `go:lint`, `go:fmt`, `go:tidy`, `go:run`, `go:release`, `go:release:signed`, `go:clean`, macOS `sign`/`sign:cert`, plus `modupdate`, `ci`, `default`). Single generic `go:release` task builds natively with CGo enabled, using go-task's built-in `{{OS}}`/`{{ARCH}}` vars; `sign` wraps the binary in a `.app` bundle and codesigns the bundle. Contains `__BIN__`, `__CMD_PKG__`, `__VERSION_PKG__`, `__BUNDLE_ID__` placeholders.
- `assets/github-workflows/ci.yml` — CI on non-main and non-release-please pushes; setup-go with token for rate limits + go-task, optional commented bun setup, runs `task ci`.
- `assets/github-workflows/release.yml` — tag-triggered per-OS matrix release (single `task go:release` on each native runner); contains a `__BIN__` placeholder and a commented Linux apt step for CGo system deps.
- `assets/github-workflows/release-please.yml` — release-please on main; needs `RELEASE_PAT` secret.
- The service shape has no `assets/` template yet — copy `deploy.yml` and the CI/Taskfile snippets from `/Users/jiangzhaohua/visdom/orcaagents`, the worked example: Taskfile with atlas/openapi/e2e tasks, `ci.yml` with private-module + drift-guard + testcontainers steps, `deploy.yml` with ko + Artifact Registry + Tekton GitOps bumps, release-please `simple` over a committed `version.txt`.
