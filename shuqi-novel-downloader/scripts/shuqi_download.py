#!/usr/bin/env python3
"""
Resumable Shuqi (shuqi.com / shuqireader.com) chapter downloader.

Pipeline:
  1. chapterlist.json  -- captured from the book's chapterlist API (see skill notes).
  2. Fetch each chapter's obfuscated ChapterContent from the free/charge content endpoint.
  3. Decode: rot13 -> base64 -> split <br/> paragraphs.
  4. Assemble one Markdown file.

Usage:
  python3 shuqi_download.py --chapterlist chapterlist.json --start 700 --end 3704 \
      --out "/path/book.md" --cache ./raw_cache
"""
import argparse
import base64
import json
import os
import re
import sys
import time
import urllib.request
import urllib.error

UA = ("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) "
      "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1")
REFERER = "https://t.shuqi.com/"


# ---------- decode ----------

def rot13(s: str) -> str:
    out = []
    for ch in s:
        if "a" <= ch <= "z":
            out.append(chr((ord(ch) - 97 + 13) % 26 + 97))
        elif "A" <= ch <= "Z":
            out.append(chr((ord(ch) - 65 + 13) % 26 + 65))
        else:
            out.append(ch)
    return "".join(out)


def decode_content(encoded: str) -> str:
    """rot13 -> base64 decode -> utf-8."""
    raw = base64.b64decode(rot13(encoded))
    return raw.decode("utf-8", "replace")


def to_paragraphs(text: str):
    paras = [p.strip().strip("　").strip() for p in re.split(r"<br\s*/?>", text)]
    return [p for p in paras if p]


# ---------- chapter list ----------

def chapter_num(name: str):
    m = re.match(r"第(\d+)章", name or "")
    return int(m.group(1)) if m else -1


def load_chapters(path: str):
    data = json.load(open(path, encoding="utf-8"))["data"]
    chapters = []
    for vol in data.get("chapterList", []):
        chapters.extend(vol.get("volumeList", []))
    return data, chapters


def build_url(book_data, chapter):
    prefix = (book_data["freeContUrlPrefix"] if chapter.get("isFreeRead")
              else book_data["chargeContUrlPrefix"])
    suffix = chapter.get("contUrlSuffix") or chapter.get("shortContUrlSuffix")
    return prefix + suffix


# ---------- fetch ----------

def fetch(url: str, retries: int = 4, backoff: float = 1.5):
    last = None
    for attempt in range(retries):
        try:
            req = urllib.request.Request(url, headers={
                "User-Agent": UA,
                "Referer": REFERER,
                "Accept": "application/json",
                "Accept-Encoding": "identity",
            })
            with urllib.request.urlopen(req, timeout=20) as resp:
                body = resp.read().decode("utf-8", "replace")
            obj = json.loads(body)
            if str(obj.get("state")) == "200" and obj.get("ChapterContent"):
                return obj
            last = f"state={obj.get('state')} msg={obj.get('message')}"
        except (urllib.error.URLError, urllib.error.HTTPError, TimeoutError,
                json.JSONDecodeError, ValueError) as e:
            last = repr(e)
        time.sleep(backoff * (attempt + 1))
    raise RuntimeError(f"fetch failed: {last}")


def cache_path(cache_dir, num, chapter_id):
    return os.path.join(cache_dir, f"{num:04d}_{chapter_id}.json")


# ---------- main ----------

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--chapterlist", required=True)
    ap.add_argument("--start", type=int, default=1)
    ap.add_argument("--end", type=int, default=10**9)
    ap.add_argument("--out", required=True)
    ap.add_argument("--cache", default="./raw_cache")
    ap.add_argument("--delay", type=float, default=0.2)
    ap.add_argument("--build-only", action="store_true",
                    help="skip network, assemble MD from cache only")
    args = ap.parse_args()

    book_data, chapters = load_chapters(args.chapterlist)
    by_num = {chapter_num(c["chapterName"]): c for c in chapters}
    nums = sorted(n for n in by_num if args.start <= n <= args.end)

    os.makedirs(args.cache, exist_ok=True)
    failures = []

    # --- fetch pass (resumable) ---
    if not args.build_only:
        total = len(nums)
        for i, num in enumerate(nums, 1):
            ch = by_num[num]
            cp = cache_path(args.cache, num, ch["chapterId"])
            if os.path.exists(cp):
                continue
            url = build_url(book_data, ch)
            try:
                obj = fetch(url)
                json.dump(obj, open(cp, "w", encoding="utf-8"), ensure_ascii=False)
            except Exception as e:  # noqa: BLE001
                failures.append((num, ch["chapterName"], str(e)))
                print(f"[FAIL] {num} {ch['chapterName']}: {e}", flush=True)
            if args.delay:
                time.sleep(args.delay)
            if i % 50 == 0:
                print(f"progress {i}/{total}", flush=True)

    # --- build pass ---
    title = book_data.get("bookName", "novel")
    author = book_data.get("authorName", "")
    lines = [f"# {title}", ""]
    if author:
        lines += [f"> 作者：{author}", ""]

    built = 0
    for num in nums:
        ch = by_num[num]
        cp = cache_path(args.cache, num, ch["chapterId"])
        if not os.path.exists(cp):
            failures.append((num, ch["chapterName"], "missing cache"))
            continue
        obj = json.load(open(cp, encoding="utf-8"))
        paras = to_paragraphs(decode_content(obj["ChapterContent"]))
        if not paras:
            failures.append((num, ch["chapterName"], "empty after decode"))
            continue
        lines += [f"## {ch['chapterName']}", ""]
        for p in paras:
            lines += [p, ""]
        built += 1

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    open(args.out, "w", encoding="utf-8").write("\n".join(lines))

    print(f"\nbuilt {built}/{len(nums)} chapters -> {args.out}")
    if failures:
        print(f"FAILURES ({len(failures)}):")
        for f in failures:
            print(" ", f)
        sys.exit(2)


if __name__ == "__main__":
    main()
