# cports templates

Chimera does not package the compositor this desktop runs on, so it lives here
as [cports](https://github.com/chimera-linux/cports) templates. CI builds them
and publishes the result as a signed `.apk` repository next to the documentation
(`/apk/extra/x86_64` on this project's Pages site), which is what the installer
downloads. Nothing here is built on the target machine.

## What is in the `extra` category

| Package | Upstream | Notes |
| --- | --- | --- |
| `neuwld` | <https://github.com/JosiasPires/neuwld> (mirror; upstream deleted) | DRM/EGL layer. One build for every GPU: the gbm backend asks Mesa for the renderer, so AMD, Intel and NVIDIA use the same package |
| `neuswc` | <https://github.com/JosiasPires/neuswc> (mirror; upstream deleted) | compositor toolkit; `libswc` ships the protocols the desktop needs (output management, layer shell with exclusive zones, session lock, idle, pointer constraints, input methods, screencopy) |
| `charawc` | <https://github.com/JosiasPires/charawc> (mirror; upstream deleted) | the compositor, plus `charabar` and `charactl`. Links the system `libspng` (the copy inside the tarball is only a fallback for `build.sh`), and needs the `neuswc` tree for the bar's protocol headers, so `neuswc` is a second source and `prepare()` recreates the layout the Makefile expects |
| `booster` | <https://github.com/anatol/booster> | initramfs generator (not packaged upstream) |
| `luciole` | <https://github.com/noctalia-dev/luciole> | file manager; C++23, needs two types libc++ does not implement, see `files/libcxx_compat.h` |
| `wallust` | <https://codeberg.org/explosion-mental/wallust> | colour schemes from an image. Chimera is musl and upstream publishes a static musl build, so the template unpacks that instead of dragging cargo into the build container |

`main/` holds one template, `chimera-repo-extra`: the category template that
lets `cbuild` publish a repository *named* `extra` at all.

## Why a category of its own

Chimera's official tree has `main`; the `user` category is for packages on their
way in. Using `user` here worked until the day a package needed something that
lives in Chimera's own `user` repository: the build container mounts the
repositories matching the categories it was told to build, so `tomlplusplus`
(for luciole) was reported as missing. `extra` is that name, and the workflow
adds Chimera's `user` repository to the container explicitly.

### Upstream was deleted: the sources are vendored and mirrored here

`paddle1407` took `charawc`, `neuswc` and `neuwld` down (GitHub answers 404 for
all of them). The three projects are back as mirrors under this project's
account — <https://github.com/JosiasPires/charawc>, `.../neuswc`, `.../neuwld` —
restored from a fork that kept the history: `main` points at the commit this
project builds from, and the fork's own branches are kept as `fork-*`. The
archives served by the mirrors hash exactly like the original ones.

The tarballs are also kept in `vendor/<pkg>-<pkgver>/` in this repository, byte
identical (the `sha256` in the templates is unchanged), and published at
<https://josiaspires.github.io/chimera-install/apk/sources>. CI copies them into
`cports/sources/<pkg>-<pkgver>/` before building: cbuild reuses a source that is
already there and never touches the network, so a build cannot fail because a
repository or a fork went away. For a manual build, copy `vendor/*/` into
`~/cports/sources/` before `./cbuild pkg`, or let cbuild fetch from the mirror
URL in the template.

# Building one by hand

On a Chimera system, as a regular user (`cbuild` refuses to run as root or in a
chroot):

```sh
apk add base-cbuild-host                  # python, apk-tools, bwrap, git
git clone https://github.com/chimera-linux/cports ~/cports
cp -r cports/extra/* ~/cports/extra/      # from this repository
cp -r cports/main/*  ~/cports/main/
printf '\n[build]\ncategories = main extra\n' >> ~/cports/etc/config.ini
# luciole needs tomlplusplus-devel, which only Chimera's user repository has, and
# the container does not get it from the host: without this line the build stops
# with "target dependency 'tomlplusplus-devel' does not exist"
mkdir -p ~/cports/etc/apk/repositories.d
printf 'https://repo.chimera-linux.org/current/user\n' \
    > ~/cports/etc/apk/repositories.d/02-user.list
cd ~/cports
./cbuild keygen                            # once
./cbuild bootstrap                         # once
./cbuild pkg extra/charawc
```

The packages land in `~/cports/packages/extra/x86_64/`. Install them either by
adding that path to `/etc/apk/repositories.d/` and copying `etc/keys/*.pub` into
`/etc/apk/keys`, or directly with `apk add --allow-untrusted <file>.apk`.

The installer no longer leaves a checkout or a wrapper behind: the clone above
is the supported way to reproduce a build by hand.

## Template conventions

cbuild is strict, and each of these cost a build:

* the primary block has a fixed order — `pkgname pkgver pkgrel depends
  pkgdesc license url source source_paths sha256`. `sha256` goes last, and the
  linter says which line is out of place.
* a `license` whose text Chimera's `base-files` does **not** already ship (MIT,
  BSD, ...) needs the file installed (`self.install_license`) or packaging fails;
  the licenses `base-files` covers (Apache-2.0, GPL-*, LGPL-*, MPL-*) must not be
  installed. `booster` (Apache-2.0, no `install_license`) is the counterexample
  that makes the rule look absolute when it is not.
* when a source is unpacked next to another file, cbuild no longer flattens the
  single top-level directory, so `source_paths` is needed to keep the paths
  predictable.
* a source whose file name has no archive suffix cannot be extracted; `url>name`
  renames it on the way in (used for `LICENSE`).
* `install_man` and `install_completion` split into `-man`, `-doc`, `-bashcomp`,
  `-zshcomp` and `-fishcomp` subpackages automatically.

## Local patches on top of upstream

`extra/neuswc/patches/` holds fixes the fork does not carry yet. cbuild applies
every file in that directory before the build, sorted by name.

| patch | what it fixes |
|---|---|
| `0002-popup-parent-without-grab.patch` | a grabbing `xdg_popup` whose parent popup never grabbed is an `invalid_grab` per the protocol, and `neuswc` posted that error, which kills the client: luciole 1.0.0 creates a context menu with `grab = false` (`browser_page.cpp`: `config.grab = dismiss == PopupDismiss::OutsideClick`) and then a submenu of it, which does grab. The patch adopts the parent into the grab chain (marks it grabbed and inserts it into `popup_grab.popups`), so the submenu passes the topmost check and dismissing takes the whole menu down |
| `0001-child-views-above-parent.patch` | a child view (a menu, a tooltip, a subsurface carrying content) stayed stacked relative to its parent, so any window repainting over that spot buried it: the context menu of an application showed up *under* the neighbouring window, or only in the gap between windows. With it, a child that has a parent, is not a window and has a buffer is shown and pushed to `STACK_LAYER_OVERLAY` — the layer the shell panels use, above normal and pinned windows, below `STACK_LAYER_LOCK`, so a lock screen still covers a menu. It only restacks when the layer is still lower, because a client repaints its menu on every pointer motion and restacking each time makes the menu blink |

`extra/luciole/` carries no patch file: its `prepare()` rewrites two things in
the source instead, the libc++ gap header and a settings guard that treats
`ENOTSUP` from `std::filesystem::equivalent()` as fatal (the user sees
"cannot inspect base configuration: Not supported" and nothing is ever saved).
The settings rewrite is guarded: if the upstream text moves, the build stops with
a message naming the file. The compat-header rewrites are best-effort — a pattern
that disappears simply leaves that file alone, which shows up later as a compile
error rather than at prepare time.

The whole story, the measurements and the two approaches that were tried and
rejected are in [docs/popups.md](../docs/popups.md). When bumping `neuswc`,
re-check that the patch still applies: `cbuild` fails loudly on a hunk that does
not, but it is worth looking at whether upstream fixed it first (`neuswc`'s
README still lists subsurface support as experimental).
