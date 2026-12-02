#!/usr/bin/env python3
"""Build the static site (docs + package index) into build/site.

Sources are the markdown files in site/ plus two generated pages: the package
table is read from cports/*/template.py so it cannot drift from the templates,
and the verification page comes from docs/TODO.md section 1.

Usage: python3 tools/mksite.py [--out DIR]
"""

import argparse
import html
import os
import re
import shutil
import sys

try:
    import markdown
except ImportError:
    sys.exit("needs the 'markdown' package: pip install markdown (or uv pip install markdown)")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE = os.path.join(ROOT, "site")

NAV = [
    ("index.html", "Overview"),
    ("install.html", "Install"),
    ("stack.html", "Wayland stack"),
    ("packages.html", "Packages"),
    ("verification.html", "Verification"),
    ("faq.html", "Notes & FAQ"),
]

CSS = """
:root{--bg:#1d2021;--fg:#d4be98;--dim:#928374;--accent:#a9b665;--accent2:#d8a657;
--card:#282828;--border:#3c3836;--code:#32302f}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--fg);
font:16px/1.65 ui-sans-serif,system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
a{color:var(--accent);text-decoration:none}
a:hover{text-decoration:underline}
header{border-bottom:1px solid var(--border);background:#1a1c1c;position:sticky;top:0;z-index:9}
.wrap{max-width:900px;margin:0 auto;padding:0 24px}
header .wrap{display:flex;flex-wrap:wrap;gap:8px 20px;align-items:center;
padding-top:14px;padding-bottom:14px}
.brand{font-weight:700;letter-spacing:.3px}
.brand span{color:var(--accent)}
nav{display:flex;flex-wrap:wrap;gap:16px;font-size:14px}
nav a{color:var(--dim)}
nav a.on{color:var(--fg);border-bottom:2px solid var(--accent)}
main{padding:40px 0 80px}
h1{font-size:34px;line-height:1.2;margin:0 0 8px}
h2{font-size:23px;margin:44px 0 10px;padding-top:8px}
h3{font-size:18px;margin:28px 0 8px;color:var(--accent2)}
p,li{color:var(--fg)}
.lede{font-size:19px;color:var(--dim)}
code{background:var(--code);padding:2px 6px;border-radius:4px;font-size:14px;
font-family:ui-monospace,SFMono-Regular,Menlo,monospace}
pre{background:var(--card);border:1px solid var(--border);border-radius:8px;
padding:14px 16px;overflow-x:auto}
pre code{background:none;padding:0;font-size:13.5px;line-height:1.5}
table{border-collapse:collapse;width:100%;margin:16px 0;font-size:15px;display:block;overflow-x:auto}
th,td{border-bottom:1px solid var(--border);padding:8px 10px;text-align:left;vertical-align:top}
th{color:var(--accent2);font-weight:600}
blockquote{border-left:3px solid var(--accent2);margin:16px 0;padding:2px 16px;color:var(--dim)}
hr{border:0;border-top:1px solid var(--border);margin:36px 0}
footer{border-top:1px solid var(--border);color:var(--dim);font-size:14px;padding:22px 0}
.badge{display:inline-block;border:1px solid var(--border);border-radius:20px;
padding:2px 12px;font-size:13px;color:var(--dim);margin:2px 6px 2px 0}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:16px;margin:20px 0}
.card{background:var(--card);border:1px solid var(--border);border-radius:10px;padding:16px 18px}
.card h3{margin-top:0}
.card p{margin:6px 0 0;color:var(--dim);font-size:15px}
"""

PAGE = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title} · chimera-install</title>
<meta name="description" content="{desc}">
<link rel="stylesheet" href="style.css">
</head>
<body>
<header><div class="wrap">
<div class="brand">chimera<span>-install</span></div>
<nav>{nav}</nav>
</div></header>
<main><div class="wrap">
{body}
</div></main>
<footer><div class="wrap">
Free software (MIT). Built from the same repository the installer lives in, so
the site cannot document a version that does not exist.
</div></footer>
</body>
</html>
"""


def packages_table():
    """Read the templates so the published versions cannot drift from cports/."""
    rows = []
    cdir = os.path.join(ROOT, "cports")
    for name in sorted(os.listdir(cdir)):
        tpl = os.path.join(cdir, name, "template.py")
        if not os.path.isfile(tpl):
            continue
        src = open(tpl, encoding="utf-8").read()
        get = lambda k: (re.search(rf'^{k}\s*=\s*"([^"]*)"', src, re.M) or [None, ""])[1]
        rows.append((get("pkgname") or name, get("pkgver"), get("pkgdesc"), get("url")))
    out = ["| Package | Version | What it is |", "| --- | --- | --- |"]
    for name, ver, desc, _url in rows:
        out.append(f"| `{name}` | `{ver}` | {desc} |")
    return "\n".join(out)


def render(name, body_md, title, desc, out_dir):
    body = markdown.markdown(
        body_md, extensions=["fenced_code", "tables", "attr_list", "sane_lists"]
    )
    nav = "\n".join(
        f'<a href="{href}"{" class=\'on\'" if href == name else ""}>{label}</a>'
        for href, label in NAV
    )
    html_doc = PAGE.format(title=html.escape(title), desc=html.escape(desc), nav=nav, body=body)
    with open(os.path.join(out_dir, name), "w", encoding="utf-8") as fh:
        fh.write(html_doc)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(ROOT, "build", "site"))
    args = ap.parse_args()
    out = args.out
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "style.css"), "w", encoding="utf-8") as fh:
        fh.write(CSS)

    pages = {
        "index.html": ("Overview", "Chimera Linux with EFISTUB, a UKI, booster and a suckless Wayland desktop"),
        "install.html": ("Install", "Installing Chimera Linux from the live ISO"),
        "stack.html": ("Wayland stack", "bswc, neuswc, neuwld, mojito and friends"),
        "packages.html": ("Packages", "Prebuilt apk packages for the Wayland stack"),
        "verification.html": ("Verification", "What has actually been executed"),
        "faq.html": ("Notes and FAQ", "Details that cost time, and why the defaults are what they are"),
    }
    for name in pages:
        src = os.path.join(SITE, name.replace(".html", ".md"))
        if not os.path.isfile(src):
            continue
        body = open(src, encoding="utf-8").read()
        if "{{PACKAGES}}" in body:
            body = body.replace("{{PACKAGES}}", packages_table())
        title, desc = pages[name]
        render(name, body, title, desc, out)
        print("wrote", name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
