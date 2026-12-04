# Install

## Requirements

- Chimera Linux live ISO, booted in the mode you want to keep (UEFI is required
  for anything other than GRUB).
- x86_64, at least 4 GiB of disk, network access for `chimera-bootstrap` and the
  package repositories (`main` and `user`).
- Root shell in the live environment. The installer does not need to be on the
  ISO: it runs wherever a Chimera userland is, as long as `apk`, `chroot` and a
  network are available.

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
4. **Swap partition** (`0` for none) and **zram** (on by default, sized as a
   fraction of RAM).

**System**

5. Kernel (`linux-stable` / `linux-lts`), initramfs (`booster` /
   `initramfs-tools`), hostname, timezone, keymap, locale.
6. root password, then an optional unprivileged user with
   `wheel,video,input,render,audio,network`.
7. Network stack: `iwd` + `dhcpcd`, NetworkManager (with its own wifi backend
   choice), or nothing.

**Desktop** — only when the Wayland stack is enabled: the DRM driver, the source
of the packages, the shell extras (ble.sh, starship), file manager, and the
optional tools (rofi, notification daemon, bar, screenshot helper, image
viewer, wallpaper, fonts, browser), plus the screenlock. Everything optional is
**on by default**: the wizard asks what to leave out, not what to add.

**Services and packaging**: sshd, syslog-ng, the default editor, and whether to
leave the cports templates in the target.

A summary is shown before anything is written.

## Non-interactive

`sh chimera-install.sh -y -a answers.txt`, with one `KEY=VALUE` per line and `#`
for comments. Standard keys include:

```
DISK FIRMWARE SWAP_SIZE ZRAM ZRAM_FRAC FDE FDE_PASS ESP_SIZE KERNEL
INITRAMFS BOOTLOADER SECUREBOOT SBCTL_MS BOOT_FALLBACK TWO_PHASE HOSTNAME_T
TIMEZONE KEYMAP LOCALE NETSTACK NM_WIFI GRUB_SERIAL DESKTOP DRM_DRIVER
DESKTOP_SOURCE CPORTS CPORTS_TEMPLATES EXTRA_PKGS USER_NAME USER_GROUPS
USER_SHELL ROOT_PASS USER_PASS DKEEP EDITOR
FASTFETCH BLE STARSHIP FILEMANAGER WALLUST WALLPAPER WAYLAND_IMPL AUTOLOGIN
ROFI NOTIFIER MOJITO CHUM SWIV HST WAWA SPACEMONO ROFI_EMOJI BROWSER
PPD WLR_RANDR KMSCON SCREENLOCK SSHD SYSLOG PREBUILT_REPO PREBUILT_KEY
```

Unknown keys are an error: a typo does not get silently ignored.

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
| ESP (1 GiB, vfat) | `/EFI/Linux/chimera.efi` (the UKI), `/EFI/BOOT/BOOTX64.EFI` (same file), `/EFI/Linux/chimera.efi.prev`, `booster-<kver>.img`. The raw kernel is **not** kept: the UKI embeds it, and the copy only earned an unsigned-binary warning from `sbctl verify` |
| LUKS2 container | ext4 root, the whole rest of the disk |
| swap partition | optional, only if you asked for one |

With `BOOT_FALLBACK=yes` a second, initramfs-tools based image and a rescue UKI
are kept, so a broken booster does not leave you without a way in.
