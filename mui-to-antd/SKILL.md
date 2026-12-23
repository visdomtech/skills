---
name: mui-to-antd
description: Migrate a large React app from @mui/material to Ant Design while keeping visual parity with the original MUI UI, or repair styling regressions introduced by such a migration. Use when replacing MUI with antd, building an antd compatibility layer that accepts MUI-style props and `sx`, comparing a migrated app against an MUI baseline deployment page by page, or debugging migrated forms, labels, chips, tabs, steppers, dialogs, pagination, tables and condition builders whose size, color, layout or behaviour drifted from the original.
---

# MUI → Ant Design migration with visual parity

## Core strategy: a compatibility layer, not a mechanical rewrite

Do not hand-rewrite hundreds of feature files. Insert one thin MUI-shaped layer over antd and let existing imports keep working:

| File | Responsibility |
| --- | --- |
| `src/shared/ui/antd-compat.tsx` | MUI-named exports (`TextField`, `Select`, `FormControl`, `Autocomplete`, `Dialog`, `Tabs`, `Stepper`, `ToggleButtonGroup`, `Pagination`, `TablePagination`, `Grid`, `Chip`, …) built on antd; keeps MUI prop names (`label`, `helperText`, `size="small"`, `value/onChange`, …) |
| `src/shared/ui/sx.ts` | Runtime `sx` → generated class compiler, injected once into a `<style>` tag |
| `src/theme/*.ts` | antd `ConfigProvider` theme: color/text/table/tag/button tokens |
| `src/index.css` | Global overrides that antd tokens cannot express (chip metrics, transitions, table typography) |

Rules of engagement:

1. Fix behaviour in the compat layer first; touch feature code only when the original semantics cannot be expressed there.
2. Never modify vendored UI packages (`@doublefin/orca-ui` etc.) to chase parity. Treat their row heights, paddings and prop surface as fixed; add page-level chrome around them instead.
3. **Keep shared components shared.** A page mock may invent a prettier pill, badge or tab; ship it through the existing shared component unless the whole app is changing. One page with a bespoke look is a regression, not a win.
4. Migrate in waves: (a) mechanical import swap, (b) theme tokens, (c) per-page labels, (d) tables and dialogs, (e) global sweeps. One commit per wave so a regression can be reverted alone.
5. Every commit message carries the measured before/after, not an adjective.

## The specificity ladder — learn this before writing any table CSS

`sx` emits `.lm-sx-x.lm-sx-x`, i.e. **(0,2,0)**. A nested selector such as `& .ant-table-thead > tr > th` compiles to `.lm-sx-x.lm-sx-x .ant-table-thead > tr > th` = **(0,3,2)**.

antd v6 wraps its generated hash class in `:where(...)`, which contributes **zero** weight, but it compounds component classes. Measured on the table:

```
:where(.css-…).ant-table-wrapper .ant-table.ant-table-small          → (0,4,0)
:where(.css-…).ant-table-wrapper .ant-table.ant-table-small … > th   → (0,4,2)
.lm-sx-x.lm-sx-x .ant-table-thead > tr > th                          → (0,3,2)   ← loses without !important
```

That is why a header rule declaring `padding: 14px 12px 10px`, `height: 72`, `background: transparent` rendered at antd's `8px`/`auto`, while the same rule's `font-size: 10px` applied: typography is emitted with `!important`, nothing else is.

Escalation order when a declaration is ignored:

1. `!important` on that one property. This is the normal tool for table chrome in this codebase, and it is cheaper than out-specifying antd's compound selectors.
2. Build a selector that genuinely outranks antd (`.ant-table-wrapper .ant-table.ant-table-small …`) — only when the structure is stable, because it silently breaks when antd changes the compound.
3. An **inline** style (rc-table writes `table-layout: auto` inline) can only be beaten with `!important`.

Never conclude "sx is broken" from a declaration that lost the cascade; read the computed value and the winning rule first.

## `sx` compiler semantics — memorize these

- Numeric `m/mt/mb/ml/mr/mx/my/p/pt/.../gap/borderRadius` are **×8** (MUI spacing unit 8). A literal `16` becomes `128px`.
- Numeric `border`/`outline` becomes `Npx solid`.
- Numeric `fontSize` is **pixels**, never spacing. Any helper that converts a font size must not multiply by 8 or 16 — this once produced a `13 → 208px` input.
- Numbers get `px` unless the property is in the compiler's `UNITLESS` allowlist. Unitless values outside that list must be **strings**: `WebkitLineClamp: "2"` compiles to `-webkit-line-clamp: 2`; `2` compiles to `2px` and silently no-ops — it did, unnoticed, on five pages before anyone measured the clamp. The allowlist already covers `opacity`, `zIndex`, `flex`, `order`, `lineHeight`; anything else unitless (`line-clamp`, `tab-size`, `animation-iteration-count`, `stroke-width`) must be a string or it becomes `Npx`.
- MUI-only nested selectors (`& .MuiInputBase-input`, `&.Mui-selected`, `& .MuiOutlinedInput-root`) are **dead** after migration. They do not throw — they silently stop applying and leave stale height/padding math in place. Grep the tree for `Mui` inside `sx` and rewrite or delete each occurrence.
- `color: "text.secondary"` compiles to `var(--lm-text-secondary)`, which is only defined under the theme provider (see *Design tokens are route-scoped*).

## Inline vs block: the highest-frequency regression class

MUI typography components were block-level. antd's `Typography.Text` renders a `<span>` — **inline**, so `mb`, `mt` and any "stacked" layout silently collapse:

- two "headings" that should be an intro and a sub-heading render as one run-on line;
- helper text sits beside the label instead of under it;
- a list row's label and value share one line and overflow;
- `mt: 3` on a confirmation prompt does nothing.

Rule: before adding spacing or stacking to `<Typography.Text>`, give it `display: "block"` (or put a `<span>` inside a flex column). The same family: `Alert message` built from two `Text`s, dialog intros, `ListItem` children that expect vertical flow.

## Form fields are the highest-risk interactive area

One anchor, one rule: every floating-label field is

```
[outer column, gap 4]
  [FIELD_LABEL — position:relative, font-size:13]
     span.mui-label        (absolute, top:50%, translateY(-50%))
     control               (antd Select / Input / Picker)
  [helper text]            ← outside the anchor
```

Why: the label is positioned at `50%` of its anchor. If helper text, bottom margins or anything else inflates the anchor, the label drifts half that amount. Two real regressions came from exactly this (`FormControl` helper inside the anchor; `Autocomplete` applying `mb:2` to the inner select as well as the wrapper).

- Apply layout `sx` (`mb`, `mt`, `width`, `flex`) to the **field wrapper only**. A component that also forwards `sx` to the inner antd control gets doubled margins and a mis-centered label.
- The label floats (`top:-7px`, white background, 12px) when: focused, has a value, or the control is a native date/time input. An empty outlined text field keeps the label centered inside, matching MUI.
- Native `date/time/datetime-local/month/week` inputs always paint their own format hint even when empty. Treat them as filled so the label always shrinks — suppressing `::placeholder` alone is not enough.
- Suppress the placeholder explicitly; antd does not do it when you draw your own label.
- `FormControl` context is worth keeping if feature code reads it, but never let it contribute layout.
- Control text is 13px, not antd's 16px default. Fixing the size in the compat `Select`/`TextField` (`inputVars(sx, small, 13)`) fixed every page at once; a `FormControl` should also force `& .ant-select { width: 100% }` so a select never collapses narrower than its field.

## Tables: budget the width, then pin the layout

A migrated table usually fails in one direction: declared widths are ignored, long identifiers win, and the table scrolls sideways while the name column is pushed off-screen. The sequence that fixes it:

1. **Read the live row text before designing the cell.** Feature code often has fewer fields than the mock assumes — a "department name" may exist only as a compound code (`701 - Administration - Exec`), so the cell has to split it rather than print a field that does not exist.
2. **Budget columns as percentages.** Sum to 100 across the real content width (measured 1073px at a 1361px viewport with a 252px rail; ~1100–1250px at 1440). Anything that does not fit ellipsizes; it never widens the table.
3. **Pin the layout.** rc-table writes `table-layout: auto` inline: `& table { table-layout: fixed !important }` plus `& td { overflow: hidden }`. The vendored `AdminTable` wrapper exposes no `tableLayout`/`scroll`/`rowClassName` props — page chrome goes in a wrapper `div` above it.
4. **Ellipsis per cell, not per table.** `td { overflow: hidden }` clips but does not ellipsize. Every text cell needs `overflow:hidden; text-overflow:ellipsis; white-space:nowrap` **and** a `title` for the tooltip. Block-level children need their own rule.
5. **Numbers and dates never break.** `white-space:nowrap` on money, codes and dates; right-align money with `font-variant-numeric: tabular-nums` and a small monospace currency suffix; when a date column is tight, split it into `Jan 1` over `2015`.

Column-shape decisions that actually buy width:

- drop a column whose value is constant on every row (a `Type` that is always `default`);
- fold code and email into the identity cell (name over `CODE · email`);
- show the cost centre only when it differs from the department;
- carry status as a **3px edge on the row** instead of another column: `td:first-child { position: relative }` plus an absolutely positioned span inside the first cell — the vendored table gives you no row hooks, and this needs none.

Header chrome:

- antd draws a 1px `::before` divider on every `th`; MUI does not — `& .ant-table-thead > tr > th::before { display: none }`.
- Header padding needs `!important` (see ladder). `background: transparent` and a hairline `border-bottom` reproduce the MUI header; micro-caps (10px / 700 / `0.06em`) read well on wide report tables.

Row actions:

- destructive icons should not be permanent: `opacity: 0` on a wrapper, `tr:hover … :focus-within` back to 1. An always-on red trash competes with the status signal; a hidden one must stay keyboard-reachable.

## Dialogs

antd 6 DOM is `.ant-modal > .ant-modal-container > .ant-modal-body` — there is **no** `.ant-modal-content` — and the body is a single scroll area. A tall dialog therefore scrolls its title away and can push the footer below the viewport (measured: footer `top = 757` in a 758px viewport).

MUI parity is three fixed parts: title, scrolling content, fixed actions. Express it on the body:

```
body      { display: flex; flex-direction: column; }
title / actions { flex: none; }
content   { overflow: auto; min-height: 0; }
```

Verify with rects, not screenshots: `actions.bottom <= innerHeight` and `title.top >= modal.top` at the smallest supported viewport.

Content rhythm that matches MUI: intro paragraphs and sub-headings are `display:block` with `margin-bottom:16px` / `8px`; a selectable template card is an outlined button that becomes a filled primary button when selected, `width:100%`, left-aligned, two lines (13/600 title over 12 monospace caption).

## Pagination

MUI `Pagination` counts **pages**, 1-based, `onChange(event, page)`. antd counts **rows**, also 1-based. A pass-through compat (`total={count}`, `current={page + 1}`, `onChange(next - 1)`) renders `ceil(pages / 10)` buttons and highlights one page ahead of the data, so clicking page 2 refetches page 1.

Compat contract: `total = count * fixedPageSize`, `pageSize` fixed, `showSizeChanger={false}`, `current={page}`, `onChange(page)`.

`TablePagination` is a **different** contract (`count` = rows, 0-based page, range label) and is implemented separately. Do not unify them; check which one a page imports before "fixing" it.

Functional check, not a visual one: click page 2, then assert the first row's text changed and the active item matches the data.

## Design tokens are route-scoped

`var(--lm-*)` (`--lm-text-secondary`, `--lm-hairline`, `--lm-accent`) only resolve under the theme provider. On routes without it the variable is **empty**, so `color: text.secondary` computes to the inherited colour, hairline borders disappear, and 450+ call sites degrade silently while every screenshot still "looks fine".

Diagnose before designing: `getComputedStyle(document.documentElement).getPropertyValue('--lm-text-secondary')` — an empty string means the token is not mounted on this route. Prefer antd's own `type="secondary"` there.

A global fallback in `index.css` changes the look of every page at once. Report it, decide it deliberately; never slip it into a page fix.

## Runtime traps

- rc-* transitions can **stop mid-flight**: a tab label stays highlighted, a floating label never shrinks, `.ant-spin-container` stays at `opacity: .5`. Diagnose with `el.getAnimations()`; fix by disabling that transition, not by fighting colours.
- the painter can **stall** after DOM mutations: computed styles and screenshots keep returning the previous value, and even `style.setProperty(..., 'important')` appears to do nothing. Force a repaint (`display:none` → read `offsetHeight` → restore) before measuring again, and never conclude "the fix didn't work" from a stalled frame.
- modals can stay invisible at `ant-zoom-appear-prepare` (`opacity: 0`). Inject `animation: none !important; opacity: 1 !important; transform: none !important` for `.ant-modal` **before** the screenshot; retrying the click does not help.

## Component mapping metrics that must match the MUI baseline

| Component | Parity contract |
| --- | --- |
| TextField / Select (small) | height = `fontSize × 1.4375 + 2 × padding-y` (13px / 8.5px → ~36px); derive from `sx["& .MuiInputBase-input"]` if present; a select inside a `FormControl` is `width: 100%` |
| Tabs | 40px high; `onChange` must hand back the original `value` (antd only gives the key) |
| Stepper | antd `Steps` is not clickable; delegate `onClick` per step to the original handler |
| Dialog | container padding 0 (antd adds 24px on top of MUI gutters); title `16px 24px` at 14/600, content `0 24 20`, actions padding 8; body is a flex column so the actions never leave the viewport |
| Tag / Chip | filled: 11px text, 22px high, radius 16, bg `rgba(59,130,246,0.1)`, text `#0f1729`; outlined: border `#b8c8e0`, transparent bg. `.ant-tag-filled` and `.ant-tag-outlined` need separate rules — one global `border-color: transparent` erases every outlined chip |
| ToggleButtonGroup | render as an outlined capsule, not separate antd buttons |
| Table | body 14px `rgba(0,0,0,.88)`; header same colour; fixed layout when the page budgets widths; no `th::before` rules; keep `.ant-spin-container` transitions disabled |
| Pagination | convert pages → rows; fixed page size; 1-based `current` |
| StatusPill (shared) | keep the app's pill even when a page mock shows a tinted one — the mock is a proposal for layout, not a new component |

## Verification loop (screenshots lie, geometry does not)

1. Run the app with HMR against the original MUI deployment (baseline) and log in to both.
2. Open the same route in two tabs of the built-in browser.
3. For pages: full-page screenshots side by side. For overlays (antd `Modal`, MUI `Dialog`): screenshots do **not** composite portals — measure DOM rects and computed styles instead.
4. Compare numbers, not impressions: label top vs control top, input `font-size`, chip height/width/radius/background, table header padding, first-column width, page count.
5. **States you cannot trigger are not verified.** Synthetic `hover()` in this runtime does not set CSS `:hover` (row tint and hover-only actions stay visually unchanged). Assert the emitted rule (`style[data-lm-sx]` text) and confirm once by hand; do not "fix" a hover style that was never actually exercised.
6. Functional probes for behaviour, not just style: switch a tab, page to 2, open a dialog, type into a confirmation field. A table that looks right but paginates to the wrong rows is still broken.
7. Sweep routes with one automated probe so a shared pattern is caught everywhere at once.
8. Gate every change with `lint:fix` → `typecheck` → `build`. When `bun` is unavailable, call `./node_modules/.bin/eslint|tsc|vite` directly. No frontend test suite; do not add tests.
9. Commit per theme with the measured before/after in the message.

Known-acceptable deltas: vendored-kit internals (row heights, header padding), icon glyph differences, viewport-width differences that make wide tables wrap earlier, and a shared pill that looks flatter than a mock that invented its own look.

## Recording what you learn

- The QA log for this migration is the commit history plus the probe output pasted into it. Append; never rewrite an earlier entry — the old numbers are the only record of what the regression was.
- When you deliberately deviate from the baseline — keeping the app's `StatusPill` instead of a mock's tinted one, leaving a route-scoped token alone, accepting an ellipsis instead of a wrap — write the reason where the next person will hit it (a comment at the call site or a line in the log). Undocumented deviations get "fixed" back in the next pass.
- If the deviation is architectural (a compat contract, a token strategy, keeping a vendored component untouched), it belongs in an ADR: context, decision, alternatives rejected, consequences.

## References

- **[references/pitfalls.md](references/pitfalls.md)** — catalog of real regressions: symptom → root cause → fix, with exact CSS/TS patterns. Read before touching labels, chips, tabs, tables, pagination or dialogs.
- **[references/parity-workflow.md](references/parity-workflow.md)** — browser comparison playbook, probe snippets for labels/chips/tables/dialogs/pagination, route sweep, and false-positive rules.
