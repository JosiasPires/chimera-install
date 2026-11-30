# cports templates for the bswc Wayland stack

None of the packages bswc needs (`neuwld`, `neuswc`, `neuipc`, `bswc`) exist in
the Chimera binary repositories, so they belong in
[cports](https://github.com/chimera-linux/cports) — Chimera's own packaging
system — instead of being built by hand.

These templates are the starting point for that. Each one pins a real commit
and the checksum of the matching source archive (verified by downloading them),
so what is left to check is only the packaging mechanics:

| Package | Upstream | Pinned commit | sha256 |
| --- | --- | --- | --- |
| `neuwld` | <https://git.sr.ht/~shrub900/neuwld> (`amdgpu` branch) | `b619fb04867597ffe97498308d4910f6e5b1d2ae` | `669c0551…f42` |
| `neuwld` (no AMD) | same repo, `main` | `712fa71be579f3796b3cd500de87c736a8617dd7` | `6821c577…a03` |
| `neuswc` | <https://git.sr.ht/~shrub900/neuswc> | `0a80f1f8a1a0792c61eb74f42933ff09b95e7215` | `84c0220c…347` |
| `neuipc` | <https://codeberg.org/binkd/neuipc> | `d654f2fa0013237f1681fd1d8c6653a38c3cc753` | `8b9855ce…042` |
| `bswc` | <https://codeberg.org/binkd/bswc> | `f2d175af1c69a4ae75a40f8b31e60c1da8f45dd4` | `974e23ec…eab` |

> **Status:** the templates have not been built with `cbuild` yet. The build
> commands inside them are exactly the ones the installer runs successfully
> from source (`meson setup --prefix=/usr && ninja && meson install`,
> `bmake DERIVE=1`, `bmake install PREFIX=/usr`). The two things most likely to
> need a tweak are the unpacked directory name (`wrksrc`) and the install
> prefix/paths for `bswc`'s hand-written Makefile.

## Workflow

```sh
# on a Chimera system, as a *regular user* (cbuild refuses to run as root
# or inside a chroot)
apk add base-cbuild-host                 # python, apk, bwrap, git, flake8, black
git clone https://github.com/chimera-linux/cports ~/cports
cp -r cports/{neuwld,neuswc,neuipc,bswc} ~/cports/user/   # from this repository
cd ~/cports
./cbuild user/neuwld      # remember: the amdgpu template builds the amdgpu branch
./cbuild user/neuswc
./cbuild user/neuipc
./cbuild user/bswc
```

`cbuild` writes an apk repository under `cports/packages/<category>/<arch>/`.
Install from it either by pointing apk at it:

```
# /etc/apk/repositories.d/00-cports.list
/home/user/cports/packages/user
```

and copying `cports/etc/keys/*.pub` into `/etc/apk/keys`, or by installing the
`.apk` files directly with `apk add --allow-untrusted <file>.apk`.

## Notes

* `neuwld` has three branches: `main`, `amdgpu` and `notjustamdgpu`. The
  `amdgpu` branch is what the installer selects when you choose the AMD driver;
  for Intel/NVIDIA switch the template to `main` and pass `-Ddriver=intel` /
  `-Ddriver=nouveau` in `configure_args`.
* `neuswc` needs `libinput`, `libxkbcommon`, `pixman`, `libdrm`, `wayland` and
  `neuwld`; the X11 bridge is optional and is deliberately left out (pure
  Wayland).
* `bswc` builds with BSD make (`bmake`) and `DERIVE=1` disables the X11 bridge
  and produces a static binary.
* The old [wayland.fyi guide](https://thadathino.nekoweb.org/guides/waylandfyi_guide)
  documents musl-specific patches (`-Wno-implicit-function-declaration`,
  `gl_cleanup_*` → `gl_*_cleanup` renames). If a build fails on those, apply
  them with a `pre_build` patch in the template rather than editing sources by
  hand.
