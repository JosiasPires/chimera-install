# Install

## Requirements

- Chimera Linux live ISO, booted in the mode you want to keep (UEFI is required
  for anything other than GRUB).
- x86_64, at least 4 GiB of disk (`-c` warns below 8 GiB), network access for
  `chimera-bootstrap` and the package repositories (`main` and `user`).
- Root shell in the live environment. The installer does not need to be on the
  ISO: it runs wherever a Chimera userland is, as long as `chimera-bootstrap`,
  `apk`, `chroot` and a network are available (it refuses to start without
  `/usr/bin/chimera-bootstrap`).

## Getting the script

The live image ships `fetch` from chimerautils — it has no `curl` and no `wget`:

```sh
fetch -qo chimera-install.sh \
  https://raw.githubusercontent.com/JosiasPires/chimera-install/main/chimera-install.sh
sh chimera-install.sh
```

On a system that does have `curl`, `curl -fsSL <same URL> | sh` works too. Piping
is safe: the prompts read and write `/dev/tty`, never stdin.

The prebuilt packages the desktop step installs come from this project's own
overlay, `https://josiaspires.github.io/chimera-install/apk/extra/x86_64` — that
is the default in the script and needs no configuration.

## The walkthrough

`sh chimera-install.sh` asks, in this order:

**Storage and boot**

1. **Target disk** — every block device ≥ 4 GiB that is not the live medium.
   *The disk is erased completely.*
2. **Firmware** — `uefi` or `bios`, asked only when the live session booted in
   BIOS mode.
3. **Boot path** — `efistub` (EFI stub + UKI, no bootloader; the default),
   `uki` (UKI plus a systemd-boot menu), `systemd-boot`, or `grub`. The two UKI
   paths then offer Secure Boot signing and whether to enroll Microsoft's
   certificates as well.
4. **zram** (on by default, sized as a fraction of RAM). There is no disk swap
   partition: the installer never creates one.
5. **Full-disk encryption** (optional): LUKS2 on the root partition; the
   passphrase is asked twice.

**System**

6. Kernel (`linux-stable` / `linux-lts`), initramfs (`booster` /
   `initramfs-tools`), hostname, timezone, keymap, locale.
7. root password, then an optional unprivileged user with
   `wheel,video,input,render,audio,network`.
8. Network stack: `iwd` + `dhcpcd`, NetworkManager (with its own wifi backend
   choice), or nothing.

**Desktop** — the wizard first asks whether to install the Wayland stack
(`charawc`, `neuswc`, `neuwld` and `wallust` from this project's repository; one
`neuwld` package covers every GPU, so there is no DRM backend question), then
the file manager (`none` / `thunar` / `luciole`), whether to download a default
wallpaper, and the optional pieces: shell extras (fastfetch, ble.sh, starship),
rofi and its emoji mode, the notification daemon (`mako` or none), SpaceMono
Nerd Font, a browser (`librewolf` on `super+f`, or none), clipboard history (`cliphist` on `super+v` when `ROFI=yes`), power-profiles-daemon,
a forced screen mode (`SCREEN_MODE`), the screen lock (`swaylock` on
`super+l`), screenshots (`grim` + `slurp`), clipboard history (`cliphist` on
`super+v`) and xdg-desktop-portal with its
GTK backend. The bar is not a question: `charabar` is started by the compositor
from its own config.

**Services**: sshd, syslog-ng, wireguard-tools + openresolv and the default
editor. The desktop packages come from this project's repository and none of
them is compiled on the target (`TWO_PHASE=yes` is the exception: its second
stage builds booster; `ble.sh`, when selected, is cloned and built too).

A summary is shown before anything is written.

## Non-interactive

`sh chimera-install.sh -y -a answers.txt`, with one `KEY=VALUE` per line and `#`
for comments. Standard keys include:

```
DISK FIRMWARE ZRAM ZRAM_FRAC FDE FDE_PASS ESP_SIZE KERNEL INITRAMFS
BOOTLOADER SECUREBOOT HOSTNAME_T TIMEZONE KEYMAP LOCALE NETSTACK
GRUB_SERIAL DESKTOP EXTRA_PKGS
USER_NAME USER_GROUPS SBCTL_MS WALLPAPER_URL USER_SHELL ROOT_PASS
USER_PASS DKEEP DROP_INITRAMFS_TOOLS BOOT_FALLBACK TWO_PHASE FASTFETCH
BLE STARSHIP FILEMANAGER WALLPAPER AUTOLOGIN ROFI NOTIFIER SPACEMONO
EXTRAS_URL PPD WLR_RANDR PORTALS WIREGUARD ROFI_EMOJI BROWSER LOCKER
SCREENSHOT PREBUILT_REPO PREBUILT_KEY PREBUILT_KEY_SHA256 SSHD SYSLOG NM_WIFI EDITOR
EDITOR_BIN APK_CACHE_DEV APK_CACHE_FORMAT KERNEL_EXTRA SCREEN_MODE
```

Unknown keys are an error: a typo does not get silently ignored. Keys from the
previous stack (`MOJITO`, `WAWA`, `SWIV`, `CHUM`, `WALLUST`, `SCREENLOCK`,
`WAYLAND_IMPL`, `KMSCON`, `SWAP_SIZE`, `HST`, `NEAR`, `DESKTOP_SOURCE`,
`CPORTS`, `CPORTS_TEMPLATES`) and `DRM_DRIVER` (there is one `neuwld` for every
GPU now) are recognised and ignored with a warning, so an old file still
installs.

Other flags: `-l FILE` (log), `-t DIR` (target mountpoint), `-c` (check only,
nothing is written), `-y` (skip the final confirmation), `-h`.

## Two-phase install

`TWO_PHASE=yes` splits the install in two: phase 1 writes the base system and a
temporary UKI, the machine reboots, and `~/finish-chimera-setup.sh` — running as
your user, after login — builds booster from source and produces the final UKI.

This exists because `cbuild` and a couple of builds refuse to run as root, and
because a kernel built for the real machine needs the machine. It costs one
extra reboot and about two minutes.

## Disk layout

| Path | What |
| --- | --- |
| ESP (1 GiB, vfat; 512 MiB when GRUB is chosen; GRUB on BIOS gets a 1 MiB BIOS boot partition and no ESP) | `/EFI/Linux/chimera.efi` (the UKI), `/EFI/BOOT/BOOTX64.EFI` (same file), `/EFI/Linux/chimera.efi.prev`, `booster-<kver>.img`. The raw kernel is **not** kept: the UKI embeds it, and the copy only earned an unsigned-binary warning from `sbctl verify` |
| `/boot` (ext4, 1 GiB) — **only GRUB + FDE** | with GRUB the kernel and initramfs have to sit outside the LUKS container, so `/boot` is its own unencrypted filesystem |
| LUKS2 container | ext4 root, the rest of the disk |

With `BOOT_FALLBACK=yes` a second, initramfs-tools based image and a rescue UKI
are kept, so a broken booster does not leave you without a way in.
