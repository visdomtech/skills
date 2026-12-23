# Template Files

Exact file contents for scaffolding a Doublefin frontend project. Replace `{PROJECT_NAME}`, `{HEADING}`, `{BODY}`, `{PREFIX}`, `{DEV_PORT}`, and `{API_PORT}` with user values.

## package.json

```json
{
  "name": "{PROJECT_NAME}",
  "private": true,
  "version": "0.1.0",
  "type": "module",
  "engines": {
    "node": ">=24.18.0"
  },
  "scripts": {
    "dev": "vite",
    "build": "tsc -b && vite build",
    "preview": "vite preview",
    "test": "vitest run --passWithNoTests",
    "test:watch": "vitest watch --passWithNoTests",
    "lint": "eslint src",
    "lint:fix": "eslint src --fix",
    "typecheck": "tsc --noEmit",
    "format": "prettier --write src",
    "format:check": "prettier --check src"
  },
  "dependencies": {
    "@doublefin/orca-ui": "^0.5",
    "@emotion/react": "^11.13.0",
    "@emotion/styled": "^11.13.0",
    "@fontsource-variable/inter": "^5.3.0",
    "@fontsource-variable/space-grotesk": "^5.3.0",
    "@mui/icons-material": "^9",
    "@mui/material": "^9",
    "@tanstack/react-query": "^5.62.0",
    "react": "^19.3.0",
    "react-dom": "^19.3.0",
    "react-router": "^8"
  },
  "devDependencies": {
    "@eslint/js": "^9.17.0",
    "@testing-library/jest-dom": "^6.6.0",
    "@testing-library/react": "^16.1.0",
    "@testing-library/user-event": "^14.5.0",
    "@types/react": "^19.0.0",
    "@types/react-dom": "^19.0.0",
    "@typescript-eslint/eslint-plugin": "^8.18.0",
    "@typescript-eslint/parser": "^8.18.0",
    "@typescript/native": "npm:typescript@^7.0.2",
    "@vitejs/plugin-react": "^4.3.0",
    "eslint": "^9.17.0",
    "eslint-config-prettier": "^9.1.0",
    "eslint-import-resolver-typescript": "^4.4.5",
    "eslint-plugin-import": "^2.31.0",
    "eslint-plugin-react-hooks": "^5.1.0",
    "eslint-plugin-react-refresh": "^0.4.0",
    "eslint-plugin-unicorn": "^56.0.0",
    "globals": "^15.14.0",
    "jsdom": "^25.0.0",
    "prettier": "^3.4.0",
    "typescript": "npm:@typescript/typescript6@^6.0.2",
    "vite": "^6.0.0",
    "vitest": "^2.1.0"
  }
}
```

## .gitignore

```
# Dependencies
node_modules/

# Build output
dist/
build/
tsconfig.tsbuildinfo

# Environment
.env
.env.local
.env.development
.env.production
.env.staging
.env.*.local

# IDE
.vscode/
.idea/

# OS
.DS_Store

# Test coverage
coverage/

# Dev HTTPS certs (mkcert)
localhost*.pem
```

## .prettierrc

```json
{
  "semi": true,
  "trailingComma": "es5",
  "singleQuote": false,
  "printWidth": 120,
  "tabWidth": 2
}
```

## tsconfig.json

```json
{
  "compilerOptions": {
    "target": "ES2022",
    "useDefineForClassFields": true,
    "lib": ["ES2022", "DOM", "DOM.Iterable"],
    "module": "ESNext",
    "skipLibCheck": true,
    "moduleResolution": "bundler",
    "allowImportingTsExtensions": true,
    "isolatedModules": true,
    "moduleDetection": "force",
    "noEmit": true,
    "jsx": "react-jsx",
    "strict": true,
    "noUnusedLocals": true,
    "noUnusedParameters": true,
    "noFallthroughCasesInSwitch": true,
    "forceConsistentCasingInFileNames": true,
    "resolveJsonModule": true,
    "allowSyntheticDefaultImports": true,
    "esModuleInterop": true,
    "paths": {
      "~/*": ["./src/*"]
    }
  },
  "include": ["src/**/*"],
  "exclude": ["node_modules", "dist"]
}
```

**Critical**: no `baseUrl` (removed in TS 7, error TS5102). Paths are relative with `./` prefix (TS5090).

## vite.config.ts

```ts
import { existsSync, readFileSync } from "fs";
import { resolve } from "path";

import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

const keyPath = resolve(__dirname, "localhost-key.pem");
const certPath = resolve(__dirname, "localhost.pem");

function resolveHttps(command: string) {
  if (command === "build" || process.env.CI === "true") {
    return undefined;
  }
  return existsSync(keyPath) && existsSync(certPath)
    ? { key: readFileSync(keyPath), cert: readFileSync(certPath) }
    : undefined;
}

export default defineConfig(({ command }) => ({
  base: process.env.CDN_BASE_URL || "/",
  plugins: [react()],
  resolve: {
    alias: [{ find: "~", replacement: resolve(__dirname, "src") }],
  },
  server: {
    port: {DEV_PORT},
    // TODO: server.https is deprecated in Vite 6; migrate to @vitejs/plugin-basic-ssl when ready
    https: resolveHttps(command),
    proxy: {
      "^/api/.*": {
        changeOrigin: true,
        target: process.env["DF_API_TARGET"] || "http://localhost:{API_PORT}",
      },
    },
  },
  build: {
    target: "esnext",
    outDir: resolve(__dirname, "dist"),
    sourcemap: "hidden",
    emptyOutDir: true,
    rollupOptions: {
      output: {
        manualChunks: {
          vendor: ["@mui/material", "@mui/icons-material", "@doublefin/orca-ui"],
        },
      },
    },
  },
}));
```

## eslint.config.js

```js
import js from "@eslint/js";
import tseslint from "@typescript-eslint/eslint-plugin";
import tsparser from "@typescript-eslint/parser";
import importPlugin from "eslint-plugin-import";
import reactHooks from "eslint-plugin-react-hooks";
import reactRefresh from "eslint-plugin-react-refresh";
import unicornPlugin from "eslint-plugin-unicorn";
import prettierConfig from "eslint-config-prettier";
import globals from "globals";

export default [
  js.configs.recommended,
  prettierConfig,
  {
    ignores: ["dist/**", "node_modules/**", "coverage/**"],
  },
  {
    files: ["**/*.ts", "**/*.tsx"],
    languageOptions: {
      parser: tsparser,
      parserOptions: {
        project: true,
        ecmaVersion: 2022,
        sourceType: "module",
        ecmaFeatures: { jsx: true },
      },
      globals: {
        ...globals.browser,
        ...globals.node,
        ...globals.es2022,
      },
    },
    plugins: {
      "@typescript-eslint": tseslint,
      import: importPlugin,
      unicorn: unicornPlugin,
      "react-hooks": reactHooks,
      "react-refresh": reactRefresh,
    },
    settings: {
      "import/extensions": [".js", ".ts", ".tsx"],
      "import/parsers": { "@typescript-eslint/parser": [".ts", ".tsx"] },
      "import/resolver": { typescript: {} },
    },
    rules: {
      ...tseslint.configs["recommended-type-checked"].rules,
      ...tseslint.configs["stylistic-type-checked"].rules,
      ...reactHooks.configs.recommended.rules,
      "react-refresh/only-export-components": ["warn", { allowConstantExport: true }],
      eqeqeq: ["error", "always"],
      "object-shorthand": ["error", "always"],
      "prefer-template": "error",
      curly: "error",
      "no-console": "error",
      "padded-blocks": ["error", "never"],
      semi: ["error", "always"],
      "no-unused-vars": "off",
      "unicorn/no-for-loop": "error",
      "unicorn/explicit-length-check": "error",
      "unicorn/prefer-array-find": "error",
      "unicorn/prefer-includes": "error",
      "unicorn/prefer-string-slice": "error",
      "unicorn/no-null": "error",
      "import/order": [
        "error",
        {
          groups: ["builtin", "external", "internal", "parent", "sibling", "index"],
          pathGroups: [{ pattern: "~/**", group: "internal" }],
          pathGroupsExcludedImportTypes: ["builtin"],
          alphabetize: { order: "asc", caseInsensitive: true },
          "newlines-between": "never",
        },
      ],
      "import/named": "off",
      "import/no-duplicates": "error",
      "import/newline-after-import": "error",
      "import/namespace": "off",
      "import/no-unresolved": "off",
      "@typescript-eslint/no-empty-object-type": "off",
      "@typescript-eslint/no-unsafe-function-type": "error",
      "@typescript-eslint/no-wrapper-object-types": "error",
      "@typescript-eslint/no-floating-promises": "off",
      "@typescript-eslint/prefer-nullish-coalescing": "off",
      "@typescript-eslint/no-unsafe-assignment": "off",
      "@typescript-eslint/no-unsafe-return": "off",
      "@typescript-eslint/no-unsafe-argument": "off",
      "@typescript-eslint/no-unsafe-member-access": "off",
      "@typescript-eslint/no-unsafe-call": "off",
      "@typescript-eslint/no-misused-promises": "off",
      "@typescript-eslint/require-await": "off",
      "@typescript-eslint/no-explicit-any": "error",
      "@typescript-eslint/no-unused-vars": [
        "error",
        {
          args: "all",
          argsIgnorePattern: "^_",
          caughtErrors: "all",
          caughtErrorsIgnorePattern: "^_",
          destructuredArrayIgnorePattern: "^_",
          varsIgnorePattern: "^_",
          ignoreRestSiblings: true,
        },
      ],
      "no-restricted-syntax": [
        "error",
        {
          selector: "TSEnumDeclaration[const=true]",
          message: "Don't declare const enums. They are not supported by Esbuild.",
        },
      ],
    },
  },
  {
    files: ["**/*.test.ts", "**/*.test.tsx", "**/tests/**/*.ts", "**/tests/**/*.tsx"],
    languageOptions: {
      parserOptions: { project: null, program: null },
      globals: {
        ...globals.browser,
        describe: "readonly",
        it: "readonly",
        expect: "readonly",
        beforeEach: "readonly",
        afterEach: "readonly",
        beforeAll: "readonly",
        afterAll: "readonly",
        vi: "readonly",
      },
    },
    rules: {
      ...Object.fromEntries(
        Object.keys(tseslint.configs["recommended-type-checked"].rules).map((r) => [r, "off"]),
      ),
      ...Object.fromEntries(
        Object.keys(tseslint.configs["stylistic-type-checked"].rules).map((r) => [r, "off"]),
      ),
      "unicorn/consistent-function-scoping": "off",
    },
  },
];
```

## index.html

```html
<!DOCTYPE html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <link rel="icon" type="image/svg+xml" href="/favicon.svg" />
    <title>{HEADING}</title>
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/src/main.tsx"></script>
  </body>
</html>
```

## main.tsx

```tsx
import "@fontsource-variable/inter";
import "@fontsource-variable/space-grotesk";
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { App } from "./App";

const container = document.getElementById("root");
if (!container) {
  throw new Error("Root element not found");
}

const root = createRoot(container);
root.render(
  <StrictMode>
    <App />
  </StrictMode>,
);
```


## color-utils.ts

```ts
// -- Shared color utilities for the Liquid Glass theme -------------------------

export function hexToRgb(hex: string): [number, number, number] {
  const h = hex.replace(/^#/, "");
  if (h.length !== 6 || !/^[0-9a-fA-F]{6}$/.test(h)) {
    return [0, 0, 0];
  }
  return [
    parseInt(h.slice(0, 2), 16),
    parseInt(h.slice(2, 4), 16),
    parseInt(h.slice(4, 6), 16),
  ];
}

export function rgbToHex(r: number, g: number, b: number): string {
  const clamp = (v: number) => Math.max(0, Math.min(255, Math.round(v)));
  return `#${clamp(r).toString(16).padStart(2, "0")}${clamp(g).toString(16).padStart(2, "0")}${clamp(b).toString(16).padStart(2, "0")}`;
}

export function darkenHex(hex: string, amount: number): string {
  const [r, g, b] = hexToRgb(hex);
  return rgbToHex(r - amount, g - amount, b - amount);
}

export function lightenHex(hex: string, amount: number): string {
  const [r, g, b] = hexToRgb(hex);
  return rgbToHex(r + amount, g + amount, b + amount);
}

export function hexToRgba(hex: string, alpha: number): string {
  const [r, g, b] = hexToRgb(hex);
  const a = Math.max(0, Math.min(1, alpha));
  return `rgba(${r},${g},${b},${a})`;
}

export function hexToRgbStr(hex: string): string {
  const h = hex.replace(/^#/, "");
  if (h.length !== 6 || !/^[0-9a-fA-F]{6}$/.test(h)) {
    return "0,0,0";
  }
  return `${parseInt(h.slice(0, 2), 16)},${parseInt(h.slice(2, 4), 16)},${parseInt(h.slice(4, 6), 16)}`;
}
```

## App.tsx

```tsx
import { AmbientBackground, GlassCard } from "@doublefin/orca-ui";
import Box from "@mui/material/Box";
import Button from "@mui/material/Button";
import CircularProgress from "@mui/material/CircularProgress";
import CssBaseline from "@mui/material/CssBaseline";
import Typography from "@mui/material/Typography";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import React, { Suspense, useState } from "react";
import type { ErrorInfo } from "react";
import { BrowserRouter, Route, Routes } from "react-router";
import { LiquidThemeProvider } from "./theme/LiquidThemeContext";

/** Catches chunk-load and render errors, offering a retry prompt.
 *  Integrate with Sentry (or similar) by uncommenting the captureException call. */
class ErrorBoundary extends React.Component<
  { children: React.ReactNode },
  { hasError: boolean; errorKey: number }
> {
  constructor(props: { children: React.ReactNode }) {
    super(props);
    this.state = { hasError: false, errorKey: 0 };
  }

  static getDerivedStateFromError(): { hasError: boolean } {
    return { hasError: true };
  }

  override componentDidCatch(error: Error, info: ErrorInfo) {
    // eslint-disable-next-line no-console
    console.error("ErrorBoundary caught:", error, info);
    // TODO: integrate error tracking — e.g. Sentry.captureException(error, { extra: info });
  }

  override render() {
    if (this.state.hasError) {
      return (
        <Box
          sx={{
            display: "flex",
            flexDirection: "column",
            alignItems: "center",
            justifyContent: "center",
            minHeight: "100vh",
            gap: 2,
          }}
        >
          <Typography>Something went wrong loading the page.</Typography>
          <Button
            variant="contained"
            onClick={() =>
              this.setState((prev) => ({ hasError: false, errorKey: prev.errorKey + 1 }))
            }
          >
            Try Again
          </Button>
          <Button variant="outlined" onClick={() => window.location.reload()}>
            Reload Page
          </Button>
        </Box>
      );
    }
    return <React.Fragment key={this.state.errorKey}>{this.props.children}</React.Fragment>;
  }
}

function Landing() {
  return (
    <Box
      sx={{
        position: "relative",
        minHeight: "100vh",
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        p: 3,
      }}
    >
      <AmbientBackground />
      <GlassCard padding={5} borderRadius={3} sx={{ maxWidth: 640, width: "100%" }}>
        <Typography variant="h1" sx={{ mb: 2 }}>
          {HEADING}
        </Typography>
        <Typography variant="body1" color="text.secondary">
          {BODY}
        </Typography>
      </GlassCard>
    </Box>
  );
}

export function App() {
  const [queryClient] = useState(
    () =>
      new QueryClient({
        defaultOptions: {
          queries: {
            staleTime: 30_000,
            retry: 1,
          },
        },
      }),
  );

  return (
    <LiquidThemeProvider>
      <QueryClientProvider client={queryClient}>
        <ErrorBoundary>
          <CssBaseline />
          <Suspense fallback={<CircularProgress sx={{ position: "fixed", top: "50%", left: "50%" }} />}>
            <BrowserRouter>
              <Routes>
                <Route index element={<Landing />} />
              </Routes>
            </BrowserRouter>
          </Suspense>
        </ErrorBoundary>
      </QueryClientProvider>
    </LiquidThemeProvider>
  );
}
```

## App.test.tsx

```tsx
// @vitest-environment jsdom
import { cleanup, render, screen } from "@testing-library/react";
import type { ReactNode } from "react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { App } from "~/App";

// orca-ui uses canvas APIs that jsdom doesn't support
vi.mock("@doublefin/orca-ui", () => ({
  AmbientBackground: () => <div data-testid="ambient-bg" />,
  GlassCard: ({ children }: { children: ReactNode }) => (
    <div data-testid="glass-card">{children}</div>
  ),
}));

afterEach(cleanup);

describe("App", () => {
  it("renders the landing heading", () => {
    render(<App />);
    expect(screen.getByText("{HEADING}")).toBeDefined();
  });

  it("renders the glass card and ambient background", () => {
    const { container } = render(<App />);
    expect(container.querySelector('[data-testid="glass-card"]')).toBeTruthy();
    expect(container.querySelector('[data-testid="ambient-bg"]')).toBeTruthy();
  });
});
```

**Important**: Import `ReactNode` as a type import (`import type { ReactNode }`), not `React.ReactNode`. The `React` namespace is not imported in test files. Also, import order matters — `@testing-library/react` before `react` type import. Run `bun run lint:fix` to auto-sort if unsure.

## Theme Files

Copy these four files from the canonical source at `/Users/jiangzhaohua/codes/visdom/docs.doublefin.com/src/theme/`:

### color-utils.ts

Copy verbatim. Shared hex/RGB color utilities with alpha clamping.

### liquid-presets.ts

Copy verbatim. Defines `LiquidPreset` interface and 3 presets: `LIQUID_METAL`, `SAGE_GREEN`, `CORPORATE_BLUE`.

### theme-liquid.ts

Copy verbatim. The `createLiquidTheme(preset)` factory producing the full MUI theme. Imports from `color-utils`.

### LiquidThemeContext.tsx

Copy with **one change**: replace the `STORAGE_KEY` constant:

```ts
const STORAGE_KEY = "{PREFIX}:liquid-theme-preset";
```

Convention: `doublefin:` (public site), `doublefin-console:` (console), `doublefin-docs:` (docs).

## AGENTS.md

Generate an AGENTS.md adapted to the project:

```markdown
# Frontend: {PROJECT_NAME}

{DESCRIPTION}

## Structure

[Tree matching the project layout]

## Tech Stack

[Table: React 19, MUI 9, Vite 6, orca-ui 0.5, react-query 5, react-router 8,
 Inter Variable, Space Grotesk Variable, TypeScript 7.0, vitest 2]

## TypeScript 7 Side-by-Side

[Alias table, tsc vs tsc6, cleanup path, tsconfig adaptations]

## Liquid Glass Theme

[Three files description, duplication rule, storage key: {PREFIX}:liquid-theme-preset]

## Scripts

[Command table: dev, build, test, lint, typecheck, format]

## HTTPS Setup (Optional)

[mkcert instructions]

## Rules

[CDN_BASE_URL, DF_API_TARGET proxy, ESLint rules summary]
```
