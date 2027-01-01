# Credits


* [Chimera Linux](https://chimera-linux.org) — distribution, `chimera-bootstrap`,
  `dinit-chimera`, `console-setup`, docs.
* [booster](https://github.com/anatol/booster) — initramfs generator.
* paddle1407's charawc — the compositor, its bar (`charabar`) and control client
  (`charactl`), plus the neuswc / neuwld it is built on (a `swc`/`wld` fork, with
  the wayland protocols this desktop needs). The original repositories were
  deleted in December 2026; this project keeps restored mirrors at
  [JosiasPires/charawc](https://github.com/JosiasPires/charawc) (and `neuswc`,
  `neuwld`), built from a fork that preserved the history, and vendors the
  pinned source tarballs under `vendor/`.
* binkd's [bswc](https://codeberg.org/binkd/bswc) and
  [neuipc](https://codeberg.org/binkd/neuipc) — the stack this one replaced;
  the reasoning is in `docs/REVIEW.md`.
* shrub900's neuwld / neuswc — the forks `bswc` was built on, which
  paddle1407's tree descends from.
* The old [wayland.fyi guide](https://thadathino.nekoweb.org/guides/waylandfyi_guide)
  for the build ordering and the musl quirks (`-Wno-implicit-function-declaration`,
  the gl function renames) — treated as hints, not as gospel.

License: BSD-2-Clause (see `LICENSE`).
