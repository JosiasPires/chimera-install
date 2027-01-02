# Packages

The compositor stack is not in Chimera's repositories, so it is published here as
a small apk repository, built from the templates in [`cports/`](https://github.com/JosiasPires/chimera-install/tree/main/cports)
by CI on every change.

The directory itself is browsable: open
[`/apk/extra/x86_64/`](https://josiaspires.github.io/chimera-install/apk/extra/x86_64/)
to see every package with its size and download one directly.

## Using the repository

```sh
# the key first: without it apk refuses the repository as untrusted
doas sh -c 'mkdir -p /usr/lib/apk/keys &&
    curl -fsSL https://josiaspires.github.io/chimera-install/apk/keys/ci.rsa.pub \
        -o /usr/lib/apk/keys/ci.rsa.pub'
# drop a file in repositories.d instead of overwriting /etc/apk/repositories:
# that file holds Chimera's own main and user repositories. No "v3" and no
# /x86_64 at the end: apk appends the architecture itself, and this repository
# publishes the v2 index (APKINDEX.tar.gz) -- a "v3" line would ask for
# Packages.adb. This is the line the installer writes.
doas sh -c 'echo "https://josiaspires.github.io/chimera-install/apk/extra" \
    > /etc/apk/repositories.d/03-chimera-install.list'
doas apk update
doas apk add neuwld neuswc charawc
```

The index is signed in CI and the public key is published at `/apk/keys/`. The
installer pins its sha256 in `PREBUILT_KEY_SHA256`, fetches the key and checks
the hash **before wiping the disk** (aborting on a mismatch), then installs the
verified key into the target before the first `apk add`. There is no
`--allow-untrusted` fallback.

The installer does all of this for you when you pick the prebuilt stack.
To use a different repository, set the three variables — in the answer file or
by editing the top of the script:

```sh
PREBUILT_REPO="https://USER.github.io/chimera-install/apk/extra/x86_64"
PREBUILT_KEY="https://USER.github.io/chimera-install/apk/keys/ci.rsa.pub"
PREBUILT_KEY_SHA256="<sha256 of that key file>"
```

A valid `APKINDEX.tar.gz` is what makes `apk` know these packages: they show up
in `apk info`, and `apk upgrade` can update them. If the index is missing or
broken, the installer falls back to installing the `.apk` files by URL, which
works but leaves them untracked.

## What is in it

{{PACKAGES}}

### Where the sources come from

`paddle1407` deleted the upstream repositories of `charawc`, `neuswc`, `neuwld`
and `charabar` in December 2026. The commits these packages build from are kept
as mirrors under `JosiasPires/{charawc,neuswc,neuwld}` (their `main` is the
pinned commit, the fork branches are preserved as `fork-*`), and the exact
tarballs are vendored in the project and published at
[`/apk/sources/`](https://josiaspires.github.io/chimera-install/apk/sources/).
CI builds from those tarballs, so nothing here depends on a forge outside this
project.

### neuwld and the GPUs

There is **one** `neuwld`, and it works on every GPU. Its first backend is
`gbm`, which asks Mesa for a renderer instead of naming a driver: on a virtual
machine it gets `virgl`, on AMD `radeonsi`, on Intel `iris` — the same package,
no variant to pick.

```
wld: EGL 1.5, GL renderer: virgl (AMD Radeon Graphics (radeonsi, renoir, ACO, ...))
wld: selected DRM backend gbm
```

If `gbm` cannot get a context, `neuwld` tries the 2D `amdgpu` SDMA backend
next, then the older `intel` and `nouveau` backends, and only then the *dumb*
DRM driver — which still draws, in software, so a machine without working EGL
is slow instead of dead. There is no GPU question in the installer, because
there is one package for every GPU.

The backend can be forced for debugging with `WLD_DRM_DRIVER=<name>`
(the names are `gbm`, `amdgpu`, `intel`, `nouveau`, `dumb`, in that priority
order) or one can be removed with `WLD_DRM_NO_<NAME>`. `~/start-charawc.sh` passes a shorthand through, and the installer asks which of
`gbm`, `amdgpu` or `dumb` to use when the charaWC stack is selected (answer key
`CHARAWC_DRIVER=`), writing that default into the launcher:

```sh
CHARAWC_DRIVER=gbm ~/start-charawc.sh      # Mesa EGL (first in the order)
CHARAWC_DRIVER=amdgpu ~/start-charawc.sh   # 2D SDMA 4.x backend (second)
CHARAWC_DRIVER=dumb ~/start-charawc.sh     # software (last)
```

### The amdgpu backend and its limits

Since `neuwld 0.1_git20261231` there is a second AMD path beside `gbm`: a 2D
backend on libdrm_amdgpu with no Mesa, GL or Vulkan. Fills and copies go
through the SDMA 4.x engine as indirect-buffer packets, scanout buffers live
in cached-GTT shadows that copy only the damaged boxes to a GTT+`CPU_GTT_USWC`
(VRAM + `CPU_ACCESS_REQUIRED` with `WLD_AMDGPU_SCANOUT=vram`) scanout BO, and
frames are submitted once with an asynchronous sync_file fence. On a Renoir
(`0x164c`, SDMA 4.0) with charaWC, 6 s runs at 60 fps:

| probe | amdgpu | gbm | dumb |
| --- | --- | --- | --- |
| fpsprobe 800x600, full damage (CPU ms) | 410 | 540 | 500 |
| fpsprobe 800x600, partial damage | 190 | 300 | 190 |
| fpsprobe 800x600, partial damage + alpha | 230 | 290 | 230 |
| fpsprobe 1600x900, full damage | 810 | 1090 | 1230 |
| fpsprobe 1600x900, partial damage | 270 | 450 | 330 |
| animprobe 1080p translucent | 1750 | 1620 | 2430 |
| compositor RSS during animprobe | ~16 MB | ~132 MB | ~49 MB |

The machine used had 18 GB of RAM (19.3 GB visible); the compositor itself is
small, the rest of the session dominates.

On GFX9 Renoir/gfx90c (`0x164c`, family RV external rev `0x91`, compute ring
9.0) the backend also blends `blend_region` and `blend_scaled` with GFX9
compute shaders by default when the area is at least 128x128 pixels;
`WLD_AMDGPU_COMPUTE=0` disables that and other GPUs never use the shaders.
The shaders are embedded in `neuwld` (no Mesa or LLVM at runtime);
`WLD_AMDGPU_MIN_PIXELS` and `WLD_AMDGPU_SCALED_MIN_PIXELS` override the
threshold, and `WLD_AMDGPU_STATS=1` prints the blend/scaled GPU and CPU
counters. Measured on the Renoir against pixman: animprobe 1080p translucent
1660 -> 1080 ms CPU and 7.51 -> 7.00 W; foot translucent scrolling 440 -> 320
ms and 9.19 -> 8.23 W; overview with scaling 1180 -> 643 ms and 6.56 -> 6.37 W,
with 60 fps unchanged in animprobe/foot and ~52 fps in the 6-card overview.
The overview caches each card's footer label in a backend buffer and groups
card rendering by engine (no CPU `wld_draw_text` mapping per frame). Partial-width
rectangles are filled by copying blocks from a solid 256x256 tile kept in a
16-entry LRU cache (4 MiB total; `WLD_AMDGPU_SOLID_TILE=128|256|512` selects the
tile edge for measurement), replacing one fill packet per row: measured
60.1 fps with 1 window, 60.1 fps with 2 windows and ~52 fps (50–58 across runs)
with 6 animated windows, screenshots pixel-identical to the previous renderer.
`super+Tab` opens the overview; with `appearance.titlebar.enabled = false`
there are no compositor titlebars anywhere, only the overview footer labels.

What the backend does **not** do:

* only SDMA 4.x with a ring (other AMD generations fall through to gbm/dumb);
* only `DRM_FORMAT_MOD_LINEAR` dma-bufs are imported/advertised;
* other GPUs, and areas under 128x128, keep CPU blending; text, cursor and
  `read_pixels` stay on the CPU, and overlapping scroll is a memmove (measured:
  SDMA via a scratch buffer was ~8x slower to complete);
* every scanout buffer keeps an extra 8 MiB cached GTT shadow at 1080p;
* `wp_viewporter`/`wp_viewport` is implemented in `neuswc` (mpv's `--vo=gpu`
  and `--vo=wlshm` work without a preload; `--vo=gpu --hwdec=vaapi` keeps
  VA-API active on H.264 1080p, 0 dropped frames, ~8.5% mpv CPU vs ~43% with
  `--hwdec=no`; the protocol validates destination `(0,0)` as `bad_value`, only
  `(-1,-1)` unsets it), but a client forced to `dmabuf-wayland` still fails on
  hwupload because the backend advertises only `DRM_FORMAT_MOD_LINEAR` while
  VA-API wants tiled NV12 surfaces.

Suspend/resume (`s2idle` and `deep`, 5 cycles each) and VT switching were
exercised on the Renoir with the compute path on: translucent client pixels
were checked before and after every cycle, the deep session's final stats
showed `blend_gpu=1227` and `blend_cpu=0`, and no GPU fault, timeout or reset
appeared in `dmesg`. The
Wi-Fi driver (`mt7921e`) logged `PM: failed to resume async: error -110` on
deep resume and the GPU occasionally refused D3hot in deep sleep without
breaking resume. The animated dma-buf client (`wl_buffer.release` after the
read fence, both implicit and `wp_linux_drm_syncobj_v1` explicit sync) was
exercised too; an external monitor could not be tested because no output was
connected (only `eDP-1`, `HDMI-A-1` disconnected).

### luciole and libc++

`luciole` is the odd one out: it is a C++23 application that needs two library
facilities libc++ does not implement — `std::move_only_function` and
`std::atomic<std::shared_ptr<T>>` (both feature macros are commented out in
`<version>`). Chimera's default C++ runtime is libc++: the `gcc` package carries
only the compiler, and the separate `gcc-stdc++-libs` package exists for
third-party prebuilt binaries, so luciole must not fall back to libstdc++.
`cports/extra/luciole/files/libcxx_compat.h`
provides both types and `prepare()` rewrites the references.

musl is not the problem: upstream verifies libstdc++ 15.2 on Alpine/musl, and the
`getdents64` failure in their issue #279 was fixed by moving to
`syscall(SYS_getdents64)`. The package builds with clang and links no libstdc++.

## Building a package yourself

The installer only installs. To change something (a patch, a different build
option) you build it on a Chimera system, as a regular user:

```sh
# the same cports commit the CI uses (it is pinned there; master is a moving
# target -- on 2026-12-27 a cbuild change broke file_modes in every template)
git clone https://github.com/chimera-linux/cports ~/cports
cd ~/cports && git checkout 65a51079d080293bb24768d25741bb1e6c0ea34a
cd - && cp -r cports/extra/* ~/cports/extra/ && cp -r cports/main/* ~/cports/main/
printf '\n[build]\ncategories = main user extra\n' >> ~/cports/etc/config.ini
# the git sources of the pinned commits are vendored in vendor/ and also
# published at /apk/sources/; cbuild reuses a file already in cports/sources/
mkdir -p ~/cports/sources
for d in vendor/*/; do mkdir -p ~/cports/sources/$(basename $d); cp $d*.tar.gz ~/cports/sources/$(basename $d)/; done
cd ~/cports && ./cbuild keygen && ./cbuild bootstrap && ./cbuild relink-subpkgs
./cbuild pkg extra/charawc
doas apk add --allow-untrusted ~/cports/packages/extra/x86_64/charawc-*.apk
```

`cbuild` refuses to run as root and needs bubblewrap, which is why this cannot
happen from inside the installer. `categories` needs `user` for the `-devel`
dependencies that live there (tomlplusplus for luciole), and `relink-subpkgs`
is what creates the subpackage symlinks — without it the build fails with
"subpackage ... is missing a symlink".


## How the packages are published

`.github/workflows/pages.yml` builds them on `ubuntu-24.04`:

1. install a static `apk` binary, `bubblewrap` and `ruff` (cbuild's linter);
2. allow unprivileged user namespaces, which the runner blocks by default;
3. check out `chimera-linux/cports` at the commit pinned in `CPORTS_REF` (master
   is a moving target: on 2026-12-27 a cbuild change dropped owner/group from
   `file_modes` and that rebuild failed), overlay our templates into `extra/`
   and the category template into `main/`, and declare them in `etc/config.ini`
   (`categories = main user extra`) — without Chimera's `user` repository the
   dependencies that live there (`tomlplusplus`, for luciole) are reported as
   missing;
4. copy the vendored tarballs (`vendor/<pkg>-<pkgver>/`) into
   `cports/sources/<pkg>-<pkgver>/`; cbuild reuses a source already there and
   never touches the network for it. The same tarballs are published at
   `/apk/sources/` for manual builds;
5. `./cbuild bootstrap` (and `relink-subpkgs`), then `./cbuild pkg extra/...`
   for each package whose template directory changed since the last manifest
   (everything is rebuilt if `CPORTS_REF` moved or on `workflow_dispatch`);
6. `./cbuild index` to produce a real, signed `APKINDEX.tar.gz` — the previous
   repository had a file with that name that was not even gzip, which is why
   `apk update` refused it;
7. deploy the packages and this site together to GitHub Pages.

Versions follow Chimera's convention: `<upstream version>_git<YYYYMMDD>` for git
snapshots (the date of the pinned commit), plain versions for releases.

### Two local patches to `neuswc`

Our `neuswc` package carries two patches the fork does not have yet. The first
one fixes stacking: a child view — a menu, a tooltip, a subsurface carrying
content — used to be stacked relative to its parent, so a window repainting over
that spot buried it: an application's context menu appeared *under* the
neighbouring window, or only in the gap between two windows. The patch shows
such a view and lifts it to the overlay layer, the same one the bar uses, keeps
it there when the parent is restacked (`restore_view_children`), and leaves it
below the lock layer, so a lock screen still covers a menu. Without it, menus
from GTK4 and Gecko clients are unusable.

The second one fixes popups opened by a client that has no grab
(`invalid_grab` in `xdg_shell.c`): the compositor cancelled the grab and the
popup never appeared, so a menu could not be opened at all without a pointer
grab — the case of a keyboard-invoked menu or a client that reopens a popup.
Both are in `cports/extra/neuswc/patches/`, which cbuild applies to every build.
