---
name: scaffold-doublefin-frontend
description: Scaffolds a new Doublefin frontend project with Vite 6, React 19, MUI 9, TypeScript 7 side-by-side, Liquid Glass theme, ESLint 9, Vitest 2, and the full provider stack. Use when creating a new frontend app in the Doublefin ecosystem, or when the user asks to scaffold, bootstrap, or create a new Doublefin frontend project.
---

# Scaffold Doublefin Frontend

Scaffolds a production-grade Doublefin frontend SPA from a proven template. The output is a working project that installs, builds, lints, tests, and serves a branded landing page on port 3000.

## Prerequisites

Before starting, confirm with the user:

| Parameter | Example | Notes |
|-----------|---------|-------|
| **Project name** | `docs.doublefin.com` | Used in `package.json` `name` field |
| **localStorage prefix** | `doublefin-docs` | Theme preset storage key: `{prefix}:liquid-theme-preset` |
| **Landing heading** | `Doublefin Docs` | H1 text on the landing page |
| **Landing body copy** | `Technical documentation...` | Muted body text below heading |
| **Target directory** | Current workspace | Where to create the project |
| **API backend port** | `8080` | Default proxy target for `/api` |
| **Dev server port** | `3000` | Vite dev server port |

If the user doesn't specify, use sensible defaults and proceed.

## Architecture Overview

```
{project}/
├── src/
│   ├── main.tsx                  # Entry: fonts, StrictMode, createRoot
│   ├── App.tsx                   # Provider stack + Landing route
│   ├── App.test.tsx              # Smoke test (jsdom, orca-ui mocked)
│   └── theme/
│       ├── color-utils.ts        # Shared color utilities (hexToRgb, hexToRgba, etc.)
│       ├── liquid-presets.ts     # 3 Liquid Glass presets
│       ├── theme-liquid.ts       # createLiquidTheme() factory
│       └── LiquidThemeContext.tsx # Provider + hook + localStorage + CSS vars
├── index.html
├── vite.config.ts                # Port 3000, conditional HTTPS, /api proxy
├── eslint.config.js              # Flat config: ts-eslint, unicorn, import, react-hooks
├── tsconfig.json                 # TS 7 (no baseUrl, relative paths)
├── package.json                  # TS 7 side-by-side aliases
├── .gitignore
└── .prettierrc
```

### Tech Stack (pinned versions)

| Library | Version | Notes |
|---|---|---|
| React | ^19 | UI framework |
| MUI | ^9 | `@mui/material` + `@mui/icons-material` |
| Vite | ^6 | Build tool |
| `@doublefin/orca-ui` | ^0.5 | GlassCard, AmbientBackground (public npm) |
| `@tanstack/react-query` | ^5 | Data fetching |
| react-router | ^8 | Client-side routing |
| TypeScript | 7.0 native + 6.0 compat | Side-by-side (see below) |
| vitest | ^2 | Test runner + jsdom |
| ESLint | ^9 + typescript-eslint ^8 | Flat config |
| bun | Package manager | |

### TypeScript 7 Side-by-Side

TypeScript 7 ships a Go-native compiler with **no JS API**. typescript-eslint requires the TS 6 API. Use the official side-by-side setup:

```json
"devDependencies": {
  "typescript": "npm:@typescript/typescript6@^6.0.2",
  "@typescript/native": "npm:typescript@^7.0.2"
}
```

- `bunx tsc --version` → 7.0.x (used by `build` and `typecheck`)
- `bunx tsc6 --version` → 6.0.x (used by typescript-eslint)
- **Cleanup**: when typescript-eslint#10940 lands TS 7.1 support, drop aliases.

### tsconfig Adaptations for TS 7

- **No `baseUrl`** — removed in TS 7 (TS5102)
- **Relative paths**: `"~/*": ["./src/*"]` not `"~/*": ["src/*"]` (TS5090)

## Scaffolding Steps

Execute these phases in order. Commit after each phase.

### Phase 1: Foundation

Create config files that install, typecheck, and serve.

**Step 1.1: package.json** — see [templates.md](templates.md) §package.json

Key details:
- `"name"`: user's project name
- `"private": true`, `"type": "module"`, `"engines": { "node": ">=24.18.0" }`
- Scripts: `dev`, `build`, `preview`, `test`, `test:watch`, `lint`, `lint:fix`, `typecheck`, `format`, `format:check`
- Dependencies at reference versions (see table above)
- `globals` declared explicitly in devDependencies (reference omits it — fix that)

**Step 1.2: .gitignore** — see [templates.md](templates.md) §gitignore

Include `localhost*.pem` for mkcert dev certs and `.env.development`, `.env.production`, `.env.staging` for environment-specific configs.

**Step 1.3: .prettierrc** — see [templates.md](templates.md) §prettierrc

**Step 1.4: `bun install`** — verify no peer warnings, verify `tsc` → 7.x and `tsc6` → 6.x

**Step 1.5: tsconfig.json** — see [templates.md](templates.md) §tsconfig

**Step 1.6: vite.config.ts** — see [templates.md](templates.md) §vite

Key improvements over reference:
- HTTPS only when `localhost-key.pem` + `localhost.pem` exist (fresh clone safe)
- `base` from `CDN_BASE_URL` env var
- Vendor manual chunk: `@mui/material`, `@mui/icons-material`, `@doublefin/orca-ui`
- `sourcemap: "hidden"` for production (maps generated but not served)
- Deprecation comment on `server.https` (Vite 6 deprecated; migrate to `@vitejs/plugin-basic-ssl` when ready)

**Step 1.7: eslint.config.js** — see [templates.md](templates.md) §eslint

Copy verbatim from the reference template. Key rules: `no-console`, `eqeqeq`, `prefer-template`, unicorn plugins, type-aware ts-eslint.

**Step 1.8: index.html** — see [templates.md](templates.md) §index

Customize `<title>` to user's project name.

**Step 1.9: Verify** — `bun run typecheck` passes, `bun run dev` starts on port 3000

### Phase 2: App Entry + Theme

**Step 2.1: src/main.tsx** — see [templates.md](templates.md) §main

Font imports, StrictMode, createRoot with root element check.

**Step 2.2: Minimal src/App.tsx** — temporary placeholder

```tsx
import Box from "@mui/material/Box";
import CssBaseline from "@mui/material/CssBaseline";
import Typography from "@mui/material/Typography";

export function App() {
  return (
    <>
      <CssBaseline />
      <Box sx={{ display: "flex", alignItems: "center", justifyContent: "center", minHeight: "100vh" }}>
        <Typography variant="h2">{HEADING}</Typography>
      </Box>
    </>
  );
}
```

Verify: `bun run typecheck && bun run lint && bun run build` all pass.

**Step 2.3: Theme files** — copy from reference

Copy these four files from the canonical source at `docs.doublefin.com/src/theme/`:
- `color-utils.ts` — verbatim (shared hex/RGB utilities with alpha clamping)
- `liquid-presets.ts` — verbatim
- `theme-liquid.ts` — verbatim (imports from `color-utils`)
- `LiquidThemeContext.tsx` — change only `STORAGE_KEY` to `"{prefix}:liquid-theme-preset"`

**Step 2.4: Full App.tsx** — see [templates.md](templates.md) §app

Provider stack: `LiquidThemeProvider > CssBaseline > QueryClientProvider > ErrorBoundary > Suspense > BrowserRouter`

Single index route rendering `Landing` with `AmbientBackground` + `GlassCard` from orca-ui.

Key details:
- QueryClient created inside `App` via `useState` initializer (avoids module-level singleton issues with HMR/tests)
- ErrorBoundary offers "Try Again" (key-based remount — forces fresh module fetch for chunk errors) + "Reload Page" (full reload)
- CssBaseline inside ErrorBoundary for full error coverage
- Sentry integration placeholder comment in `componentDidCatch`
- CSS variables synced on `document.documentElement` via `useLayoutEffect` (synchronous, no flash)

Customize: heading text, body copy.

Verify: `bun run typecheck && bun run lint && bun run build` pass.

### Phase 3: Tests + Documentation

**Step 3.1: Smoke test** — see [templates.md](templates.md) §test

Use `// @vitest-environment jsdom` docblock. Mock `@doublefin/orca-ui` (canvas APIs break in jsdom). Use `afterEach(cleanup)` to prevent DOM leakage between tests. GlassCard mock should only extract `children` prop — do not spread non-DOM props onto the `<div>`.

Verify: `bun run test` passes.

**Step 3.2: AGENTS.md** — generate from [templates.md](templates.md) §agents

Adapt: project name, structure tree, storage key, description.

**Step 3.3: Full gate** — `bun run lint && bun run typecheck && bun run test && bun run build`

All four must pass clean.

**Step 3.4: Update todo.md** — mark all tasks complete, commit.

## Known Gotchas

| Issue | Cause | Fix |
|-------|-------|-----|
| `React is not defined` in test | JSX in mock uses `React.ReactNode` type | Import `type { ReactNode }` from `react` |
| Import order lint error | Type import placed before external import | Run `bun run lint:fix` to auto-sort |
| Multiple elements in test | StrictMode double-render + no cleanup | Add `afterEach(cleanup)` |
| `bun run dev` crashes on fresh clone | Missing `.pem` cert files | Use conditional HTTPS in vite.config.ts |
| `tsc` errors TS5102/TS5090 | `baseUrl` in tsconfig | Remove `baseUrl`, use relative `paths` |
| typescript-eslint fails | Bare TS 7 has no JS API | Use side-by-side aliases in package.json |

## HTTPS Setup (document in AGENTS.md)

```bash
mkcert -install              # one-time
mkcert localhost             # generates localhost.pem + localhost-key.pem
bun run dev                  # serves on https://localhost:3000
```

Both `.pem` files are in `.gitignore`.

## Template Reference

For exact file contents, see [templates.md](templates.md). Each section contains the verified, production-tested code ready to copy with minimal customization (project name, storage key, heading text).
