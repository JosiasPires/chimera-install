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
[Troubleshooting](Troubleshooting).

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
