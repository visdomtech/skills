---
name: shuqi-novel-downloader
description: "Download and back up novels/chapters from 书旗小说 (shuqi.com, t.shuqi.com, shuqireader.com) into a single Markdown file. Use when the user asks to save, export, scrape, back up, or collect chapters/a book from Shuqi, including a chapter range (e.g. 'from chapter 700 to the end'), and to decode the site's obfuscated chapter text. Covers chapter-list capture, authenticated ocean API, free/charge content endpoints, rot13+base64 decoding, and resumable bulk fetch."
---

# Shuqi Novel Downloader

Extract chapters from a Shuqi book into one Markdown file. The flow has two stages:
capture the authenticated chapter list in the browser, then bulk-fetch and decode
chapter content with the bundled resumable script.

## Inputs needed

- Book URL (catalog or reader) — the numeric `bookId` is its last path segment.
- Chapter range to save (default: whole book).

## Workflow

### 1. Capture the chapter list (browser, one-time per book)

1. Open the catalog URL in Browser Use: `bu.navigate("https://t.shuqi.com/catalog/<bookId>")`,
   then `bu.wait_for_load()`.
2. Read `bu.network_requests()` and find the ocean `chapterlist` URL
   (`ocean.shuqireader.com/webapi/bcspub/openapi/book/chapterlist`).
3. Read the cookie: `bu.js("document.cookie")`, extract the `shuqi_token` value.
4. Re-issue the chapterlist GET with auth headers and save the JSON locally:

   ```python
   headers = {
       "Cookie": cookie,
       "Referer": "https://t.shuqi.com/",
       "Authorization": "Bearer " + shuqi_token,
       "Accept": "application/json",
   }
   body = bu.http_get(chapterlist_url, headers=headers)
   open("chapterlist.json", "w", encoding="utf-8").write(body)
   ```

   A plain GET without the `Authorization: Bearer` header returns 401.

5. Verify the saved list: chapter count should match `data.chapterNum`. If it looks
   truncated, refetch — see `references/api-notes.md` (first-fetch completeness).

### 2. Bulk fetch and assemble Markdown

Run the bundled script (resumable; cached chapters are skipped on rerun):

```bash
python3 scripts/shuqi_download.py \
  --chapterlist chapterlist.json \
  --start 700 --end 3704 \
  --out "/path/book.md" \
  --cache ./raw_cache \
  --delay 0.2
```

Flags:

- `--start` / `--end` — inclusive chapter numbers (omit to take the whole book).
- `--cache` — raw per-chapter JSON cache; delete to force refetch.
- `--delay` — seconds between requests; raise if the host throttles.
- `--build-only` — skip network and rebuild the Markdown from cache only.

The script decodes each chapter (rot13 → base64 → paragraph split) and writes one
`## 第N章 标题` section per chapter.

### 3. Verify

- Confirm the built chapter count equals the requested range; the script exits non-zero
  and lists failures otherwise.
- Spot-check the first, a middle, and the last chapter for garbled text or empty bodies.
- Decode details, JSON schema, endpoint hosts, and quirks are in
  `references/api-notes.md`.

## Compliance

Only download chapters readable in the user's session. If a chapter returns a login wall,
purchase prompt, or preview-only body, stop that branch and hand the browser to the user;
do not bypass the paywall.
