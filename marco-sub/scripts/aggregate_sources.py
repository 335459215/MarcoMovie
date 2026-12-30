#!/usr/bin/env python3
"""Aggregate TVBox / CatVod style subscription configs into one Marco Movie config.

Reads a source list (one URL per line, `#` comments, optional `group,URL` or
`name=URL` prefix), fetches every entry, understands full config JSONs, URL-list
indexes (TVboxorg style `{urls:[...]}` / `{items:[...]}`) and bare macCMS
endpoints, keeps only the sites Marco Movie can play directly (type 0 XML /
type 1 JSON CMS over http(s)), removes duplicates and writes one merged config
that can be imported with a single link.

Stdlib only — runs on GitHub Actions and on any Python 3.8+ machine.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import re
import sys
import time
import urllib.error
import urllib.request
from urllib.parse import urlparse

UA = "Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36"
PROXIES = ("https://gh-proxy.com/", "https://ghproxy.net/")
MAX_SITES = 500  # MarcoMovie's own hard limit (Cms.java)
MAX_INDEX_DEPTH = 1  # URL-list indexes are expanded one level deep
TIMEOUT = 25

SKIP_API_SUFFIX = (".js", ".mjs", ".py", ".jar", ".txt")
SKIP_API_PREFIX = ("csp_", "emby://", "alist://", "catpaw://", "mydrive")


# --------------------------------------------------------------------------- fetch


def _fetch_once(url: str):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "*/*"})
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
            raw = resp.read()
    except (urllib.error.URLError, TimeoutError, OSError, ValueError):
        return None
    if not raw:
        return None
    for enc in ("utf-8-sig", "utf-8", "gb18030"):
        try:
            return raw.decode(enc)
        except UnicodeDecodeError:
            continue
    return raw.decode("utf-8", "replace")


def fetch(url: str, allow_proxy: bool = True):
    """Fetch a URL, retrying through GitHub proxies when the direct route fails."""
    text = _fetch_once(url)
    if text is not None or not allow_proxy:
        return text
    host = urlparse(url).netloc.lower()
    if "githubusercontent.com" in host or host == "github.com":
        for prefix in PROXIES:
            text = _fetch_once(prefix + url)
            if text is not None:
                return text
    return None


# --------------------------------------------------------------------------- parse


def parse_config(text: str):
    """Parse JSON allowing BOM / comments / trailing commas / raw control chars."""
    if not text:
        return None
    s = text.lstrip("\ufeff").strip()
    # configs often start with `// comment` lines before the opening brace
    s = re.sub(r"^(?:\s*//[^\n]*\n)+", "", s).lstrip()
    if not s or s[0] not in "{[":
        return None
    try:
        return json.loads(s, strict=False)
    except Exception:
        pass
    s = re.sub(r"/\*.*?\*/", "", s, flags=re.S)
    s = re.sub(r"(?m)^\s*//.*$", "", s)
    s = re.sub(r"(?<!:)//(?=(?:[^\"]*\"[^\"]*\")*[^\"]*$).*$", "", s)
    s = re.sub(r",\s*([}\]])", r"\1", s)
    try:
        return json.loads(s, strict=False)
    except Exception:
        return None


def normalize_api(api: str) -> str:
    api = api.strip()
    api = re.sub(r"[?&]ac=(?:list|detail|videolist)$", "", api, flags=re.I)
    api = api.rstrip("/")
    p = urlparse(api)
    if not p.scheme or not p.netloc:
        return api
    return f"{p.scheme.lower()}://{p.netloc.lower()}{p.path}"


def is_direct_cms(site: dict) -> bool:
    """True for type 0/1 macCMS sites Marco Movie can talk to without a jar."""
    try:
        t = int(site.get("type", -1))
    except (TypeError, ValueError):
        return False
    if t not in (0, 1):
        return False
    api = str(site.get("api") or "").strip()
    if not api.lower().startswith(("http://", "https://")):
        return False
    low = api.lower().split("?", 1)[0]
    if low.startswith(SKIP_API_PREFIX) or low.endswith(SKIP_API_SUFFIX):
        return False
    if site.get("jar"):
        return False
    return True


def index_urls(payload):
    """URL-list indexes: TVboxorg {urls:[{url,name}]} or {items:[{url,name}]}."""
    if not isinstance(payload, dict):
        return []
    for key in ("urls", "items", "sources"):
        node = payload.get(key)
        if not isinstance(node, list):
            continue
        out = []
        for item in node:
            if isinstance(item, str) and item.startswith(("http://", "https://")):
                out.append({"url": item.strip(), "name": ""})
            elif isinstance(item, dict) and str(item.get("url") or "").startswith(("http://", "https://")):
                out.append({"url": str(item["url"]).strip(),
                            "name": str(item.get("name") or item.get("sourceName") or "").strip()})
        if out:
            return out
    return []


def config_sites(payload):
    """Site dicts from a full config or a {video:{sites}} wrapper."""
    if isinstance(payload, list):
        for item in payload:
            if isinstance(item, dict):
                yield from config_sites(item)
        return
    if not isinstance(payload, dict):
        return
    sites = payload.get("sites")
    if not sites and isinstance(payload.get("video"), dict):
        sites = payload["video"].get("sites")
    if isinstance(sites, list):
        for s in sites:
            if isinstance(s, dict):
                yield s


def looks_like_cms_reply(payload) -> bool:
    return isinstance(payload, dict) and isinstance(payload.get("list"), list) and bool(payload.get("list"))


# --------------------------------------------------------------------------- build


def load_source_specs(path: str):
    specs = []
    with open(path, encoding="utf-8") as fh:
        for lineno, raw in enumerate(fh, 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            group, name, url = "", "", line
            if not line.startswith(("http://", "https://")):
                if "," in line:
                    group, url = [x.strip() for x in line.split(",", 1)]
                elif "=" in line:
                    name, url = [x.strip() for x in line.split("=", 1)]
            if not url.startswith(("http://", "https://")):
                print(f"[warn] line {lineno}: not a URL, skipped: {line[:80]}", file=sys.stderr)
                continue
            specs.append({"group": group, "name": name, "url": url})
    return specs


def site_entry(site: dict, group_hint: str):
    api = normalize_api(str(site.get("api") or ""))
    if not api.startswith(("http://", "https://")):
        return None
    try:
        t = int(site.get("type", 1))
    except (TypeError, ValueError):
        t = 1
    name = str(site.get("name") or "").strip() or (urlparse(api).netloc or "cms")
    searchable = site.get("searchable")
    try:
        searchable = 1 if (searchable is None or int(searchable)) else 0
    except (TypeError, ValueError):
        searchable = 1
    return {
        "key": "k_" + hashlib.sha1(api.encode("utf-8")).hexdigest()[:12],
        "name": name,
        "type": t,
        "api": api,
        "searchable": searchable,
        "quickSearch": searchable,
        "changeable": 1,
        "group": group_hint or str(site.get("group") or "聚合").strip() or "聚合",
    }


def aliveness(api: str) -> bool:
    text = _fetch_once(api)
    if not text:
        return False
    head = text[:4096]
    return '"list"' in head or '"class"' in head or '"code"' in head


def collect(url: str, spec_name: str, group: str, depth: int, log):
    """Return list of site entries contributed by one URL (and its index children)."""
    text = fetch(url)
    if text is None:
        log.append(f"[miss] {url}")
        return []
    payload = parse_config(text)
    if payload is None:
        log.append(f"[skip] {url} -> not JSON")
        return []

    entries = []
    for s in config_sites(payload):
        if not is_direct_cms(s):
            continue
        e = site_entry(s, group)
        if e:
            entries.append(e)

    if entries:
        log.append(f"[ok]   {url} -> {len(entries)} direct sites")
        return entries

    if looks_like_cms_reply(payload):
        e = site_entry({"type": 1, "api": url, "name": spec_name or urlparse(url).netloc}, group)
        log.append(f"[cms]  {url} -> bare CMS endpoint")
        return [e] if e else []

    if depth < MAX_INDEX_DEPTH:
        children = index_urls(payload)
        if children:
            log.append(f"[idx]  {url} -> {len(children)} child urls")
            for child in children:
                entries += collect(child["url"], child["name"] or spec_name, group or child["name"], depth + 1, log)
            return entries

    log.append(f"[none] {url} -> 0 direct sites")
    return []


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--sources", default="marco-sub/sources.txt")
    ap.add_argument("--out", default="marco-direct.json")
    ap.add_argument("--check", action="store_true", help="probe each merged site once and drop dead ones")
    ap.add_argument("--jobs", type=int, default=12)
    ap.add_argument("--report", default="")
    args = ap.parse_args()

    specs = load_source_specs(args.sources)
    print(f"{len(specs)} source entries")

    raw = []
    logs = []

    def work(spec):
        local = []
        got = collect(spec["url"], spec["name"], spec["group"], 0, local)
        return got, local

    with concurrent.futures.ThreadPoolExecutor(min(args.jobs, max(1, len(specs)))) as ex:
        for got, local in ex.map(work, specs):
            raw.extend(got)
            logs.extend(local)

    for line in logs:
        print(line)

    # dedupe by normalised api; first occurrence wins
    merged, seen = [], set()
    for entry in raw:
        if entry["api"] in seen:
            continue
        seen.add(entry["api"])
        merged.append(entry)

    # names may collide after merging different sources — suffix them
    used_names = {}
    for entry in merged:
        n = entry["name"]
        if n in used_names:
            used_names[n] += 1
            entry["name"] = f"{n} ({used_names[n]})"
        else:
            used_names[n] = 1

    if args.check:
        with concurrent.futures.ThreadPoolExecutor(args.jobs) as ex:
            alive = {api for api, ok in ex.map(lambda e: (e["api"], aliveness(e["api"])), merged) if ok}
        before = len(merged)
        merged = [e for e in merged if e["api"] in alive]
        print(f"alive check: {len(merged)}/{before}")

    if len(merged) > MAX_SITES:
        print(f"[warn] {len(merged)} sites > MarcoMovie limit {MAX_SITES}, truncating")
        merged = merged[:MAX_SITES]

    cfg = {"sites": merged, "parses": [], "flags": ["qq", "iqiyi", "youku", "tx", "mgtv"]}
    with open(args.out, "w", encoding="utf-8") as fh:
        json.dump(cfg, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    print(f"wrote {args.out}: {len(merged)} sites")

    if args.report:
        stamp = time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime())
        lines = [f"# 聚合报告 {stamp}", "",
                 f"- 来源条目: {len(specs)}",
                 f"- 直连站点（去重后）: {len(merged)}", "",
                 "| 站点 | 接口 | 分组 | 可搜索 |", "|---|---|---|---|"]
        for e in merged[:400]:
            lines.append(f"| {e['name']} | `{e['api']}` | {e['group']} | {e['searchable']} |")
        with open(args.report, "w", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
