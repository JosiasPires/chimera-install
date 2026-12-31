#!/usr/bin/env python3
"""Write index.html listings for the published apk repository.

GitHub Pages answers 404 for a directory that has no index, so the packages
could only be downloaded by knowing the exact file name (or by reading the
manifest). This writes one page per directory that matters:

    apk/index.html                 the manifest, the keys and the categories
    apk/keys/index.html            the signing key and the NAME file
    apk/extra/x86_64/index.html    every .apk, with size, ready to download

usage: apk-index.py <dir-that-holds-"apk">
"""

from __future__ import annotations

import html
import pathlib
import sys
import urllib.parse

STYLE = """
:root { color-scheme: light dark }
body { font: 14px/1.55 system-ui, -apple-system, sans-serif; margin: 2.5rem auto;
       max-width: 60rem; padding: 0 1.25rem; color: #1d1d1f }
@media (prefers-color-scheme: dark) { body { color: #e8e8ea; background: #17171a }
  a { color: #8ab4f8 } code { background: #26262b } th { border-color: #3a3a40 }
  td { border-color: #2a2a30 } }
h1 { font-size: 1.25rem; margin-bottom: .25rem }
p.lead { color: #666; margin-top: 0 }
table { border-collapse: collapse; width: 100%; margin-top: 1.25rem }
th, td { text-align: left; padding: .35rem .6rem; border-bottom: 1px solid #e2e2e6 }
th { font-size: .8rem; text-transform: uppercase; letter-spacing: .04em; color: #666 }
td.name { font-family: ui-monospace, SFMono-Regular, Menlo, monospace }
td.size, th.size { text-align: right; white-space: nowrap; color: #666 }
code, pre { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: .85rem }
pre { background: #f5f5f7; padding: .75rem 1rem; border-radius: 6px; overflow-x: auto }
"""


def human(size: int) -> str:
    value = float(size)
    for unit in ("B", "KiB", "MiB", "GiB"):
        if value < 1024 or unit == "GiB":
            return f"{value:.0f} {unit}" if unit == "B" else f"{value:.1f} {unit}"
        value /= 1024
    return f"{value:.1f} GiB"


def page(title: str, lead: str, rows: list[tuple[str, str, int, bool]],
         extra: str = "") -> str:
    """rows: (display name, href, size, is_dir)"""
    body = []
    for name, href, size, is_dir in rows:
        label = html.escape(name) + ("/" if is_dir else "")
        size_cell = "" if is_dir else human(size)
        body.append(
            f'<tr><td class="name"><a href="{urllib.parse.quote(href)}">{label}</a></td>'
            f'<td class="size">{size_cell}</td></tr>'
        )
    return (
        "<!doctype html>\n<html lang=\"en\"><meta charset=\"utf-8\">"
        f"<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
        f"<title>{html.escape(title)}</title><style>{STYLE}</style>"
        f"<h1>{html.escape(title)}</h1><p class=\"lead\">{html.escape(lead)}</p>"
        f"{extra}"
        '<table><thead><tr><th>file</th><th class="size">size</th></tr></thead><tbody>'
        + ("".join(body) or "<tr><td>nothing here yet</td><td></td></tr>")
        + "</tbody></table></body></html>\n"
    )


def listing(directory: pathlib.Path, *, skip: set[str]) -> list[tuple[str, str, int, bool]]:
    rows = []
    for entry in sorted(directory.iterdir(), key=lambda p: (p.is_file(), p.name)):
        if entry.name in skip or entry.name == "index.html":
            continue
        rows.append((entry.name, entry.name, 0 if entry.is_dir() else entry.stat().st_size,
                     entry.is_dir()))
    return rows


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("usage: apk-index.py <dir-that-holds-\"apk\">", file=sys.stderr)
        return 2
    root = pathlib.Path(argv[1])
    # accept both the directory that holds "apk" and the apk directory itself
    apk = root / "apk" if (root / "apk").is_dir() else root
    if not apk.is_dir():
        print(f"missing {apk}", file=sys.stderr)
        return 1

    # root of the repository: the manifest, the keys, the categories
    categories = [d for d in sorted(apk.iterdir()) if d.is_dir()]
    rows = []
    manifest = apk / "build-manifest.txt"
    if manifest.is_file():
        rows.append((manifest.name, manifest.name, manifest.stat().st_size, False))
    rows += [(d.name, d.name, 0, True) for d in categories]
    (apk / "index.html").write_text(page(
        "chimera-install apk repository",
        "Signed .apk packages built by CI. Pick a package to download it, or "
        "point apk at the category directory.",
        rows,
    ))

    # signing key
    keys = apk / "keys"
    if keys.is_dir():
        (keys / "index.html").write_text(page(
            "signing keys",
            "The public key and the NAME file that tells apk which key to expect. "
            "The installer copies both into the target.",
            listing(keys, skip=set()),
        ))

    # a flat directory (sources/) has no arch below it: list its files directly
    for category in categories:
        if category.name == "keys":
            continue
        subs = [d for d in category.iterdir() if d.is_dir()]
        if subs:
            continue
        (category / "index.html").write_text(page(
            category.name,
            "Upstream source tarballs, kept here because the original repositories "
            "are gone. cbuild verifies the sha256 pinned in the template.",
            listing(category, skip={"index.html"}),
        ))

    # one page per category/arch, with the install hint
    for category in categories:
        for arch in sorted(p for p in category.iterdir() if p.is_dir()):
            files = listing(arch, skip={"index.html"})
            if not files:
                continue
            # the repository URL is the category directory without the arch:
            # apk appends /<arch> itself, so ".../extra/x86_64" would be asked
            # for as .../x86_64/x86_64/APKINDEX.tar.gz, and a "v3" prefix would
            # look for Packages.adb (this repository publishes APKINDEX.tar.gz)
            url = f"https://josiaspires.github.io/chimera-install/apk/{category.name}"
            hint = (
                "<pre>doas sh -c 'echo \"" + html.escape(url) + "\" "
                "&gt; /etc/apk/repositories.d/03-chimera-install.list'\n"
                "doas apk update\n"
                "doas apk add neuwld neuswc charawc</pre>"
                f"<p class=\"lead\" style=\"margin-top:0\">repository: <code>{html.escape(url)}</code>"
                " &middot; <a href=\"../../keys/\">signing key</a>"
                " &middot; <a href=\"../../build-manifest.txt\">build manifest</a></p>"
            )
            (arch / "index.html").write_text(page(
                f"{category.name}/{arch.name}",
                f"{len([f for f in files if not f[3]])} files",
                files,
                extra=hint,
            ))
    print(f"wrote index.html into {apk} and its subdirectories")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
