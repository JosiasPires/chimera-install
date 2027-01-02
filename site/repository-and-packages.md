# Repository, packages and CI

The generated package table and download links are on the [Packages](/packages) page.

## What the install keeps

`base-full` plus a small package set on top, no firmware bundle unless the
hardware needs it, and `systemd-boot-ukify` only when a UKI is actually built.
Nothing is trimmed from `/var/cache/apk`, `apk-dist`, locales or fonts: it would
not change what runs.

### The repository key

The overlay at `josiaspires.github.io/chimera-install/apk` is signed. The index
carries a `.SIGN.RSA.<name>` block and the public key is published next to a
`NAME` file that says which name `apk` has to find in `/etc/apk/keys`; the
installer reads `NAME`, downloads that key and saves it under that name.

Without `APK_SIGN_KEY` in the repository secrets, CI generates a fresh key on
every run, so the published name changes each deploy and a system that already
trusts the old key stops verifying. Set the secret (PEM private key) to keep
`ci.rsa`/`ci.rsa.pub` stable.

### Build time in CI

One package dominates: measured on a full run, `luciole` takes about eight
minutes of the ten the `apks` job spends building, while `booster`, `neuwld`,
`neuswc`, `charawc` and `wallust` together take a little over one.

Measured: a full run takes about 13 minutes; a run where no package changed
takes **1.6 minutes**.

So the job does not rebuild what did not change. It publishes
`/apk/build-manifest.txt` listing, for every package, the `sha256` of its
`template.py` plus its `patches/` and the `.apk` that came out of it, together
with the `cports` ref. The next run downloads a package back from the published
repository instead of compiling it when that hash still matches; when the
`cports` ref moves, everything is rebuilt. To force a full rebuild, run the
workflow by hand with `rebuild_all` checked.

Only `cports/sources` is cached: the downloaded tarballs survive between runs.
The `bldroot` — a chroot with every makedepend installed through `apk` — is
deliberately **not** cached: it is ~820 MB, and tar aborts on `/etc/shadow`
(0000 permissions), so it is rebuilt on every run.


## Repository layout

> Pendências, backlog e decisões abertas: **[docs/TODO.md](https://github.com/JosiasPires/chimera-install/blob/main/docs/TODO.md)**

```
chimera-install.sh          the generated single-file installer (POSIX sh)
src/                        installer sources, concatenated by tools/build-installer.sh
cports/extra/               cports templates for the packages Chimera lacks
cports/main/                the category template that publishes them
site/                       the VitePress documentation (published by CI)
tools/                      qemu-test.py, gen-packages.py, apk-index.py, build-installer.sh, check.sh
examples/                   answer files
extras/scripts/             shell helpers installed into ~/.local/bin (powermenu, rofi-emoji, cliphist-menu)
docs/                       design notes and the verification log
.github/workflows/pages.yml builds the site and the .apk repository
```

## Finding a package

The index at <https://pkgs.chimera-linux.org/packages> matches names **exactly**
unless you use a wildcard, and it can search by what a package *provides*:

| Query | Finds |
| --- | --- |
| `name=*base*` | any package with "base" in the name |
| `name=cmd:chpasswd` | the package that installs that executable (`shadow`) |
| `name=so:libupower-glib.so.3` | whoever provides the library |
| `name=pc:libudev` | whoever provides the pkg-config file (`udev-devel`) |

That is how to answer "does this tool exist in Chimera?" without guessing a
package name:

```
cmd:chpasswd  -> shadow              cmd:mkfs.vfat -> dosfstools
cmd:sfdisk    -> util-linux-fdisk    cmd:bootctl   -> systemd-boot
cmd:mkswap    -> util-linux-mkfs     cmd:ukify     -> systemd-boot-ukify
cmd:openssl   -> openssl3            cmd:fetch     -> chimerautils-extra
pc:libudev    -> udev-devel  (udev-libs has the .so, not the .pc)
pc:freetype2  -> freetype-devel
```

Lessons that cost a rebuild each time they are forgotten:

* `udev-libs` is not enough to build against — `libudev.pc` ships in
  `udev-devel`.
* the package is `opendoas`, not `doas`.
* `main` is the base system and `user` is everything else (`iwd`, `rofi`,
  `thunar`, `librewolf`; `sway`, `foot` and `mako`, confusingly, are in `main`).
  The installer enables both, and it has to: half the desktop comes from `user`.
* on a live system, `apk search -x <name>` is exact and `apk search <term>` is
  not.

## The site and the package repository

`site/` is a [VitePress](https://vitepress.dev) site: `site/*.md` are the pages,
`site/.vitepress/config.mts` the navigation and `site/.vitepress/theme/gruvbox.css`
the theme. Both colour schemes are **gruvbox-material** (medium), with the
palette taken from sainnhe/gruvbox-material — dark `bg #282828` / `fg #d4be98`,
light `bg #fbf1c7` / `fg #654735`, accents red `#ea6962`, green `#a9b665`, yellow
`#d8a657`, blue `#7daea3`, magenta `#d3869b`, cyan `#89b482` (and their light
counterparts).

```sh
npm install        # once
make site          # tools/gen-packages.py + npm run build -> build/site
npm run dev        # local preview with hot reload
```

The package table on the Packages page is generated by `tools/gen-packages.py`
from `cports/*/*/template.py` (in practice `cports/extra/*/template.py`), so
the published versions cannot drift from what CI builds.

`.github/workflows/pages.yml` builds two things on every push to `main` that
touches its paths (`site/`, `cports/`, `tools/`, `docs/`, `vendor/`,
`package.json`, `package-lock.json`, `Makefile`, the workflow itself) and
deploys both to Pages:

| Path | What |
| --- | --- |
| `/` | the VitePress site (base path `/<repository>/`, taken from the event) |
| `/apk/extra/x86_64/` | the `.apk` packages plus a real `APKINDEX.tar.gz`; the directory has a generated `index.html`, so it opens in a browser and each package can be downloaded by clicking it |

Enable it once in the repository settings: **Settings → Pages → Source: GitHub
Actions**. Then point the installer at your own repository:

```sh
PREBUILT_REPO=https://USER.github.io/REPO/apk/extra/x86_64
```

With a valid index the installer adds the packages by name (`apk add neuwld
neuswc charawc`), so `apk` records them and can upgrade them. The previous
overlay published an `APKINDEX.tar.gz` that was not even a gzip stream, which is
why the old path had to list files through the GitHub API and install them by
URL; that fallback is still there for repositories without a usable index.

The repository index is signed in CI (`APK_SIGN_KEY` → `ci.rsa`, published at
`/apk/keys/`). The installer pins the sha256 of that public key in
`PREBUILT_KEY_SHA256`: it fetches the key and checks the hash **before wiping
the disk**, aborts on a mismatch, and installs the verified key into the target
before the first `apk add`, so packages verify as `signed repository`. There is
no `--allow-untrusted` fallback: a key that cannot be fetched or does not match
stops the install while the disk is still intact. Pointing at another repository
means setting `PREBUILT_REPO`, `PREBUILT_KEY` and `PREBUILT_KEY_SHA256` together.
