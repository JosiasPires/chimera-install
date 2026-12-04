---
layout: home

hero:
  name: chimera-install
  text: Chimera Linux, installed without the usual layers
  tagline: Encrypted root, a Unified Kernel Image, no bootloader — and optionally a small Wayland desktop.
  actions:
    - theme: brand
      text: Install
      link: /install
    - theme: alt
      text: What has been verified
      link: /verification

features:
  - title: EFISTUB + UKI
    details: The firmware loads one signed file from the ESP and the kernel unlocks the root itself. Nothing that decides what boots sits outside the encrypted container.
  - title: booster
    details: A 12 MB initramfs with only the modules the machine needs — against 65 MB for initramfs-tools — and native LUKS2/argon2id unlock, so the initramfs needs no cryptsetup binary.
  - title: Secure Boot
    details: sbctl creates the keys, enrolls them (plus Microsoft's, so option ROMs and GPU firmware keep loading) and signs the UKI. Kernel updates stay signed through a hook.
  - title: Fast
    details: 8.5 s from firmware to a login prompt in a VM, LUKS passphrase included. No bootloader, no menu, no searching for a kernel.
  - title: Small session
    details: charawc compositor with its own bar and wallpaper, foot, rofi — no Xwayland, no display manager.
  - title: Honest defaults
    details: elogind and turnstiled always, logging opt-in, no automount daemon, and a verification page that separates what ran from what is only wired.
---

## Why this exists

Chimera's own tooling installs a fine system, but it assumes a bootloader and an
unencrypted `/boot`. Booting a UKI directly means there is nothing left on disk
that an attacker with a screwdriver can read or replace, and it is the shortest
path to a login prompt.

The desktop half is deliberately small: `charawc` as compositor — one Lua file
for the bar, the wallpaper, the tiling and the keys —, `foot` as terminal, `rofi` for the
launcher. The optional pieces — a file manager, a browser, a screen lock,
screenshots — are questions in the wizard, not assumptions.

## Quick start

In the Chimera live ISO, as root:

```sh
sh chimera-install.sh
```

Or non-interactive, which is how the test suite drives it:

```sh
sh chimera-install.sh -y -a answers.txt
```

```sh
DISK=/dev/nvme0n1
FIRMWARE=uefi
BOOTLOADER=efistub
FDE=yes
FDE_PASS=correct horse battery staple
INITRAMFS=booster
USER_NAME=you
USER_PASS=changeme
NETSTACK=iwd
DESKTOP=yes
```

Nothing is written until the summary is confirmed, and every package name is
checked against the repository index before the disk is touched.

## What you get

- A system that boots one signed `.efi` file from the ESP, asks for the LUKS
  passphrase, and comes up in dinit.
- `booster` as initramfs, with a second, independent initramfs-tools image for
  rescue if you want one (`BOOT_FALLBACK=yes`).
- Optional Secure Boot: enroll your own keys (plus Microsoft's, so option ROMs
  and GPU firmware keep loading), sign the UKI, and the firmware refuses
  anything unsigned from then on.
- A kernel hook that rebuilds the image and the UKI on every kernel update, and
  prunes the artifacts of kernels that are gone.
- Optionally the charawc desktop: `charawc`, `charabar` and `charactl` plus
  `neuswc`/`neuwld`, as `.apk` packages from this site's own repository. The
  installer compiles nothing; `cports/` in the repository is where those
  packages are built, by CI.

Continue with [Install](/install), or read [Verification](/verification) to see
what has actually been executed and what has not.
