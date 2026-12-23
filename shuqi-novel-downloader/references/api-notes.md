# Shuqi.com (书旗小说) API & Decoding Notes

Reverse-engineered from the public H5 reader (`t.shuqi.com`). Use only for content the
user's session is entitled to read; do not bypass paywalls or login gates.

## URL patterns

| Page | Pattern |
|------|---------|
| Catalog | `https://t.shuqi.com/catalog/<bookId>` |
| Reader | `https://t.shuqi.com/reader/<bookId>?forceChapterIndex=<i>&forceChapterId=<id>` |

The `bookId` is the numeric segment in either URL.

## Endpoints

### Chapter list (ocean host — authenticated)

`GET https://ocean.shuqireader.com/webapi/bcspub/openapi/book/chapterlist`

Query carries common params: `token` (JWT), `user_id`, `bookId`, `timestamp`, `sign`,
`platform=0`, plus empty device fields.

- A plain GET without auth returns **HTTP 401**.
- Required headers when re-issuing the request from a script:
  - `Authorization: Bearer <shuqi_token>` — token read from the `shuqi_token` cookie.
  - `Cookie: <full document.cookie>`
  - `Referer: https://t.shuqi.com/`
  - `Accept: application/json`
- Capture the real signed URL from the browser's network log instead of reconstructing
  the `sign`/`timestamp` params.

### Chapter content

Per-content URL = content prefix + `contUrlSuffix` from the chapter record:

- Free chapters: `data.freeContUrlPrefix`
  (observed `https://c-100.11222.cn/openapi/chapter/contentfree/`)
- Charge chapters: `data.chargeContUrlPrefix`
  (observed `https://content.shuqireader.com/openapi/chapter/contentcharge/`)

The free content host accepts a plain GET (browser UA + Referer); no cookie or token is
required. Charge content may require purchase/login and should be handed off to the user
if gated.

## chapterlist JSON schema

```
data.bookName, data.authorName, data.chapterNum
data.freeContUrlPrefix, data.chargeContUrlPrefix
data.chapterList[]                       # volumes
  └─ volumeList[]                        # chapters, in reading order
       ├─ chapterId            string
       ├─ chapterName          string   # "第700章 标题！"
       ├─ isFreeRead           bool
       ├─ payStatus            string
       ├─ chapterPrice          string
       ├─ contUrlSuffix        string   # full signed suffix for full text
       └─ shortContUrlSuffix   string   # short-story suffix, fallback only
```

## Content decoding

BOOK-type chapter `ChapterContent` is obfuscated with the transform string
`"rot13, base64, trim"`. Decode in that order:

1. **rot13** the encoded string (letters A–Z / a–z only; digits, `+`, `/`, `=` untouched).
2. **base64-decode** the rot13 result, then decode as UTF-8.
3. **trim**: split paragraphs on `<br/>` (also `<br>`), strip leading ideographic spaces
   `　` and ASCII spaces, drop empty paragraphs.

Reference implementation: `scripts/shuqi_download.py` (`rot13`, `decode_content`,
`to_paragraphs`).

## Observed quirks

- **`chapterId` is not sequential.** Never guess an ID by offset from another chapter;
  always map chapter number → `chapterId` through the list.
- **First-fetch completeness:** the full chapter list reliably arrives on the first
  chapterlist response; repeat fetches in the same session can come back truncated
  (e.g. a single chapter). Save the first full response; if fetched chapter count does
  not match `data.chapterNum`, refetch rather than trusting the short payload.
- **Reader routing fallback:** opening a reader deep-link with an unknown `chapterId`
  silently falls back to chapter 1. Do not drive bulk extraction through reader navigation;
  use the chapter list + content endpoint directly.
- Suffix params (`ut`, `aut`, `sign`) are baked into each chapter record and stay valid
  for the free content host; do not strip or recompute them.

## Compliance gate

Before bulk download, confirm the requested chapters are readable in the user's session.
If a chapter returns a preview, a login wall, or a purchase prompt, stop that branch and
hand the browser to the user — do not attempt to bypass the gate.
