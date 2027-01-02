# Verification status


Tested in QEMU/KVM (6 GiB RAM, 12 vCPU, virtio disk, OVMF):

| Path | Status |
| --- | --- |
| Live ISO boot, network, `apk update` from live | verified |
| LUKS2 + ext4 + `chimera-bootstrap` (network install) | verified |
| Package installation from both repositories (`main` + `user`) | verified |
| Booster (from the published `.apk`; source build exercised as fallback) and image generated (12 MiB, `dm_crypt`) | verified |
| Separate `/boot` layout for GRUB + FDE | verified |
| GRUB UEFI/BIOS install | verified up to the `efivars` caveat (see Troubleshooting) |
| systemd-boot / UKI install | verified: firmware -> systemd-boot (removable path) -> UKI -> booster -> dinit -> login prompt on ttyS0 |
| LUKS unlock with the chosen keymap | verified (br-abnt2, passphrase accepted) |
| zram | verified: `zram-device@zram0` comes up on boot with the drop-in in `/etc/dinit-zram.d/` |
| root login over the serial console | verified: the installer writes `agetty-serial` when the cmdline has `ttyS0` |
| two-phase install (`TWO_PHASE=yes`) | verified end to end: phase 1, reboot, `~/finish-chimera-setup.sh` (2m09s), reboot into the booster UKI |
| Secure Boot, end to end | verified on the installed machine: `Setup Mode: ✓ Disabled`, `Secure Boot: ✓ Enabled`, `Vendor Keys: microsoft`, both UKIs in the `sbctl` database, `sbctl verify` clean (no ✗), and `BdsDxe: starting Boot0005 "Chimera Linux" … \EFI\Linux\chimera.efi` → `Enter passphrase` → `Unlocking...` |
| charawc stack | verified on an installed system (968 packages, `virtual-1` 1280x800 on virgl): `charawc 0.1_git20261014`, `neuswc` and `neuwld` from `/apk/extra`, the bar showing workspaces/`foot`/clock/network, `foot` tiled in master with 10 px gaps and clear of the bar, and the PNG wallpaper drawn by the compositor |
| `charawc -C` on the generated config | verified: accepts the file; and the installer now reports what it prints, because the exit status is 0 even when the compositor falls back to its defaults |
| `charawc` on a machine with no DRM device | refuses to start; the installer warns when there is no `/dev/dri/card*` before the session is offered |
| `LOCKER=swaylock` | verified as a package (`swaylock 1.8.6`, bound to `super+l`); the palette comes from wallust, and the `~/.local/bin/swaylock` wrapper passes `appearance.wallpaper.path`/`background` from `config.lua` at lock time (wrapper parsing verified; locking through end to end not tested). It needs `ext-session-lock-v1`, which neuswc (`libswc`) implements |
| `SCREENSHOT=grim` | verified as packages (`grim`, `slurp`); the two scripts under `~/.local/bin` are written and bound to `super+p` and `Print`, and both copy the saved PNG to the clipboard with `wl-copy --type image/png` (tested on the host) |
| the package repository | verified end to end: CI builds every template in `cports/extra` (`booster`, `neuwld`, `neuswc`, `charawc`, `wallust`, `luciole`) and publishes a signed index at `/apk/extra/x86_64`; an install pulls `neuwld neuswc charawc` from it (plus `luciole` and `wallust` when selected) and records them in the apk database. `mako`, `rofi`, `grim`, `slurp` and `swaylock` come from Chimera's own repositories |
| `SYSLOG=yes` (default) | verified: `dinitctl status syslog-ng` = STARTED, messages land in `/var/log/messages` |
| kernel pruning | verified with a real kernel: `apk add linux-lts` builds the booster image and rebuilds both UKIs, `apk del linux-lts` logs `Pruning obsolete kernel`, deletes that kernel's booster image, config and initrd, and rebuilds the UKIs back to the running kernel |
| no raw kernel on the ESP | verified: `/boot/vmlinuz-<kver>` is removed after signing (the UKI embeds it), so `sbctl verify` is clean and the ESP holds no duplicated kernel bytes |
| tty1 autologin | verified: `boot.d/agetty` is enabled, so `autologin` actually starts a session (before, the unit was written but never linked in and the machine had no getty at all) |
| `FILEMANAGER=luciole` | verified on an installed system under the previous compositor: luciole 0.1.0 runs on musl (`[wayland] connected compositor=yes`, EGL 1.5, 185 MiB RSS), registers `org.freedesktop.FileManager1`, and `org.freedesktop.portal.FileChooser` answers `version 4` with `portals.conf` preferring luciole. The stack now ships 1.3.0; 1.3.0 was also built and run on the host under river (AMD radeonsi) with ~69 MiB PSS / ~166 MiB RSS; the musl `.apk` (1.3.0-r0) is installed and running on the Chimera host |
| `PREBUILT_REPO` custom overlay | verified with a local repository served over HTTP: `apk` appends `/<arch>` to the URL and the installer strips a trailing `/x86_64` (or `/aarch64`) itself, so both forms work; both a v2 (gzip) and a v3 (ADB) index are accepted |
| full two-phase + Secure Boot cycle, unattended | verified end to end with `tools/qemu-test.py --sb --phase2`: phase 1 (11 min) enrols the keys and signs the temporary UKI, phase 2 builds booster (12.2 MB image), regenerates the UKI (25 MB, previous kept as `.prev`) and signs it, and the next boot goes `Boot0004 -> \EFI\Linux\chimera.efi` with booster unlocking LUKS — no initramfs-tools lines at all |
| notifications | mako (Wayland-native, layer-shell) |
| palette | wallust writes the palettes for foot, luciole, rofi (colours only) and mako; the rofi input-bar background and swaylock background are read from `charawc`'s `config.lua` by the `~/.local/bin/{rofi,swaylock}` wrappers: image path when it exists, else `appearance.wallpaper.background`, else no extra background. Tested on the host: rofi followed the `config.lua` image and fell back to the colour/transparent path; warm accents (`color3` primary/ring/active, `color1` secondary) applied |

Known blockers and their workarounds are exactly the ones listed in
[Troubleshooting](/troubleshooting).

### The render node requirement

`neuswc` **requires a render node** (`/dev/dri/renderD128`) before it creates a
context — there is no fallback at that layer:

```
[swc:../libswc/drm.c:299] ERROR: Could not determine render node path
[swc:../libswc/swc.c:192] ERROR: Could not initialize video backend
```

The package also carries a 2D `amdgpu` backend (SDMA 4.x, linear dma-buf,
shadow scanout, async sync_file fences) in the driver order **`gbm`, `amdgpu`,
`intel`, `nouveau`, `dumb`**: `gbm` is tried first, `amdgpu` is the second
fallback and can be forced with `WLD_DRM_DRIVER=amdgpu` or
`CHARAWC_DRIVER=amdgpu ~/start-charawc.sh`; the installer asks which of
`gbm`, `amdgpu` or `dumb` to use when the charaWC stack is selected (answer
key `CHARAWC_DRIVER=`) and writes that default into `~/start-charawc.sh`, which
still accepts a per-session `CHARAWC_DRIVER=` override. On Renoir/gfx90c the backend runs
`blend_region` and `blend_scaled` as GFX9 compute shaders by default for areas
of at least 128x128 pixels; `WLD_AMDGPU_COMPUTE=0` disables the compute path
and other GPUs never use it. Partial-width fills copy blocks from a 256x256
solid tile kept in a 16-entry LRU cache (4 MiB; `WLD_AMDGPU_SOLID_TILE=128|256|512`
selects the tile edge for measurement); with that the overview runs at ~52 fps
with 6 cards and 60 fps with 1 or 2, with pixel-identical screenshots. `neuswc`
implements `wp_viewporter`/`wp_viewport`, so mpv's `--vo=gpu` and `--vo=wlshm`
work without a preload, and `--vo=gpu --hwdec=vaapi` keeps hardware decoding
active for H.264 1080p (0 dropped frames; ~8.5% mpv CPU vs ~43% with
`--hwdec=no`). `--vo=dmabuf-wayland` still needs tiled dma-buf modifiers while
the backend advertises only `DRM_FORMAT_MOD_LINEAR`. The other limitations
(SDMA 4.x only, linear only, CPU blend elsewhere/text, ~16 MB RSS at 1080p) are
listed in `site/packages.md`.

`charawc` itself now goes through `neuwld`'s gbm backend, which asks Mesa for
the renderer instead of a fixed driver name — on a VM with virtio-gpu that is
`virgl`, and it selects it by itself (`wld: EGL 1.5, GL renderer: virgl`,
`selected DRM backend gbm`). The dumb fallback still exists inside
`neuwld`/`wld` (`wld_drm_create_context: Falling back to dumb DRM driver`) for
hardware with no working EGL. In QEMU, a render node comes from:

```xml
<video>
  <model type='virtio' heads='1' primary='yes'>
    <acceleration accel3d='yes'/>
  </model>
</video>
```

with `virglrenderer` on the host (the device cannot be hotplugged: `Device
'virtio-gpu-pci' does not support hotplugging`), or GPU passthrough.

## Detailed evidence from the VM test log

| Item | Evidence |
| --- | --- |
| phase 1 install (ISO → disk, base-full, LUKS2) | disk settles at ~4.6 GB after 11–17 min |
| phase 2 (`TWO_PHASE=yes`) | `~/finish-chimera-setup.sh` in 2m07s–2m09s, ends with `Reboot:` |
| booster image | 12.2 MB (the initramfs-tools fallback is 65 MB) |
| UKI replaced atomically | 25 MB, previous kept as `chimera.efi.prev` |
| Secure Boot, end to end | inside the installed system: `Setup Mode: ✓ Disabled`, `Secure Boot: ✓ Enabled`, `Vendor Keys: microsoft`; `sbctl list-files` holds both UKIs; `sbctl verify` is **clean** — 3 signed images, no ✗ line |
| boot through the signed UKI | `BdsDxe: starting Boot0005 "Chimera Linux" … \EFI\Linux\chimera.efi`, passphrase, `Unlocking...`, no `Begin: Loading essential drivers` anywhere |
| no raw kernel on the ESP | the UKI embeds kernel, initrd and microcode, so `/boot/vmlinuz-<kver>` is deleted after signing; `initrd.img-<kver>` only survives with `BOOT_FALLBACK=yes`, where the rescue image is rebuilt from it |
| `FILEMANAGER=luciole` | installed from the overlay into the real system with package 1.0.0 (the package now ships 1.3.0, installed and running on the Chimera host); `luciole 1.0.0` runs on musl, opens a window under charawc (`[wayland] connected compositor=yes`, EGL 1.5, llvmpipe, 185 MiB RSS), registers `org.freedesktop.FileManager1` and `dev.noctalia.luciole` on the session bus, and `org.freedesktop.portal.FileChooser` answers `version 4` with `portals.conf` preferring `luciole` |
| kernel pruning | a real `linux-lts` install/remove cycle: adding it builds `booster-<new>.img` and rebuilds both UKIs; removing it logs `Pruning obsolete kernel`, deletes the booster image, config and initrd of the removed kernel, and rebuilds the UKIs back to the running one |
| desktop | charawc + charabar, rofi, emoji picker, cliphist picker (text + image watchers; thumbnails for binary images and local `file://` images), thunar, foot, librewolf; bar config follows waybar layout/colours and hides empty workspaces (only focused remains with no windows); `charawc -C` accepts the generated config with XKB layout/variant |
| zram | `zram-device@zram0` on boot, `swapon --show` |
| `LOCKER=swaylock` | the package installs and the binding is written (`super+l`); the palette comes from wallust and the `~/.local/bin/swaylock` wrapper reads `appearance.wallpaper.path`/`background` from `config.lua`; locking a session end to end was not tested |
| `SYSLOG=yes` (default) | `dinitctl status syslog-ng` = STARTED, messages in `/var/log/messages` |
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
