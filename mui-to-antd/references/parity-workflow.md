# Parity workflow: comparing a migrated build against the MUI baseline

Goal: prove that `localhost` (antd) matches the pre-migration deployment (MUI), then fix only real deviations.

## 1. Setup

- Run the migrated app with HMR (`bun run local` style script proxying the backend), open it in the built-in browser.
- Open the baseline deployment in a second tab. Keep both tabs logged in; credentials differ per environment.
- Record both viewports. A 20px width difference changes wrapping on wide tables — note it, do not chase it.
- The baseline repository is also a source: `git show <pre-migration-commit>:<file>` gives the exact MUI markup and `sx` values when the running baseline is a mixed state (some pages already migrated, inputs still MUI, tables already antd). Prefer source + measured DOM over guessing from a screenshot.

## 2. Screenshot discipline

- Pages: `tab.screenshot()` on both, compare the same scroll offset (top of page, then the section under test).
- **Portals (modals, dropdowns, popovers) are not composited into screenshots.** For those, run geometry probes (below) and trust numbers.
- If the baseline paints blank, wait 2500–4000ms and retry once; blank first paint is normal.
- Before screenshotting a modal, kill its entry animation — an antd modal can sit at `ant-zoom-appear-prepare` with `opacity: 0` forever. Inject once:

  ```js
  const s = document.createElement('style');
  s.textContent = '.ant-modal,.ant-modal-mask{animation:none!important;opacity:1!important;transform:none!important}';
  document.head.appendChild(s);
  ```
- After mutating the DOM, the painter can hold a stale frame. Force a repaint before measuring: `document.body.style.display='none'; void document.body.offsetHeight; document.body.style.display='';`

## 3. Probe snippets (browser `evaluate`)

Label geometry — finds labels whose center is not inside their control and not floated above it:

```js
const bad = [];
for (const l of document.querySelectorAll('.mui-label')) {
  const ctl = l.parentElement?.querySelector('.ant-select, .ant-input, .ant-input-affix-wrapper, .ant-picker');
  if (!ctl) continue;
  const lr = l.getBoundingClientRect(), cr = ctl.getBoundingClientRect();
  if (!lr.height) continue;
  const c = (lr.top + lr.bottom) / 2;
  const floated = lr.bottom <= cr.top + 10;
  const centered = c > cr.top + cr.height * 0.25 && c < cr.top + cr.height * 0.75;
  if (!floated && !centered) bad.push([l.textContent.trim(), Math.round(lr.top), Math.round(cr.top), Math.round(cr.height)]);
}
JSON.stringify({ count: document.querySelectorAll('.mui-label').length, bad: bad.slice(0, 6) });
```

Chip metrics — run on both builds and diff:

```js
const m = (e) => { const cs = getComputedStyle(e), r = e.getBoundingClientRect();
  return { fs: cs.fontSize, h: Math.round(r.height), w: Math.round(r.width), br: cs.borderRadius,
           bg: cs.backgroundColor, color: cs.color, border: cs.borderTopColor }; };
JSON.stringify({ filled: m(document.querySelector('.ant-tag-filled')), outlined: m(document.querySelector('.ant-tag-outlined')) });
```

Table fit — proves the table stays inside its container and the budgeted columns are real:

```js
const t = document.querySelector('.ant-table table');
const ths = [...document.querySelectorAll('.ant-table-thead th')];
JSON.stringify({
  layout: getComputedStyle(t).tableLayout,                 // must be "fixed"
  table: Math.round(t.getBoundingClientRect().width),
  container: Math.round(t.parentElement.getBoundingClientRect().width),
  cols: ths.map(th => `${th.innerText.trim()||'·'}:${Math.round(th.getBoundingClientRect().width)}`),
  overflows: [...document.querySelectorAll('.ant-table-tbody td')]
    .filter(td => td.scrollWidth > td.clientWidth + 1).length, // >0 means a cell needs its own ellipsis rule
});
```

Header chrome — separates "declared but ignored" from "applied":

```js
const th = document.querySelector('.ant-table-thead th');
const before = getComputedStyle(th, '::before');
JSON.stringify({
  padding: getComputedStyle(th).padding,        // compare with what the rule declares
  fontSize: getComputedStyle(th).fontSize,      // typography always wins (emitted !important)
  divider: { content: before.content, width: before.width, bg: before.backgroundColor },
});
```

`padding` at antd's default while `fontSize` matches the rule means a specificity/precision problem — see pitfalls #13 — not a wrong rule.

Cascade — who actually won a declaration (use when a rule "does nothing"):

```js
const el = document.querySelector('.ant-table-thead th');
const want = 'padding';
const hits = [];
for (const ss of document.styleSheets) {
  let rules; try { rules = ss.cssRules; } catch { continue; }
  for (const r of rules || []) {
    if (!r.selectorText || !r.style?.getPropertyValue(want)) continue;
    for (const sel of r.selectorText.split(',')) {
      let m = false; try { m = el.matches(sel); } catch {}
      if (!m) continue;
      const bare = sel.replace(/:where\([^)]*\)/g, '');
      hits.push({
        sel: sel.trim().slice(0, 80),
        value: r.style.getPropertyValue(want),
        important: r.style.getPropertyPriority(want),
        classes: (bare.match(/\.[\w-]+/g) || []).length,
        elements: (bare.match(/(^|[\s>+~])[a-z][\w-]*/gi) || []).length,
      });
    }
  }
}
JSON.stringify({ computed: getComputedStyle(el)[want], hits: hits.slice(-4) });
```

If your rule has fewer classes than the winner, it never applied — go to pitfalls #13 instead of editing the value.

Pagination — functional, not visual:

```js
// before: capture first row text
document.querySelector('.ant-table-tbody tr td').innerText.split('\n')[0]
// click page 2, wait 1.5s, capture again
({ active: document.querySelector('.ant-pagination-item-active')?.innerText,
   first: document.querySelector('.ant-table-tbody tr td')?.innerText.split('\n')[0],
   rows: document.querySelectorAll('.ant-table-tbody tr').length,
   pages: document.querySelectorAll('.ant-pagination-item').length })
```

Pass: `active` matches the clicked page, `first` changed, `rows` equals the page size, `pages` equals `ceil(total / pageSize)`. A switch that only moves the highlight is the compat bug in pitfalls #17.

Dialog geometry — the three fixed parts:

```js
const m = document.querySelector('.ant-modal');
const body = m.querySelector('.ant-modal-body');
const [title, content, actions] = body.children;
const r = (el) => { const b = el.getBoundingClientRect(); return [Math.round(b.top), Math.round(b.bottom)]; };
JSON.stringify({
  viewport: innerHeight,
  title: r(title), content: r(content), actions: r(actions),
  contentScrolls: content.scrollHeight > content.clientHeight,
  bodyDisplay: getComputedStyle(body).display,   // must be "flex" for the fixed-footer pattern
});
```

Pass: `actions[1] <= innerHeight`, `title[0] >= Math.round(m.getBoundingClientRect().top)`, `contentScrolls === true`.

Modal/overlay input metrics:

```js
const m = document.querySelector('.ant-modal') || document.querySelector('[role="dialog"]');
const inp = Array.from(m.querySelectorAll('input,textarea')).find(i => i.placeholder === 'value');
const cs = getComputedStyle(inp), r = inp.getBoundingClientRect();
JSON.stringify({ fs: cs.fontSize, w: Math.round(r.width), h: Math.round(r.height) });
```

States that cannot be triggered — assert the rule, not the render:

```js
const css = [...document.querySelectorAll('style[data-lm-sx]')].map(s => s.textContent).join('');
css.includes('.ant-table-tbody > tr:hover .emp-row-action{opacity:1}')
```

Synthetic hover does not produce CSS `:hover` in this runtime; a "missing" hover style is usually a probe artifact (pitfalls #21).

Transition freeze check — when a style looks stuck:

```js
const el = document.querySelector('.ant-tabs-tab-active');
el.getAnimations().map(a => [a.playState, a.currentTime, a.effect?.getTiming().duration]);
```

A `running` animation that never advances means the value will never settle; disable the transition instead of patching colors.

## 4. Route sweep

Enumerate the app's routes (ignore parameterized ones), then for each: navigate, wait ~2s, run the label + table probes, and capture a screenshot only when a probe flags something. This catches a shared pattern (label anchor, chip metrics, header chrome, table fit) on every page in one pass instead of one page at a time.

Record results as: route → probe count → flagged elements → screenshot reference.

## 5. Fix → verify → gate → commit

1. Fix the shared root cause in the compat layer / tokens / global CSS, not per page. A page-scoped fix for something every table shares guarantees the next page regresses.
2. Reload the pages that use the pattern (HMR does not re-run theme token changes — a full reload is required for `ConfigProvider` token edits; `sx` classes re-inject on reload only, so a changed `sx` literal needs a reload too).
3. Re-run the same probe; paste the before/after numbers into the commit message and the QA log.
4. Gate: `lint:fix` → `typecheck` → `build`. Call `./node_modules/.bin/eslint|tsc|vite` directly when `bun` is not installed. Warnings from `react-refresh` / chunk size are expected; errors are not.
5. Commit one theme at a time (`labels`, `chips`, `tabs`, `tables`, `dialogs`, `pagination`, …) so each can be reverted independently.

## 6. QA checklist shape

For each surface: route, expected geometry/token values, observed values, pass/fail, evidence (screenshot or probe output). Keep modals as separate entries — they cannot appear in page screenshots. Re-run the whole checklist after any global token change, since chips/table typography/labels affect nearly every route.

Add a behaviour row per table that paginates: expected page count, first row of page 2, last-page row count, and whether "next" disables at the end. A table can pass every geometry probe and still fail this.
