# Regression catalog: symptom → root cause → fix

Each entry is a failure actually hit while migrating a 240-file MUI app to antd. Check this list before debugging from scratch.

## 1. One input renders with an absurd font size (e.g. 208px) and a 300px height

Symptom: a value input in a condition builder is several hundred pixels tall; text invisible; sibling inputs normal.

Cause: the field-height helper converted an `sx` font size with the em→px factor:

```ts
// broken: numeric 13 treated as em → 13 × 16 = 208
const fs = input?.fontSize === undefined ? defaultFs : px(input.fontSize, 16);
```

Also present: a dead MUI selector `"& .MuiInputBase-input": { py: "5px", fontSize: 13 }` that never matches an antd input, so nothing corrects the inline style.

Fix: numeric font sizes are pixels.

```ts
const fs = input?.fontSize === undefined ? defaultFs : px(input.fontSize, 1);
```

Then delete/translate MUI selectors in the same `sx`. Verify computed `font-size` and rect height against the baseline (13px / 29px / 512px vs 515px in the reference case).

## 2. Floating label sits lower than the field (or under it)

Symptom: `FormControl`-wrapped select label is ~8px below the control; helper text appears above the label.

Three independent causes, all about the anchor:

1. **Helper text inside the label anchor.** The label is `top: 50%` of the anchor; anchor height = control 40 + helper 26 = 66, so label center lands at 33 instead of 20. Fix: anchor contains label + control only; helper is a sibling below.
2. **Layout margin on the control.** `sx={{ mb: 2 }}` applied to the select leaves `margin-bottom:16`, anchor height 48 for a 32px control → label center 24 instead of 16. Fix: apply layout sx to the field wrapper, never to the inner antd control. If the component applies `sx` in two places, remove it from the inner one.
3. **Label anchor omitted entirely** (helper positioned in normal flow). Fix: reintroduce `FIELD_LABEL` as a `position:relative` wrapper.

Measurement that proves the fix: `labelTop - controlTop ≈ 3..5` when centered, or `labelBottom <= controlTop + 10` when floated.

## 3. Date field shows its own `yyyy/mm/dd` hint under a centered label

Symptom: audit-log filters have overlapping text; the floating label never shrinks because the field looks empty.

Cause: native `datetime-local` paints a browser-internal placeholder regardless of `::placeholder` styling, and the empty-value check kept the label centered.

Fix: treat native date/time inputs as filled:

```ts
const isDateLike = /^(date|time|datetime-local|month|week)$/.test(String(props.type ?? ""));
const filled = hasValue || isDateLike;
```

## 4. Chips/tags look like raw text

Symptom: role lists render as plain strings; source pills lose their outline; some chips look flat.

Causes:
- antd `Tag` theme token `defaultBg` pointed at a transparent "glass" color, so filled tags had no background.
- No chip metrics: antd default `padding: 0 7px`, 12px font, 4px radius, margin-right 8.
- A blanket `.ant-tag { border-color: transparent }` erases outlined variants too.

Fix: match the measured MUI chip:

```css
.ant-tag { margin: 0; padding: 0 8px; font-size: 11px; line-height: 20px; border-radius: 16px; }
.ant-tag-filled { border-color: transparent; }
.ant-tag-outlined { border-color: #b8c8e0; background: transparent; }
```

```ts
Tag: { defaultBg: "rgba(59, 130, 246, 0.1)", defaultColor: "#0f1729" }
```

Targets measured from the MUI baseline: 11px text, 22px height, radius 16, filled bg `rgba(59,130,246,.1)`, text `#0f1729`, outlined border `#b8c8e0`, widths within ±2px.

## 5. Tab panels show blank when switching tabs

Symptom: antd `Tabs` renders, but clicking a tab shows an empty panel or the wrong panel.

Cause: the compat `Tabs` passed antd's `activeKey` (a stringified key) back to callers expecting the original enum/object value.

Fix: keep a key→value map and call `onChange(originalValue)`; never let antd string keys leak into feature state. Same class of bug: `Select` that returns `value` keys instead of the caller's objects — map back on change.

## 6. A tab label stays highlighted, a label never floats, a table stays at 50% opacity

Symptom: computed styles are stuck at an intermediate value; toggling classes does nothing.

Cause: rc-* CSS transitions in this runtime never finish (`el.getAnimations()` shows a running animation that persists).

Fix: remove the transition for that component:

```css
.ant-spin-container { transition: none !important; }
```

Apply the same remedy when the MUI-style label's `transition: all .15s` prevents the shrunk position from being reached.

## 7. Steps in a wizard do not switch when their icon is clicked

Cause: antd `Steps` items are display-only; MUI `StepButton` is interactive.

Fix: in the compat `Stepper`, attach the caller's `onClick`/`onStepClick` through `items[].onClick` and keep pointer cursor; verify by clicking each step and reading the active panel heading.

## 8. Dialog content is padded twice

Cause: antd `Modal` container has its own 24px padding, and migrated MUI `DialogContent`/`DialogTitle` carry `px:3 py:2` gutters.

Fix: zero the antd container padding and let MUI-style gutters be the only padding:

```css
.ant-modal-container { padding: 0; }
```

## 9. Autocomplete dropdown options all read "undefined"

Cause: options are domain objects; antd renders `label`/`value` but the compat layer forwarded the object without `getOptionLabel`, or keyed options by `option.value` which does not exist.

Fix: build option list with `{ value: keyOf(o), label: getOptionLabel(o) }`, keep a `Map` back to the original object, and key the select by the display value. Also never pass `sx` to the inner `Select` — only to the field wrapper (see #2.2).

## 10. Table text is too small / too light; header color differs

Cause: antd defaults 14px `rgba(0,0,0,.88)` for header only in some versions; the vendored table may set its own 13px.

Fix: pin both header and body to the MUI table spec globally:

```css
.ant-table-thead > tr > th, .ant-table-tbody > tr > td { font-size: 14px; color: rgba(0,0,0,0.88); }
```

Do not try to change row heights inside the vendored kit.

## 11. Profile/account menu has no labels and cannot be closed by clicking the trigger again

Cause: MUI `Menu` anchored to a button carries text items and toggles on the anchor; the antd dropdown was rebuilt as an icon-only list with internal open state, so a second click on the trigger is swallowed by the overlay.

Fix: keep the menu controlled (`open` state), render icon **and** text per item, and let the trigger toggle `open`; close on select and on outside click.

## 12. False positives that waste time

- **Portals are invisible to `screenshot()`**: antd `Modal`/MUI `Dialog`/dropdown overlays are appended outside the captured surface. Measure rects instead of claiming "modal is blank".
- **Baseline first paint is blank for 2–4s** (SPA + auth); wait 2500–4000ms before screenshotting, or you will compare against white.
- **Viewport width differs** (e.g. 1355 vs 1375): wide tables wrap one column earlier; this is not a style bug.
- **Data differs** between environments (2 users vs 7); compare geometry and computed styles, not row counts.
- **Icon glyphs differ** because icon sets changed; compare size/color/box, not the path data.
- **Vendored kit internals** (row height 85 vs 91, header cell padding) are out of scope; changing them fights the design system.

## 13. Your table CSS is silently ignored (padding, height, background) while `font-size` works

Symptom: a rule on `& .ant-table-thead > tr > th` sets `padding: 14px 12px 10px`, `height: 72`, `background: transparent`; the header renders with antd's `padding: 8px` and only the typography changed.

Cause: the cascade, not `sx`. Measured with `styleSheets` + `el.matches(sel)`:

```
:where(.css-dev-only-do-not-override-…).ant-table-wrapper .ant-table.ant-table-small   → (0,4,0)
:where(.css-dev-only-do-not-override-…).ant-table-wrapper .ant-table.ant-table-small … → (0,4,2)
.lm-sx-x.lm-sx-x .ant-table-thead > tr > th                                            → (0,3,2)  ← loses
```

`:where()` zeroes the hash class, but `.ant-table.ant-table-small` compounds into four classes, which beats the doubled `sx` class. `font-size` survived only because `sx` emits typography with `!important`.

Fix: `padding: "0 12px !important"` (or `"14px 12px 10px !important"`) on the specific property — normal for table chrome here. Out-specifying antd by copying `.ant-table.ant-table-small` into your selector works but breaks whenever antd changes the compound.

Diagnostic that settles it in one call: list every rule whose selector matches the cell and whose style declares the property, with `getPropertyPriority` and an estimated specificity. If your rule is simply below antd's, stop "fixing" the rule content.

## 14. An intro, a sub-heading and a caption render as one run-on line

Symptom: a dialog's three "paragraphs" sit side by side, or `margin-bottom` on a heading does nothing.

Cause: antd `Typography.Text` renders `<span>`; MUI `Typography` was a block (`<p>`/`<h6>`). `mb`/`mt` on an inline element are inert, and three inline siblings share one line.

Fix: `display: "block"` on each `Text` (or wrap in a flex column). This is the highest-frequency regression class in the migration — check it before adding any spacing to a `Text`.

## 15. The table ignores its declared widths and scrolls sideways

Symptom: 9 columns with widths declared, yet the table measures ~1430px in a ~1040px container, the name column is off-screen, and long emails/departments set the widths.

Cause: rc-table writes `table-layout: auto` **inline**, which beats any class-level `table-layout` and lets content override the `<col>` widths.

Fix:

```tsx
<div className={sx({ "& table": { tableLayout: "fixed !important" }, "& td": { overflow: "hidden" } })}>
  <AdminTable … />
</div>
```

Then verify the real widths: `[...document.querySelectorAll('th')].map(t => t.getBoundingClientRect().width)` must match the budget, and `table.getBoundingClientRect().width` must fit the container.

`td { overflow: hidden }` only clips. Each text cell still needs `overflow:hidden; text-overflow:ellipsis; white-space:nowrap` and a `title`, or the value is cut mid-word with no tooltip.

## 16. The migrated header shows vertical rules and a boxed look

Symptom: 1px vertical separators between header cells; the MUI baseline has none.

Cause: antd draws a divider with `.ant-table-thead > tr > th::before` (measured 1px × 16px, `#dbe4f0`).

Fix: `& .ant-table-thead > tr > th::before { display: none }`. While there, confirm `background: transparent` and a hairline `border-bottom` (the latter needs `!important` — see #13).

## 17. Pagination highlights page 2 while showing page 1, and clicking 2 refetches page 1

Symptom: 488 employees / 25 per page = 20 pages, but the control renders 2 buttons; the active item says "2" while the first row is still the first employee; clicking "2" changes nothing.

Cause: the compat forwarded MUI's semantics straight into antd. MUI `Pagination` takes `count` = **pages** and a 1-based `page`; antd takes `total` = **rows**. `total={20}` with the default page size of 10 renders 2 pages, `current={(page ?? 0) + 1}` highlights one ahead of the data, and `onChange(next - 1)` turns "click 2" into `setPage(1)`.

Fix:

```tsx
const pageSize = 10; // any fixed size; antd only needs to know how many rows a page holds
<AntPagination
  total={Math.max(1, count) * pageSize}
  pageSize={pageSize}
  showSizeChanger={false}
  current={page}
  onChange={(next) => onChange?.(null, next)}
/>
```

Both call sites pass `count={totalPages}` and a 1-based `page`, which is MUI-correct; the bug was entirely in the compat layer. `TablePagination` is a separate implementation (`count` rows, 0-based) — do not merge them.

Functional proof: page 2's first row differs from page 1's, the last page shows the remainder (488 → 13 on page 20) and "next" is disabled.

## 18. A tall dialog loses its title and pushes its footer out of the viewport

Symptom: opening a dialog with a long template list leaves `Cancel`/`Continue` just below the fold (`top = 757` in a 758px viewport); scrolling moves the title away.

Cause: antd 6 renders `.ant-modal > .ant-modal-container > .ant-modal-body` (there is no `.ant-modal-content`) and the body is a single scroll area, so title, content and actions scroll together.

Fix: make the body a flex column and let only the content scroll:

```tsx
<Dialog sx={{ "& .ant-modal-body": { display: "flex", flexDirection: "column" } }}>
  <DialogTitle />                                {/* flex: none */}
  <DialogContent style={{ overflowY: "auto", minHeight: 0 }} />
  <DialogActions />                              {/* flex: none */}
</Dialog>
```

Proof by rects: `actions.bottom <= innerHeight`, `title.top >= modal.top`, `content.scrollHeight > content.clientHeight`.

## 19. `WebkitLineClamp: 2` truncates nothing

Symptom: a two-line description clamp has no visible effect; the text keeps one long line or overflows.

Cause: the `sx` compiler appends `px` to every number outside its `UNITLESS` allowlist, and `line-clamp` is not in it: `WebkitLineClamp: 2` → `-webkit-line-clamp: 2px`, an invalid declaration that is dropped.

Fix: pass the string — `WebkitLineClamp: "2"` — with `display:"-webkit-box"` and `WebkitBoxOrient:"vertical"`.

Audit the same mistake wherever a clamp was added (`HomePage`, `RegulationsList`, `LeaveCompliancePacksPage`, `OrgChartNode`, `HrAiGovernanceCompliancePage` were all no-ops). A compiler fix belongs in `UNITLESS`, but that changes every page at once — decide it, do not sneak it in.

## 20. `color: "text.secondary"` renders as ordinary black

Symptom: muted secondary text is as dark as body text; hairline borders disappear; on another route the same component looks correct.

Cause: the tokens compile to `var(--lm-text-secondary)` / `var(--lm-hairline)`, which are only defined under the theme provider. On plain routes the variable resolves to the empty string, so `color: var(--lm-text-secondary)` is invalid at computed-value time and the element inherits its parent colour.

Diagnose: `getComputedStyle(document.documentElement).getPropertyValue('--lm-text-secondary')` → `""` means the token is not mounted here.

Fix: use antd's own `type="secondary"` (or a literal) inside such routes. A global fallback in `index.css` is a one-line change with app-wide visual consequences — report it as a decision, do not fold it into a page fix.

## 21. False positive: "the hover action never appears"

Symptom: a row action hidden with `opacity: 0` and revealed on `tr:hover` stays invisible no matter how you move the pointer programmatically, and the row tint never changes either.

Cause: this runtime's synthetic hover (`tab.hover(...)`, AX element hover) does not set CSS `:hover`; even antd's own row hover background stays at `rgba(0,0,0,0)`.

Fix: do not chase it. Assert the emitted rule instead:

```js
const css = [...document.querySelectorAll('style[data-lm-sx]')].map(s => s.textContent).join('');
css.includes('.ant-table-tbody > tr:hover .emp-row-action{opacity:1}')
```

and confirm once by hand in a real browser. Keep `:focus-within` in the rule so keyboard users can reach the control without a mouse.
