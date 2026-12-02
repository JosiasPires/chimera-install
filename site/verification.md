# Verification

Everything below was executed in QEMU/KVM (6 GiB, 12 vCPU, virtio disk, OVMF)
and the evidence comes from the serial console, `/var/log/messages` or a screen
capture — not from reading the code. The same list lives in
[`docs/TODO.md`](https://github.com/) so it stays next to the source.

## Verified

| Item | Evidence |
| --- | --- |
| phase 1 install (ISO → disk, base-full, LUKS2) | disk settles at ~4.6 GB after 11–17 min |
| phase 2 (`TWO_PHASE=yes`) | `~/finish-chimera-setup.sh` in 2m07s–2m09s, ends with `Reboot:` |
| booster built from source | 12.2 MB image (the initramfs-tools one is 65 MB) |
| UKI replaced atomically | 25 MB, previous kept as `chimera.efi.prev` |
| Secure Boot, end to end | inside the installed system: `Setup Mode: ✓ Disabled`, `Secure Boot: ✓ Enabled`, `Vendor Keys: microsoft`; `sbctl list-files` holds both UKIs; `sbctl verify` is **clean** — 3 signed images, no ✗ line |
| boot through the signed UKI | `BdsDxe: starting Boot0005 "Chimera Linux" … \EFI\Linux\chimera.efi`, passphrase, `Unlocking...`, no `Begin: Loading essential drivers` anywhere |
| no raw kernel on the ESP | the UKI embeds kernel, initrd and microcode, so `/boot/vmlinuz-<kver>` is deleted after signing; `initrd.img-<kver>` only survives with `BOOT_FALLBACK=yes`, where the rescue image is rebuilt from it |
| desktop | bswc, bar, rofi, emoji picker, thunar, foot, librewolf — screenshots in `docs/img/` |
| zram | `zram-device@zram0` on boot, `swapon --show` |
| `SCREENLOCK=yes` | physlock builds against elogind, setuid, PAM in `/usr/lib/pam.d`, locks a VT (`root: Password:`) and unlocks through `system-login` |
| `KMSCON=yes` | kmscon v10.1.2 on tty1 serving a login, session registered by elogind, bswc draws while kmscon keeps tty1 |
| `CPORTS_TEMPLATES=yes` | templates, `cports-build` and `base-cbuild-host` in the target |
| `SYSLOG=yes` | `dinitctl status syslog-ng` = STARTED, messages in `/var/log/messages` |
| idle memory | 517 MiB of 5919; AnonPages ~32 MB; bswc 17 MB RSS |
| boot to login | 8.5 s (LUKS unlock 3.8 s) |

## Implemented, not yet exercised end to end

- **Pruning of removed kernels** — the refresh hook deletes the image, loader
  entry and per-kernel UKIs of kernels that are no longer in `/usr/lib/modules`.
  Proving it needs a real kernel upgrade cycle.
- **`NEUMENU=yes`** — the package is built and `super+a` points at
  `~/bin/appmenu.sh`; opening the menu in a live session is still a manual step.
- **A full `cports-build <pkg>`** — the installer side is verified, the complete
  cbuild run is not.
- **Microcode at boot** — the fusing is there and the image contains it, but a
  VM exposes no CPU microcode, so only the wiring can be checked.
- **Boot matrix rows** — grub + FDE, no-FDE, and initramfs-tools + systemd-boot
  have not been installed.
- **`FILEMANAGER=luciole`** — the `.apk` builds on Chimera (musl + libc++, see
  `cports/luciole/`) and the installer wires the portal to it, but it has not
  been started on an installed system yet.

## Known limits

- **freeway** (an alternative compositor over neuswc) stops at
  `wld/drm.h: file not found`: `neuwld` installs `wayland-client.pc` and
  `wayland-server.pc`, not that header.
- **No TPM/FIDO2 unlock**: `systemd-cryptenroll` is not packaged on Chimera, and
  booster's FIDO2 plugin needs a CGO build.
- **`dbx` is not applied** by `sbctl enroll-keys --microsoft`; without it Secure
  Boot does not reject revoked loaders. Applying dbx is irreversible, so it is
  your call, not a default.
