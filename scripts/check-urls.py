#!/usr/bin/env python3
"""Compare the old CakePHP site with the new static build, URL by URL.

    scripts/check-urls.py --old http://localhost:8111 --new http://localhost:8114

1. Crawls the old site (internal <a href> and <iframe src>), starting from the home pages,
   every built URL and the old redirects.
2. For every URL: the old status must match the new one (200 -> 200, redirect -> redirect to
   the same target). For 200 pages <title> and <h1> are compared too.
3. Every page in _site must exist on the old site (catches URLs that only the new site has).

Known differences (member area, widgets, CoWiki) are listed separately and do not fail the run.
Exit code 1 if there is any unexpected difference.
"""
import argparse
import html
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser

SITE_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "_site")
# pages that intentionally exist only on the new site
NEW_PAGES = {"/de/seite/mitmachen-auf-github"}
ASSET_DIRS = ("files/", "img/", "cache/", "node_modules/", "fonts/", "webfonts/", "documents/", "assets/", "_paged/")

# (regex, reason): URLs that are expected to behave differently
KNOWN = [
    (r"^/(users/(profil|login|logout|register|neuesPasswortSetzen|acceptTos|iframeAuth|create-matrix-id)|werkstatt/(verwalten|erstellen|bearbeiten|user|mitmachen)|admin|de/registrieren|en/sign-up|registrieren)(/|$|\?)",
     "member area: redirects to /de/seite/mitmachen-auf-github"),
    (r"^/widgets/", "widgets: not ported yet"),
    (r"^/cowiki", "CoWiki: later"),
    (r"^/de/blog/neuigkeiten$", "redirect target fixed (old target was a 404)"),
]


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


OPENER = urllib.request.build_opener(NoRedirect)


def fetch(base, path):
    try:
        with OPENER.open(base + path, timeout=30) as r:
            body = r.read().decode("utf-8", "replace")
            ctype = r.headers.get("Content-Type", "").split(";")[0]
            return r.status, None, body, ctype
    except urllib.error.HTTPError as e:
        location = e.headers.get("Location")
        if location:
            location = urllib.parse.urlsplit(location)
            location = location.path + ("?" + location.query if location.query else "")
        return e.code, location, "", ""
    except Exception as e:  # noqa: BLE001
        return 0, None, str(e), ""


class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "a" and attrs.get("href"):
            self.links.append(attrs["href"])
        if tag == "iframe" and attrs.get("src"):
            self.links.append(attrs["src"])


def internal_links(body, base):
    parser = Links()
    parser.feed(body)
    host = urllib.parse.urlsplit(base).netloc
    result = set()
    for link in parser.links:
        if link.startswith(("javascript:", "mailto:", "#", "tel:")):
            continue
        parts = urllib.parse.urlsplit(link)
        if parts.netloc and parts.netloc != host:
            continue
        path = parts.path or "/"
        if not path.startswith("/") or path.startswith(tuple("/" + d for d in ASSET_DIRS)):
            continue
        if re.search(r"\.(png|jpe?g|gif|svg|pdf|css|js|ico|zip|docx?)$", path, re.I):
            continue
        result.add(path + ("?" + parts.query if parts.query else ""))
    return result


def first(regex, body):
    m = re.search(regex, body, re.S | re.I)
    return html.unescape(re.sub(r"\s+", " ", m.group(1))).strip() if m else None


def known(path):
    for regex, reason in KNOWN:
        if re.search(regex, path):
            return reason
    return None


def built_urls():
    urls = set()
    for root, _, files in os.walk(SITE_DIR):
        for f in files:
            rel = os.path.relpath(os.path.join(root, f), SITE_DIR).replace(os.sep, "/")
            if rel.startswith(ASSET_DIRS) or rel == "404.html":
                continue
            if rel.endswith(".html"):
                urls.add("/" + urllib.parse.quote(rel[:-5]))
            elif rel in ("feed.rss",):
                urls.add("/" + rel)
            elif rel == "api/workshops.json":
                urls.add("/api/workshops")
    return urls


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--old", required=True)
    ap.add_argument("--new", required=True)
    ap.add_argument("--max", type=int, default=5000)
    args = ap.parse_args()
    old, new = args.old.rstrip("/"), args.new.rstrip("/")

    built = built_urls()
    redirects = re.findall(r"location = (/\S*)\s", open(os.path.join(SITE_DIR, "..", "nginx.conf")).read())
    queue = ["/", "/de", "/en", "/tags", "/de/werkstatt-suche", "/feed.rss", "/api/workshops"] + sorted(built) + redirects
    seen, results = set(), {}

    while queue and len(seen) < args.max:
        path = queue.pop(0)
        if path in seen:
            continue
        seen.add(path)
        status, location, body, ctype = fetch(old, path)
        results[path] = (status, location, body, ctype)
        if status == 200 and "<html" in body[:500].lower():
            for link in internal_links(body, old):
                if link not in seen:
                    queue.append(link)
        elif status in (301, 302) and location and location not in seen:
            queue.append(location)

    problems, expected, fixed = [], [], []
    for path in sorted(results):
        o_status, o_loc, o_body, o_type = results[path]
        n_status, n_loc, n_body, n_type = fetch(new, path)
        reason = known(path)
        if o_status == 404 or o_status >= 500:
            if n_status == 200 and path not in NEW_PAGES:
                fixed.append(f"{path}: old {o_status}, new 200")
            continue
        if reason:
            if (o_status, o_loc) != (n_status, n_loc):
                expected.append(f"{path}: old {o_status} {o_loc or ''} -> new {n_status} {n_loc or ''} ({reason})")
            continue
        if o_status != n_status or (o_loc or None) != (n_loc or None):
            problems.append(f"{path}: old {o_status} {o_loc or ''} / new {n_status} {n_loc or ''}")
            continue
        if o_status == 200 and o_type != n_type:
            problems.append(f"{path}: content type differs: old {o_type} / new {n_type}")
        if o_status == 200 and "<html" in o_body[:500].lower():
            for label, regex in (("title", r"<title>(.*?)</title>"), ("h1", r"<h1>(.*?)</h1>")):
                a, b = first(regex, o_body), first(regex, n_body)
                if a != b:
                    problems.append(f"{path}: {label} differs: old {a!r} / new {b!r}")

    built -= NEW_PAGES
    # every local stylesheet, script and image referenced by a new page must load
    assets = set()
    for path in sorted(built):
        _, _, body, _ = fetch(new, path)
        for ref in re.findall(r"""(?:src|href)=["'](/[^"'?#]+\.(?:css|js|png|jpe?g|gif|svg|ico|webp))""", body, re.I):
            assets.add(ref)
        for ref in re.findall(r"""'(/cache/[^'?]+)""", body):  # bundles chosen in JS
            assets.add(ref)
    for ref in sorted(assets):
        status, _, _, _ = fetch(new, urllib.parse.quote(ref))
        if status != 200:
            old_status, _, _, _ = fetch(old, urllib.parse.quote(ref))
            if old_status == 200:
                problems.append(f"{ref}: asset answers {status} (old site: 200)")

    for path in sorted(built - set(results)):
        problems.append(f"{path}: only on the new site")
    for path in sorted(built):
        if path in results and results[path][0] == 404:
            problems.append(f"{path}: built, but 404 on the old site")

    print(f"checked {len(results)} URLs from the old site, {len(built)} pages in _site")
    for title, items in (("expected differences", expected), ("old error, works now", fixed), ("PROBLEMS", problems)):
        if items:
            print(f"\n{title} ({len(items)}):")
            for item in items:
                print("  " + item)
    if not problems:
        print("\nno unexpected differences")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
