"""Searches for asheron://search with SearXNG's engines, used as a library: no server, no network port.

The browser starts this with the folder of SearXNG and talks over stdin and stdout, one JSON object per line.
In:  {"id": 1, "q": "words", "kind": "general", "page": 1}
Out: {"id": 1, "results": [...], "asked": [...], "failed": [...]}
"""
import json
import logging
import re
import sys
import threading

out, sys.stdout = sys.stdout, sys.stderr  # nothing else may write between the answers
sys.path.insert(0, sys.argv[1])

import flask
from searx.engines import engines
from searx.search import Search, initialize
from searx.search.models import EngineRef, SearchQuery

logging.disable(logging.CRITICAL)  # messages would hold what was searched for
initialize(enable_metrics=False)
app = flask.Flask("asheronweb")
lock = threading.Lock()
KINDS = ("general", "images", "news", "videos")


def web(url):
    return url if isinstance(url, str) and re.match(r"https?://", url) and len(url) < 4000 else ""


def text(value, limit):
    return re.sub(r"\s+", " ", str(value or "")).strip()[:limit]


def name(engine):
    return {"bing": "Bing", "duckduckgo": "DuckDuckGo", "mojeek": "Mojeek", "youtube": "YouTube"}.get(engine.split()[0], engine)


def search(ask):
    kind = ask["kind"] if ask.get("kind") in KINDS else "general"
    refs = [EngineRef(n, kind) for n, e in engines.items() if kind in e.categories]
    page = max(1, min(20, int(ask.get("page", 1))))

    def run(those):
        with app.test_request_context():
            return Search(SearchQuery(ask["q"], those, "en", 1, page)).search()

    # Bing often answers programs with pages for the first word alone, so for the web it only steps in when DuckDuckGo is silent.
    spare = [r for r in refs if r.name == "bing"]
    refs = [r for r in refs if r.name != "bing"]
    found = run(refs)
    if spare and "duckduckgo" in {u.engine for u in found.unresponsive_engines}:
        refs, found = refs + spare, run(spare + [r for r in refs if r.name != "duckduckgo"])
        found.add_unresponsive_engine("duckduckgo", "failed")
    results = []
    for r in found.get_ordered_results():
        r = r if isinstance(r, dict) else r.as_dict()
        url = web(r.get("url"))
        if not url:
            continue
        picture = web(r.get("thumbnail_src") or r.get("thumbnail") or (r.get("img_src") if kind == "images" else ""))
        date = r.get("publishedDate")
        results.append({
            "url": url, "title": text(r.get("title"), 300) or url, "text": text(r.get("content"), 500),
            "picture": picture if picture.startswith("https:") else "", "size": text(r.get("resolution"), 40),
            "length": text(r.get("length"), 20), "about": text(r.get("metadata") or r.get("author") or r.get("source"), 120),
            "date": date.strftime("%Y-%m-%d") if hasattr(date, "strftime") else "",
            "from": sorted({name(e) for e in r.get("engines") or []}),
        })
    failed = sorted({name(u.engine) for u in found.unresponsive_engines})
    return {"results": results[:60], "asked": sorted({name(r.name) for r in refs}), "failed": failed}


def work(ask):
    try:
        answer = search(ask)
    except Exception as e:  # one bad search must not end the others
        answer = {"error": type(e).__name__}
    with lock:
        out.write(json.dumps({"id": ask.get("id"), **answer}) + "\n")
        out.flush()


for line in sys.stdin:
    threading.Thread(target=work, args=(json.loads(line),), daemon=True).start()
