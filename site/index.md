---
layout: home

hero:
  name: chimera-install
  text: Chimera Linux, installed the lean way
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
    details: Built from source during the install, it produces a 12 MB initramfs with only the modules the machine needs — against 65 MB for initramfs-tools.
  - title: Secure Boot
    details: sbctl creates the keys, enrolls them (plus Microsoft's, so option ROMs and GPU firmware keep loading) and signs the UKI. Kernel updates stay signed through a hook.
  - title: Fast
    details: 8.5 s from firmware to a login prompt in a VM, LUKS passphrase included. No bootloader, no menu, no searching for a kernel.
  - title: Small session
    details: bswc compositor, foot, mojito bar, wawa wallpaper, rofi — no Xwayland, no display manager. 517 MiB idle, most of it kernel.
  - title: Honest defaults
    details: elogind and turnstiled always, logging opt-in, no automount daemon, and a verification page that separates what ran from what is only wired.
---

## Why this exists

Chimera's own tooling installs a fine system, but it assumes a bootloader and an
unencrypted `/boot`. Booting a UKI directly means there is nothing left on disk
that an attacker with a screwdriver can read or replace, and it is the shortest
path to a login prompt.

The desktop half is deliberately small: `bswc` (a swc fork) as compositor,
`foot` as terminal, `mojito` as bar, `wawa` for the wallpaper, `rofi` for the
launcher. Optional pieces — kmscon as the console, physlock as the screen lock,
a bar, a file manager — are questions in the wizard, not assumptions.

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
DESKTOP_SOURCE=prebuilt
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
- Optionally the bswc desktop, either as prebuilt `.apk` packages from this
  site's own repository, built from git during the install, or left as cports
  templates for you to build yourself.

Continue with [Install](/install), or read [Verification](/verification) to see
what has actually been executed and what has not.
