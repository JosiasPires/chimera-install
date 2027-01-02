# Installation

## What you get

| Area | Default | Alternatives |
| --- | --- | --- |
| Firmware | auto-detected | `uefi`, `bios` |
| Bootloader | `efistub` (UKI, no bootloader) | `uki` (UKI + systemd-boot menu), `systemd-boot`, `grub` |
| Secure Boot | off | `sbctl` signing of the UKI (`uki`, `efistub`; the systemd-boot path is not offered it) |
| Root filesystem | `ext4` | — |
| Encryption | LUKS2, argon2id, root only | off |
| `/boot` | inside root | separate ext4 (GRUB + LUKS), or the ESP itself (systemd-boot / UKI) |
| Initramfs | `booster`, from this project's `.apk` (source build only if the overlay lacks it) | `initramfs-tools` (Chimera default, always available) |
| Kernel | `linux-stable` | `linux-lts` |
| Shell | `bash` | any shell present in the target |
| Network | `iwd` + `dhcpcd` | `networkmanager`, `none` |
| Swap | none | zram only (`ram/N`, zstd, swappiness 100) — there is no disk swap partition |
| Terminal | `foot` | — |
| CPU microcode | detected (AMD/Intel) and loaded early | — |
| Desktop | charawc stack, prebuilt packages on request | built in CI from the cports templates in this repository |

Everything is asked interactively with `dialog` menus, and every answer can be
pre-seeded from a file (see [Answer files](/answer-files)).

## Requirements

* A Chimera **live ISO** booted on the target machine (`base` image is enough,
  the desktop images work too).
  * Grab one from <https://chimera-linux.org/downloads/>.
* Network connectivity from the live system — this is a **network
  installation**, `chimera-bootstrap` downloads the base system from
  `repo.chimera-linux.org`.
  * Wired: nothing to do, `dhcpcd`/NetworkManager in the live image picks it up.
  * Wireless: the live image has NetworkManager. Use `nmtui`, or
    `apk add iwd && iwctl`.
* Root privileges (the live image logs in as `root` / `chimera`).
* A disk of at least 4 GiB (`-c` warns below 8 GiB; the ESP takes 1 GiB for the
  efistub/uki/systemd-boot layouts and 512 MiB for GRUB).

The installer prints an environment check you can run without touching disks:

```sh
sh chimera-install.sh -c
```

## Interactive walkthrough

`sh chimera-install.sh` asks, in this order:

**Storage and boot**

1. **Target disk** — every block device ≥ 4 GiB that is not the live medium.
   *The disk is erased completely.*
2. **Firmware** — `uefi` or `bios` (only asked when the live session was booted
   in BIOS mode and you may want UEFI anyway).
3. **Boot path** — `efistub` (EFI stub + UKI, no bootloader, the default),
   `uki` (UKI plus a systemd-boot menu), `systemd-boot`, or `grub`.
   The two UKI paths then offer Secure Boot signing and, if enabled, whether to
   enroll **Microsoft's certificates** too (default: yes — without them, option
   ROMs, GPU firmware and shim-based chains stop loading).
4. **zram** (on by default, size as a fraction of RAM). There is no disk swap
   partition: this installer does not create one.
5. **Full-disk encryption** (optional): LUKS2 on the root partition; the
   passphrase is asked twice (`FDE=yes` + `FDE_PASS` in an answer file).

**System**

6. **Kernel** (`linux-stable` / `linux-lts`), **initramfs**
   (`booster` / `initramfs-tools`), **hostname**, **timezone**, **keymap**,
   **locale**.
7. **root password**, then an optional unprivileged user (name, password,
   supplementary groups; `wheel,video,input,render,audio,network` by default).
8. **Network stack** — `iwd`+`dhcpcd`, NetworkManager, or nothing; with
   NetworkManager you also pick the wifi backend (`iwd` / `wpa_supplicant`).

**Desktop (only when the Wayland stack is enabled)**

9. **Wayland stack** itself (one `neuwld` package covers every GPU; there is no
   DRM backend question).
10. **Shell** — bash + ble.sh + starship, each optional; fastfetch (Glenda);
    file manager, one of **thunar** (GTK3, `gvfs`) or **luciole** (native
    Wayland, GLES — it also becomes the portal file picker, see "File manager
    and file picker" below); whether to download a default wallpaper.
11. **Extra tools**, each one can be refused: rofi and its emoji mode, the
    notification daemon (`mako` or none), SpaceMono Nerd Font, browser
    (`librewolf` on `super+f`, or none), power-profiles-daemon, a forced screen
    mode (`SCREEN_MODE`). The bar is `charabar`, which the compositor starts
    with the values from its own config, so it is not a separate question.
12. **Desktop extras** — wlr-randr, the **screen lock** (`swaylock` on
    `super+l`), **screenshots** (`grim` + `slurp`), clipboard history
    (`cliphist` on `super+v`, with image/file-URI thumbnails in the rofi picker),
    optional Bluetooth (`BLUETOOTH=yes`: `bluez` + `bluetui`; `bluetoothd`
    enabled) and xdg-desktop-portal with its GTK backend.
13. **Optional apps** — `impala`, a TUI Wi-Fi manager for `iwd`, and
    `virt-manager` + QEMU/KVM (`IMPALA=yes`, `VIRT_MANAGER=yes` in the answer
    file). The VM option also enables the libvirt modular dinit services and adds
    the login user to the `libvirt` and `kvm` groups.

**Services**

14. **sshd**, **syslog-ng** (enabled by default; writes `/var/log/messages`;
    `SYSLOG=no` disables it), wireguard-tools + wg-quick + nftables + openresolv
    (`WIREGUARD=yes`, off by default) and the default **editor**. Nothing here is a packaging question: the desktop
    comes from `.apk` packages.

A summary is shown before anything is written; `Abort` exits without touching
the disk.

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

## Two-phase install

`TWO_PHASE=yes` splits the install in two: phase 1 writes the base system and a
temporary UKI, the machine reboots, and `~/finish-chimera-setup.sh` — running as
your user, after login — builds booster from source and produces the final UKI.

This exists because `cbuild` and a couple of builds refuse to run as root, and
because a kernel built for the real machine needs the machine. It costs one
extra reboot and about two minutes.
