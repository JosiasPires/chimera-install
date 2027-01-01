# Verification

Everything below was executed in QEMU/KVM (6 GiB, 12 vCPU, virtio disk, OVMF)
and the evidence comes from the serial console, `/var/log/messages` or a screen
capture — not from reading the code. The same items are in `docs/TODO.md` in the repository.

## Verified

| Item | Evidence |
| --- | --- |
| phase 1 install (ISO → disk, base-full, LUKS2) | disk settles at ~4.6 GB after 11–17 min |
| phase 2 (`TWO_PHASE=yes`) | `~/finish-chimera-setup.sh` in 2m07s–2m09s, ends with `Reboot:` |
| booster image | 12.2 MB (the initramfs-tools fallback is 65 MB) |
| UKI replaced atomically | 25 MB, previous kept as `chimera.efi.prev` |
| Secure Boot, end to end | inside the installed system: `Setup Mode: ✓ Disabled`, `Secure Boot: ✓ Enabled`, `Vendor Keys: microsoft`; `sbctl list-files` holds both UKIs; `sbctl verify` is **clean** — 3 signed images, no ✗ line |
| boot through the signed UKI | `BdsDxe: starting Boot0005 "Chimera Linux" … \EFI\Linux\chimera.efi`, passphrase, `Unlocking...`, no `Begin: Loading essential drivers` anywhere |
| no raw kernel on the ESP | the UKI embeds kernel, initrd and microcode, so `/boot/vmlinuz-<kver>` is deleted after signing; `initrd.img-<kver>` only survives with `BOOT_FALLBACK=yes`, where the rescue image is rebuilt from it |
| `FILEMANAGER=luciole` | installed from the overlay into the real system with package 1.0.0 (the package now ships 1.3.0); `luciole 1.0.0` runs on musl, opens a window under charawc (`[wayland] connected compositor=yes`, EGL 1.5, llvmpipe, 185 MiB RSS), registers `org.freedesktop.FileManager1` and `dev.noctalia.luciole` on the session bus, and `org.freedesktop.portal.FileChooser` answers `version 4` with `portals.conf` preferring `luciole` |
| kernel pruning | a real `linux-lts` install/remove cycle: adding it builds `booster-<new>.img` and rebuilds both UKIs; removing it logs `Pruning obsolete kernel`, deletes the booster image, config and initrd of the removed kernel, and rebuilds the UKIs back to the running one |
| desktop | charawc + charabar, rofi, emoji picker, cliphist picker, thunar, foot, librewolf; bar config follows waybar layout/colours; `charawc -C` accepts the generated config with XKB layout/variant |
| zram | `zram-device@zram0` on boot, `swapon --show` |
| `LOCKER=swaylock` | the package installs and the binding is written (`super+l`); wallust regenerated the swaylock config from a test wallpaper; locking a session end to end was not tested |
| `SYSLOG=yes` | `dinitctl status syslog-ng` = STARTED, messages in `/var/log/messages` |
| `cbuild` and the templates | end to end: `./cbuild keygen`, `./cbuild bootstrap` (559 MiB, 43 s) and `./cbuild pkg extra/charawc` produce an `.apk` that installs and runs. This is what CI does on every push |
| idle memory | 517 MiB of 5919; AnonPages ~32 MB; charawc under 20 MB RSS |
| amdgpu compute blend | on the Renoir/gfx90c backend: `blend_region` and `blend_scaled` compute shaders are on by default (128x128 minimum) and `WLD_AMDGPU_COMPUTE=0` disables them; 5x s2idle and 5x deep suspend/resume plus VT switches with the compute path on, translucent pixels checked before/after and no GPU faults/resets in `dmesg` |
| `wp_viewporter` / mpv | neuswc `e323a30` implements `wp_viewporter`/`wp_viewport`; mpv 0.42 `--vo=gpu` and `--vo=wlshm` play without `LD_PRELOAD` (0 frame drops, 60 Hz); `--vo=gpu --hwdec=vaapi` keeps VA-API active on H.264 1080p (0 dropped frames, ~8.5% mpv CPU vs ~43% with `--hwdec=no`); the `(0,0)` destination is rejected as `bad_value` per the XML, and `wl_surface.enter` is sent only after the first buffer so mpv's scale setup sees the output first |
| solid-fill tile / LRU | partial-width fills copy 256x256 blocks from a 16-entry LRU tile cache (4 MiB); 24 colours matched pixman with 8 evictions, eviction flushes/waits before reusing a tile; 128/256/512 comparison: 256 chosen (4 MiB, ~6.85 ms overview draw vs ~6.75 ms for 512) |
| overview + titlebars | with `appearance.titlebar.enabled = false`, focused and unfocused windows and the overview have zero titlebar pixels (only overview footer labels); overview with cached labels: 1/2/6 animated windows = 60.1/60.1/~52 fps in the test hardware; with mpv alone in the overview (30 fps video): ~56 redraws/s, 0 dropped video frames, no viewport errors |
| browser video | Brave on Wayland in the charaWC session plays a local H.264 video (`readyState=4`, 640x360, ~56 fps, no viewport errors in the charawc log) |
| boot to login | 8.5 s (LUKS unlock 3.8 s) |

## Implemented, not yet exercised end to end

- **Microcode at boot** — the fusing is there and the image contains it (the UKI
  grows by exactly the size of `/boot/amd-ucode.img`), but a VM exposes no CPU
  microcode, so only the wiring can be checked.
- **Boot matrix rows** — grub + FDE and initramfs-tools + systemd-boot have not
  been installed. (No-FDE is covered: EFISTUB + UKI + booster on a plain ext4
  root, booting to a login prompt.)

## Known limits

- **freeway** (an alternative compositor over neuswc) stops at
  `wld/drm.h: file not found`: `neuwld` installs `wayland-client.pc` and
  `wayland-server.pc`, not that header.
- **No TPM or FIDO2 unlock, by decision.** The LUKS passphrase is the only way
  in: TPM autounlock means an unsealed secret can be replayed against a
  compromised kernel, which defeats the point of signing the UKI, and FIDO2
  needs a CGO build of booster's plugin. Out of scope, not a gap.
- **`dbx` is not applied, by design.** `sbctl enroll-keys --microsoft` enrols
  PK/KEK/db and leaves the revocation list alone. dbx only matters against
  *revoked* bootloaders (BlackLotus-era bans); writing it is irreversible, can
  brick a machine with a bad list, and protects nothing that signing the UKI
  does not already protect here.
