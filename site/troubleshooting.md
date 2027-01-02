# Troubleshooting

**`grub-install: error: attempt to install to encrypted disk without cryptodisk enabled`**
Your `/boot` is inside the LUKS container. The installer avoids that by
creating a separate `/boot` when GRUB + FDE; if you are reproducing it by hand,
either do the same or set `GRUB_ENABLE_CRYPTODISK=y` (two prompts per boot).

**`EFI variables are not supported on this system`**
The live environment was booted in BIOS mode but you asked for a UEFI
bootloader. There is no NVRAM to write to, so the installer passes
`--no-nvram --removable` (GRUB) or `--no-variables` (bootctl) and installs to
the removable fallback path. Boot the installed system in UEFI mode and
`efibootmgr` will show the entry after the first boot.

**`modules.dep: unable to resolve module name for …`**
Booster tripped over `<modules>/apk-dist`. Move it outside the modules tree
while building, as the installer does.

**`sfdisk: This disk is currently in use`**
Something still holds the disk: unmount the target, `swapoff` its partitions
and `cryptsetup close` any mapping on it. The installer does all of that
automatically, and retries with `--force`.

**`apk add` cannot find iwd**
It lives in the `user` repository. Make sure
`/etc/apk/repositories.d/02-repo-user.list` exists with
`v3 ${CHIMERA_REPO_URL}/${CHIMERA_REPO_RELEASE}/user`.

**The disk is too small for the layout**
systemd-boot/UKI reserve a 1 GiB ESP by default; override with
`ESP_SIZE=512M` at your own risk (a kernel + initramfs + a UKI copy needs a few
hundred MiB).

**BIOS installs use GPT here, the handbook prefers MBR**
The installer always writes GPT (one code path for both firmwares) and, for
BIOS, adds the 1 MiB `BIOS boot` partition GRUB needs (`21686148-6449-6E6F-
744E-656564454649`). Chimera's partitioning page documents that combination as
"may or may not work" and recommends MBR (`dos`) for BIOS-only machines —
UEFI is the better answer in any case, and NVMe disks cannot boot legacy BIOS
at all.

**I don't want the 64 MiB initrd fallback**
Answer `BOOT_FALLBACK=no` and the installer does not keep `initrd.img-<kver>`
(the rescue UKI is what needs it); removing it afterwards means deleting the
rescue entry too if you used systemd-boot.

**I don't want the raw kernel on the ESP**
Nothing to do: with EFISTUB/UKI the installer deletes `/boot/vmlinuz-<kver>`
after signing and the refresh hook deletes it again on every kernel update. It
is a duplicate of the kernel inside the UKI, and on an unencrypted partition it
is kernel bytes in the clear — besides making `sbctl verify` report
`✗ /boot/vmlinuz-<kver> is not signed` forever.

**`charawc` scrolling uses CPU instead of the amdgpu compute blend**
`neuwld` logs its GPU queries and the `compute_setup` result at startup (also
in `~/.config/charawc/log/charawc.log`). On gfx90c look for
`wld: amdgpu: compute query: ... family=0x8e ... compute=9.0 rings=0xf supported=1`
and `wld: amdgpu: compute_setup: enabled ...`; if it says `disabled (...)`, the
reason is in the parentheses (`compute_supported=false` means the GPU query did
not match, `WLD_AMDGPU_COMPUTE=0` was in the environment, or an IB/shader
allocation failed).
To break fallbacks down, start a session with `WLD_AMDGPU_STATS=1`
(`WLD_AMDGPU_STATS=1 ~/start-charawc.sh`, or export it before launching; the
counters print when the compositor destroys its context, at session exit).
Then look for `wld: amdgpu stats:` (`blend_calls`, `gpu`, `cpu`) and
`wld: amdgpu stats fallback:` with
`blend(disabled=… broken=… source=… same=… format=… small=… ib=… batch=…)`,
`scaled(... transform=…)`, total/max pixels and the last source→destination
formats. A high `disabled` count means compute never initialised in that
session; a fresh session normally re-enables it. To rule out an old library
still mapped, run
`grep -E 'libwld|libswc' /proc/$(pgrep -n -x charawc)/maps | grep deleted`
(no output is normal). `WLD_AMDGPU_COMPUTE=0` disables the compute path on
purpose; unset it to use it. Direct scanout is not implemented: the legacy KMS
page flip test rejected AR24 with EINVAL, so `charawc` keeps compositing in
every case.

See also the [FAQ](/faq) for common questions about wallpaper, keyboard layout, audio, logging and updates.
