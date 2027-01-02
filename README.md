# chimera-install

An interactive, single-file installer for a **lean Chimera Linux** system built
around a **pure Wayland** desktop (charawc / neuswc / neuwld), with optional full
disk encryption, a Booster initramfs, four different boot paths, zram swap,
`bash` as the login shell, `iwd` for wireless and `foot` as the terminal.

It is meant to be fetched and run from the Chimera live ISO (base image), not
from another distribution:

```sh
# inside the Chimera live environment, as root
fetch -qo chimera-install.sh \
  https://raw.githubusercontent.com/JosiasPires/chimera-install/main/chimera-install.sh
sh chimera-install.sh
```

The live image ships `fetch` (chimerautils); it has neither `curl` nor `wget`.
Prebuilt `apk` packages (the Wayland stack and luciole) come from this project's
own overlay, `https://josiaspires.github.io/chimera-install/apk/extra/x86_64`.

The script never touches anything outside the disk you select, and it refuses
to run unless it finds `chimera-bootstrap` (i.e. it thinks it is on a Chimera
live medium).

## What you get

| Area | Default | Alternatives |
| --- | --- | --- |
| Firmware | auto-detected | `uefi`, `bios` |
| Bootloader | `efistub` (UKI, no bootloader) | `uki` (UKI + systemd-boot menu), `systemd-boot`, `grub` |
| Secure Boot | off | `sbctl` signing of the UKI (`uki`, `efistub`; not offered with systemd-boot) |
| Root filesystem | `ext4` | — |
| Encryption | LUKS2, argon2id, root only | off |
| `/boot` | inside root | separate ext4 (GRUB + LUKS), or the ESP itself (systemd-boot / UKI) |
| Initramfs | `booster`, from this project's `.apk` | `initramfs-tools` (Chimera default) |
| Kernel | `linux-stable` | `linux-lts` |
| Network | `iwd` + `dhcpcd` | `networkmanager`, `none` |
| Shell | `bash` | any shell present in the target |
| Swap | zram only (`ram/N`, zstd, swappiness 100) | none — there is no disk swap partition |
| Desktop | charawc stack, prebuilt packages on request | built in CI from the cports templates in this repository |

Everything is asked interactively with `dialog` menus, and every answer can be
pre-seeded from a file. A summary is shown before anything is written; `Abort`
exits without touching the disk.

## Requirements

* A Chimera **live ISO** booted on the target machine (`base` image is enough;
  grab one from <https://chimera-linux.org/downloads/>).
* Network connectivity from the live system — this is a **network
  installation**, `chimera-bootstrap` downloads the base system from
  `repo.chimera-linux.org`. Wired networking works out of the box; wireless can
  be joined with `nmtui` or `apk add iwd && iwctl`.
* Root privileges (the live image logs in as `root` / `chimera`).
* A disk of at least 4 GiB (`-c` warns below 8 GiB; the ESP takes 1 GiB for the
  efistub/UKI/systemd-boot layouts and 512 MiB for GRUB).

Check the environment without touching disks:

```sh
sh chimera-install.sh -c
```

## Quick install

```sh
sh chimera-install.sh                    # interactive wizard
sh chimera-install.sh -y -a answers.txt  # non-interactive answer file
```

Ready-made answer files live in [`examples/`](examples/):

| File | What it installs |
| --- | --- |
| `answers-minimal.txt` | the smallest working system (no desktop, encrypted root) |
| `answers-desktop.txt` | EFISTUB + UKI + LUKS, charawc from the prebuilt overlay, thunar, swaylock, grim |
| `answers-luciole.txt` | the same desktop with **luciole** as file manager and portal file picker |

Other flags: `-l FILE` (log path), `-t DIR` (target mountpoint), `-c` (check
only), `-h`. The installer reads answers from `/dev/tty`, so it can also be
piped into a shell.

## Documentation

Detailed documentation is organized in the
**[project wiki](https://github.com/JosiasPires/chimera-install/wiki)**:

| Page | What is covered |
| --- | --- |
| [Installation](https://github.com/JosiasPires/chimera-install/wiki/Installation) | What you get, requirements, interactive walkthrough |
| [Answer files](https://github.com/JosiasPires/chimera-install/wiki/Answer-files) | Every answer key and flag (`XKBLAYOUT`, `XKBVARIANT`, `CLIPHIST`, `BLUETOOTH` included) |
| [Disk and encryption](https://github.com/JosiasPires/chimera-install/wiki/Disk-and-encryption) | Partition layouts, GPT, LUKS2 full-disk encryption |
| [Boot and initramfs](https://github.com/JosiasPires/chimera-install/wiki/Boot-and-initramfs) | GRUB, systemd-boot, EFISTUB/UKI, Secure Boot, Booster, kernel upgrades |
| [Desktop (charawc)](https://github.com/JosiasPires/chimera-install/wiki/Desktop) | `config.lua`, wallust, charabar, tiling, session, lock, screenshots, clipboard, file manager and portal |
| [System and services](https://github.com/JosiasPires/chimera-install/wiki/System-and-services) | zram, network, shell, terminal, services, logging, memory |
| [Verification](https://github.com/JosiasPires/chimera-install/wiki/Verification) | Tested paths and the render-node requirement |
| [Troubleshooting](https://github.com/JosiasPires/chimera-install/wiki/Troubleshooting) | Known errors and fixes |
| [FAQ](https://github.com/JosiasPires/chimera-install/wiki/FAQ) | Common tasks: wallpaper, keyboard layout, audio, logging, updates |
| [Repository and packages](https://github.com/JosiasPires/chimera-install/wiki/Repository-and-packages) | Layout, finding packages, site, CI build, signing |
| [Credits](https://github.com/JosiasPires/chimera-install/wiki/Credits) | Upstream projects and license |

Other useful links:

* Published documentation site: <https://josiaspires.github.io/chimera-install/>
* Package table and downloads: <https://josiaspires.github.io/chimera-install/packages.html>
* Answer file examples: [`examples/`](examples/)
* Open tasks and design notes: [`docs/TODO.md`](docs/TODO.md)

## Verification and CI

The installer paths (live ISO, LUKS2, all four boot paths, Secure Boot, Booster,
zram, two-phase install, charawc stack and package overlay) were verified in
QEMU/KVM; the full checklist is in the [Verification](https://github.com/JosiasPires/chimera-install/wiki/Verification)
wiki page. Pushes to `main` run the CI and publish the site plus the signed
`.apk` repository (the current stack includes `luciole 1.3.0`).

On real hardware, the luciole file manager uses about **69 MiB PSS / 166 MiB
RSS** (AMD Radeon `radeonsi`, river); the old >200 MiB figure was a VM
measurement using the llvmpipe software rasterizer. Details are in the
[Desktop](https://github.com/JosiasPires/chimera-install/wiki/Desktop) wiki page.

## Repository layout

```
chimera-install.sh          the generated single-file installer (POSIX sh)
src/                        installer sources, concatenated by tools/build-installer.sh
cports/extra/               cports templates for the packages Chimera lacks
cports/main/                the category template that publishes them
site/                       the VitePress documentation (published by CI)
tools/                      qemu-test.py, gen-packages.py, apk-index.py, build-installer.sh, check.sh
examples/                   answer files
extras/scripts/             shell helpers installed into ~/.local/bin
docs/                       design notes and the verification log
.github/workflows/pages.yml builds the site and the .apk repository
```

## License and credits

BSD-2-Clause (see [`LICENSE`](LICENSE)). Credits for Chimera Linux, booster,
charawc/neuswc/neuwld, bswc/neuipc and the other upstream projects are on the
[Credits](https://github.com/JosiasPires/chimera-install/wiki/Credits) wiki page.
