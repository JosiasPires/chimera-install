# Chimera Linux, installed the lean way

An interactive installer for [Chimera Linux](https://chimera-linux.org) that
sets up an encrypted system which boots **straight into a Unified Kernel Image**
— no bootloader, no menu, no unencrypted `/boot` — and optionally a small
Wayland desktop built on [bswc](https://codeberg.org/binkd/bswc).

<span class="badge">EFISTUB + UKI</span>
<span class="badge">booster initramfs</span>
<span class="badge">LUKS2, root fully encrypted</span>
<span class="badge">Secure Boot via sbctl</span>
<span class="badge">~517 MiB idle</span>
<span class="badge">MIT</span>

## Why this exists

Chimera's own tooling installs a fine system, but it assumes a bootloader and an
unencrypted `/boot`. Booting a UKI directly means the firmware loads one signed
file from the ESP, the kernel unlocks the root itself, and there is nothing left
on disk that an attacker with a screwdriver can read or replace. It is also the
fastest path to a login prompt — measured at **8.5 s** with a LUKS passphrase in
a 6 GiB VM.

The desktop half is deliberately small: `bswc` (a swc fork) as compositor,
`foot` as terminal, `mojito` as bar, `wawa` for the wallpaper, `rofi` for the
launcher. No Xwayland, no display manager, no session bus unless something
actually needs it.

<div class="grid">
<div class="card"><h3>Boot path</h3><p>EFISTUB + UKI, built with ukify and signed with sbctl when Secure Boot is on. systemd-boot and GRUB stay available as choices.</p></div>
<div class="card"><h3>Initramfs</h3><p>booster, compiled from source during the install: 12 MB instead of the 65 MB that initramfs-tools produces, with a rescue image kept beside it.</p></div>
<div class="card"><h3>Storage</h3><p>Single LUKS2 container (argon2id) holding ext4 root, GPT, ESP of 1 GiB, optional zram with <code>swappiness=100</code>.</p></div>
<div class="card"><h3>Session</h3><p>elogind + turnstiled, autologin on tty1, no display manager. The compositor starts from the shell, so logging out is just exiting it.</p></div>
</div>

## Quick start

In the Chimera live ISO, as root:

```sh
curl -fsSLO https://example.invalid/chimera-install.sh   # or copy it from a checkout
sh chimera-install.sh
```

Every question can be answered from a file instead, which is how the test suite
drives it:

```sh
sh chimera-install.sh -y -a answers.txt
```

A minimal one:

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

Nothing is written until the summary is confirmed.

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
- Optionally the bswc desktop, either as prebuilt `.apk` packages, built from
  git during the install, or left as cports templates for you to build yourself.

Head to [Install](install.html) for the walkthrough, or read
[Verification](verification.html) to see what has actually been executed and
what has not.
