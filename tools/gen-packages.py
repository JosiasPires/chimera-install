#!/usr/bin/env python3
"""Generate site/packages.md from site/_packages.template.md.

The package table is read from cports/*/template.py, so the published versions
cannot drift from what CI actually builds. Runs before `vitepress dev|build`
(the npm predev/prebuild hooks) and from `make site`.
"""

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEMPLATE = os.path.join(ROOT, "site", "_packages.template.md")
OUTPUT = os.path.join(ROOT, "site", "packages.md")
CPORTS = os.path.join(ROOT, "cports")


def field(src, key):
    m = re.search(rf'^{key}\s*=\s*"([^"]*)"', src, re.M)
    return m.group(1) if m else ""


def packages_table():
    rows = []
    # templates live one level down, under a category (cports/extra/<pkg>), so
    # walking only cports/* silently produced an empty table
    if not os.path.isdir(CPORTS):
        sys.exit(f"missing {CPORTS}")
    # only the categories that hold packages for a user: main/ carries the
    # category templates themselves (chimera-repo-extra), which are not
    # installable anything, and listing one on the site was simply wrong
    for cat in sorted(os.listdir(CPORTS)):
        if not os.path.isdir(os.path.join(CPORTS, cat)) or cat == "main":
            continue
        for name in sorted(os.listdir(os.path.join(CPORTS, cat))):
            tpl = os.path.join(CPORTS, cat, name, "template.py")
            if not os.path.isfile(tpl):
                continue
            src = open(tpl, encoding="utf-8").read()
            if (field(src, "pkgname") or name).startswith("chimera-repo-"):
                continue
            rows.append((field(src, "pkgname") or name, field(src, "pkgver"),
                         field(src, "pkgdesc")))

    out = ["| Package | Version | What it is |", "| --- | --- | --- |"]
    for name, ver, desc in rows:
        out.append(f"| `{name}` | `{ver}` | {desc} |")
    return "\n".join(out)


def main():
    if not os.path.isfile(TEMPLATE):
        sys.exit(f"missing {TEMPLATE}")
    body = open(TEMPLATE, encoding="utf-8").read()
    if "{{PACKAGES}}" not in body:
        sys.exit("the template has no {{PACKAGES}} placeholder")
    table = packages_table()
    with open(OUTPUT, "w", encoding="utf-8") as fh:
        fh.write(body.replace("{{PACKAGES}}", table))
    count = table.count("\n") - 1
    print(f"site/packages.md from {count} templates")
    return 0


if __name__ == "__main__":
    sys.exit(main())
