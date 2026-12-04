# Design notes and packaging research

Everything here was gathered by inspecting the Chimera 2026-11-03 `x86_64` base
live ISO (erofs image), the `repo.chimera-linux.org` indices and the Chimera
documentation. It is kept in the repository because it explains *why* the
installer does what it does, and because it saves the next person the same
digging.

## Repositories

apk v3 reads `/usr/lib/apk/repositories.d/*.list` and
`/etc/apk/repositories.d/*.list`. Chimera ships only `main` by default:

```
set -default CHIMERA_REPO_URL=https://repo.chimera-linux.org
set -default CHIMERA_REPO_RELEASE=current

v3 ${CHIMERA_REPO_URL}/${CHIMERA_REPO_RELEASE}/main
```

`iwd`, `sway`, `foot`… live in `user`, which has to be added (the
installer writes `/etc/apk/repositories.d/02-repo-user.list` — also inside the
target, otherwise `apk add iwd` fails there).

Index format in use: `APKINDEX.tar.gz` under
`https://repo.chimera-linux.org/current/{main,user}/x86_64/` — it is **not** a
tarball of a text index (it is the v3 ADB format), so it cannot be read with
`tar`/`grep` the way Alpine's can.

## Package availability (checked against the live index)

| Need | Package | Repo |
| --- | --- | --- |
| shell | `bash` | main |
| wireless | `iwd`, `iwd-dinit` | user |
| terminal | `foot`, `foot-terminfo` | main |
| bootloaders | `grub`, `grub-x86_64-efi`, `grub-i386-pc`, `systemd-boot`, `systemd-boot-ukify`, `sd-tools`, `limine` | main |
| signing | `sbctl` (0.18) | main |
| zram | `dinit-chimera` (helper), `util-linux-zramctl` | main |
| initramfs | `initramfs-tools`, `dracut-install`, `cryptsetup-scripts-initramfs-tools` | main |
| build (charawc, neuswc, neuwld) | `llvm-clang`, `binutils`, `bmake`, `meson`, `samurai`, `pkgconf` | main |
| wayland libs | `wayland`, `wayland-protocols`, `libinput`, `libxkbcommon`, `pixman`, `libdrm`, `udev-libs` | main |
| fonts | `fonts-dejavu` | main |

Missing from Chimera's repositories, and therefore built by this project's CI
from the templates in `../cports` and published as an `.apk` repository:

* `booster` — the initramfs generator. Was built from source with Go on the
  target in an earlier version; now it is a package like the rest.
* `neuwld`, `neuswc`, `charawc` — the compositor stack (see `cports/README.md`).
* `luciole` — the file manager, which also ships the portal's FileChooser.
* `gnu-make` does not exist under that name, `bmake` does; `make` is not in the
  base image either.
* `parted`/`gdisk` are not in the base image; `sfdisk` (util-linux) is.

## Base package split

```
base-bootstrap          # container base: musl, chimerautils, apk, base-files
base-full-minimal  ->   base-full
base-full-console  ->   base-full          (kbd, console-setup, nyagetty)
base-full-core     ->   base-full          (chimera-install-scripts, dinit-chimera, turnstile)
base-full-firmware ->   base-full          (all firmware-linux-*, ~hundreds of MiB)
base-full-session  ->   base-full          (elogind, dbus, polkit, rtkit)
base-full-kernel   ->   base-full          (base-kernel, base-kernel-udev)
```

`base-full` never installs a kernel; `linux-stable` / `linux-lts` are explicit.

## dinit specifics

* Services live in `/usr/lib/dinit.d`, admin links in `/etc/dinit.d/boot.d`.
* `dinitctl enable <svc>` only works while `dinit` is running, so the installer
  uses `dinitctl --offline enable` inside the chroot: that writes the link and
  validates that the service resolves, without a running dinit.
* Packages ending in `-dinit-links` install default-enabled links under
  `/usr/lib/dinit.d/boot.d` (elogind, dbus, udevd, turnstile…), so those do not
  need to be enabled manually.
* `zram-device` is a scripted service that must be enabled *and* have a config
  in `/etc/dinit-zram.conf` or `/etc/dinit-zram.d/*.conf`. Its helper only
  creates the device and runs `mkswap`; `swapon` comes from the fstab swap
  entry.

## Bootloader/boot-path constraints found while testing

* `grub-install` refuses a root on LUKS unless `GRUB_ENABLE_CRYPTODISK=y`, and
  with it you get two passphrase prompts. Separate `/boot` avoids the problem.
* `grub-install` for UEFI fails with `EFI variables are not supported on this
  system` when the live session was booted in BIOS mode; `--no-nvram
  --removable` (GRUB) and `--no-variables` (bootctl) are the workarounds.
* systemd-boot wants the ESP at `/boot` (or a separate XBOOTLDR partition), not
  `/boot/efi`; hence the layout switch when a non-GRUB bootloader is chosen.
* `gen-systemd-boot` generates entries from `/boot/vmlinuz-*` +
  `/boot/initrd.img-*`; booster images here are `booster-<kver>.img`, so the
  installer writes the loader entries itself instead of relying on it.

## Booster on Chimera

* Build: `go build` in `generator/` and `init/` with `CGO_ENABLED=0`
  (Go 1.27 from `main` produces static binaries that run on musl).
* Install: generator → `/usr/bin/booster`, init → `/usr/lib/booster/init`.
* The CLI in 0.13 has **no** `--kernel-cmdline`; the cmdline comes from the
  bootloader at boot time.
* `vconsole: true` requires `/etc/vconsole.conf` (systemd-format `KEYMAP=`).
  Chimera itself uses `console-setup` + `/etc/default/keyboard`, so the
  installer writes both.
* Chimera's kernel package ships the module tree twice
  (`<ver>/kernel/...` and `<ver>/apk-dist/kernel/...`). Booster's `Bimap`
  indexes by module name and keeps only one path per name, so `modules.dep`
  lookups for the `kernel/...` entries fail:

  ```
  modules.dep: unable to resolve module name for kernel/arch/x86/events/amd/power.ko.zst
  ```

  Moving `apk-dist` out of the modules directory while building (and back
  afterwards) is enough. Renaming it in place does **not** work: booster walks
  every directory.
* Resulting image: ~12 MiB (zstd), contains `dm_crypt.ko`, `ext4`, keymap data
  and the native LUKS unlock code — no `cryptsetup` binary needed in the
  initramfs.

## Sizes measured in the test VM (24 GiB virtio disk, LUKS2, base-full)

| Thing | Size |
| --- | --- |
| `base-full` + kernel + firmware + extras (installed tree) | ~1.7 GiB during package installation, before cleanup |
| Booster image (`/boot/booster-<kver>.img`) | 12 MiB |
| `initrd.img-<kver>` written by the kernel hook (initramfs-tools) | ~64 MiB |
| Go toolchain (build-time only) | ~120 MiB |

That is what makes the `< 100 MiB` target a *custom-kernel + no-firmware +
no-toolchain* problem, not an installer problem — see the README section of the
same name.

## Useful one-liners used during the research

```sh
# what does a package depend on / provide (from the web index)
curl -s 'https://pkgs.chimera-linux.org/packages?name=*base*&arch=x86_64'

# what is installed in the live image
grep -A30 '^P:iwd$' /lib/apk/db/installed

# bootctl without EFI variables
bootctl --esp-path=/boot install --no-variables

# zram by hand
echo '(/ ram 4)' ; # size expression, see /etc/dinit-zram.conf
```
