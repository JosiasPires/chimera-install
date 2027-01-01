# Boot paths and initramfs

## Boot paths in detail

### GRUB

* UEFI: `grub-install --target=x86_64-efi --efi-directory=/boot/efi`.
  Without EFI variables (see [Troubleshooting](/troubleshooting)) it adds `--no-nvram --removable` and drops a
  copy at `EFI/BOOT/BOOTX64.EFI` so the firmware still finds it.
* BIOS: `grub-install --target=i386-pc`.
* `/etc/default/grub` gets `console serial` + `serial --unit=0 --speed=115200`
  when `GRUB_SERIAL=yes` is set in the answer file (there is no wizard question for it: a machine with a screen never needs a serial console, and a headless one is scripted anyway).
* With Booster, a dedicated `/etc/grub.d/40_custom` entry is generated, because
  GRUB cannot find the image by name on its own (`booster-<kver>.img`):

```
menuentry "Chimera Linux (linux-stable, booster)" {
    search --no-floppy --fs-uuid --set=root <uuid of /boot, or of / when /boot is inside root>
    linux /boot/vmlinuz-<kver> root=UUID=<root fs uuid> rw loglevel=4
    initrd /boot/booster-<kver>.img
}
```

### systemd-boot

* `bootctl --esp-path=/boot install` (plus `--no-variables` when the live
  session has no EFI variables).
* `/boot/loader/loader.conf` with `default 00-booster-<kver>` (or the first
  `chimera-*.conf` entry when `BOOT_FALLBACK=no`), `timeout 3`, `console-mode max`
  and `editor no`.
* `gen-systemd-boot` writes the entries for the initramfs-tools image; the
  installer adds exactly one of its own, `/boot/loader/entries/00-booster-<kver>.conf`,
  so the Booster image is the default without touching the generated ones.

### EFI stub + UKI (`BOOTLOADER=efistub`)

* `ukify build --linux /usr/lib/modules/<kver>/boot/vmlinuz-<kver>
  --initrd /boot/booster-<kver>.img --cmdline "…" --uname <kver>
  --output /boot/EFI/Linux/chimera.efi` (package `systemd-boot-ukify`). The
  kernel is read from the module tree inside the encrypted root.
* **Two fixed names**, `chimera.efi` and `chimera-rescue.efi`: a kernel upgrade
  replaces the image in place, so the NVRAM entry never has to change. The
  previous image is kept as `chimera.efi.prev`.
* **No `bootctl`**: nothing is installed on the ESP to hold a menu. `efibootmgr`
  creates the entries themselves (`Chimera Linux`, `Chimera Linux rescue`; the
  loop creates the rescue entry first and the primary one after it so that the
  primary lands at the top of `BootOrder`), and the same signed image is copied
  to `EFI/BOOT/BOOTX64.EFI` for the removable-media path.
* `/boot/vmlinuz-<kver>` is deleted once the signed image exists — see [Troubleshooting](/troubleshooting).

### UKI plus a systemd-boot menu (`BOOTLOADER=uki`)

Same `ukify` command, different output: `/boot/EFI/Linux/00-booster-<kver>.efi`
(and `chimera-fallback-<kver>.efi` when `BOOT_FALLBACK=yes`; without a fallback
the single image is `chimera-<kver>.efi`). Here `bootctl
--esp-path=/boot install` runs, so the firmware has a menu that discovers
`EFI/Linux/*.efi` by itself, and the installer sets it as the default entry.
A new kernel means a new file name, which `gen-systemd-boot`/`bootctl` pick up
without help.

In both paths the initramfs is embedded in the UKI and the kernel command line is
baked in — the `.efi` file is self-contained, which is also what makes it
signable.

### Secure Boot (`SECUREBOOT=yes`)

`sbctl` (available in the Chimera repositories, 0.18) is installed and:

1. `sbctl create-keys` (once),
2. `sbctl enroll-keys --microsoft` **or** `sbctl enroll-keys` (your choice,
   asked in the wizard: with or without Microsoft's certificates) **if the
   firmware is in setup mode**, otherwise the installer prints the exact command
   for you to run later,
3. `sbctl sign -s` on the UKI and on `systemd-bootx64.efi` + `BOOTX64.EFI`,
4. `sbctl list-files` so you can see what is enrolled.

Caveats that matter:

* Enrolling your own keys **bricks boot until you sign everything**, including
  option ROMs on some GPUs, so keep Microsoft's keys (`--microsoft`) unless you
  really know you do not need them.
* In a VM (OVMF) you have to clear the variables / enable setup mode first;
  with libvirt this means recreating the NVRAM file.
* Signing is only as useful as the kernel you sign: with a UKI the kernel,
  initramfs and cmdline are covered; `/boot` on the ESP is not.

## Initramfs: Booster

Booster is not packaged in Chimera upstream, but this project publishes it in
the prebuilt `.apk` overlay, so a normal install just installs the package. The
commands below are the fallback `build_booster()` runs when the overlay has no
booster, with the repository's Go toolchain:

```sh
cd generator && CGO_ENABLED=0 go build -o booster-bin       # -> /usr/bin/booster
cd init      && CGO_ENABLED=0 go build -o init-bin          # -> /usr/lib/booster/init
```

`/etc/booster.yaml` gets:

```yaml
compression: zstd
# neither ext4 nor the disk driver are discovered reliably from a chroot whose
# /proc belongs to the live system -- name them explicitly
modules_force_load: ext4,virtio_pci,virtio_blk,nvme,ahci,sd_mod,usb_storage
vconsole: true               # keymap before the LUKS prompt
```

`vconsole: true` makes booster read `/etc/vconsole.conf` (`KEYMAP=`) **and**
`/etc/locale.conf` (`LANG=`) and bundle the keymap/font data, which is what
gives you the right keyboard at the LUKS prompt. The installer therefore writes
both files from the answers (Chimera itself only uses
`/etc/default/keyboard` + console-setup).

Four non-obvious things this installer handles, all found by testing:

1. **`--kernel-cmdline` does not exist** in booster 0.13. The init reads the
   real kernel command line at boot, supplied by the bootloader; the generator
   only needs `--kernel-version`.
2. **`vconsole: true` requires `/etc/vconsole.conf`** — the installer writes it
   from the chosen keymap (`KEYMAP=br-abnt2`), which is what makes the LUKS
   passphrase prompt use the right keyboard.
3. **Chimera's kernel package ships the module tree twice**
   (`/usr/lib/modules/<ver>/kernel/…` and `<ver>/apk-dist/kernel/…`). Booster
   indexes every `*.ko*` it finds and the duplicate names break its
   `modules.dep` resolution:

   ```
   modules.dep: unable to resolve module name for kernel/arch/x86/events/amd/power.ko.zst
   ```

   The installer moves `apk-dist` out of the tree while the image is built and
   restores it immediately afterwards.
4. **The disk driver has to be in `modules_force_load`, not just `ext4`.** When
   booster cannot see the root device it does not fail: `mount_timeout` defaults
   to *wait for ever*, so the boot is completely silent — no panic, no serial
   line, idle CPU, and a correctly signed UKI. That looked exactly like a Secure
   Boot problem and cost three installs. With a LUKS root the crypttab path
   loads the storage modules on the way, which is why only unencrypted installs
   hung. `booster.log=debug,console` on the kernel command line is the switch
   that shows it (it stops right after `loading keymap file /console/keymap` and
   `dmesg` never mentions `vda`).

### Kernel upgrades

Booster's documentation recommends driving UKIs through `kernel-install(8)` with
`layout=uki`, `initrd_generator=booster` and `uki_generator=ukify` — but Chimera
ships **no `kernel-install`** (there is no `/usr/lib/kernel/install.d`), and apk
v3 has no commit hooks, so nothing would regenerate the image or the UKI after a
kernel upgrade. The kernel package's own hook only refreshes the
initramfs-tools image.

That is why the installer writes `/usr/local/sbin/chimera-kernel-refresh` and
hooks it into `/etc/kernel.d/60-uki`: Chimera's `base-kernel` trigger runs every
executable in that directory after it installs a kernel, which is the same place
`initramfs-tools` hooks itself in. There is no dinit service for this.

* it exits immediately when `/boot` already has an image/UKI for the installed
  kernel version;
* otherwise it rebuilds `/boot/booster-<kver>.img` (moving `apk-dist` aside) and
  then either rebuilds the UKI with `ukify` (same cmdline, `--microcode` when a
  microcode image is present) or rewrites the systemd-boot entry / GRUB custom
  entry to point at the new kernel.

You can also run it by hand after `apk upgrade`:

```sh
chimera-kernel-refresh          # only if needed
chimera-kernel-refresh --force  # always
```

Because booster has no initramfs-tools hooks, **CPU microcode** cannot ride
along inside its image. The installer installs Chimera's `ucode-amd-full` /
`ucode-intel-full` (chosen from `/proc/cpuinfo`) and chains that cpio image in
front of the initramfs in every boot path — `initrd /amd-ucode.img
/boot/booster-<kver>.img` for GRUB, an extra `initrd` line for systemd-boot, and
`--microcode` (or `--initrd /boot/amd-ucode.img:/boot/booster-<kver>.img`) for
`ukify`. With
`INITRAMFS=initramfs-tools` the regular `ucode-*-initramfs-tools` hooks do it
the Chimera way instead.

The resulting image is ~12 MiB uncompressed-ish (zstd) and contains
`dm_crypt.ko`, `ext4`, the keymap and the LUKS unlock code — no `cryptsetup`
binary is needed for the unlock itself because Booster implements LUKS natively.

`INITRAMFS=initramfs-tools` is the fallback: it uses Chimera's own
`update-initramfs`, adds `cryptsetup-scripts-initramfs-tools`, and sets
`KEYMAP=y` in `/etc/initramfs-tools/initramfs.conf` so the encrypted-root
prompt also honours your keyboard.
