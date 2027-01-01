# Disk layout and full-disk encryption

## Disk layout

GPT in every case. The 1 MiB BIOS-boot partition only exists in the GRUB
layout, where BIOS/GPT needs it; with EFISTUB, UKI or systemd-boot the ESP is
partition 1 (firmware only falls back to removable-media boot on a disk whose ESP
is easy to find, and a BIOS-boot stub in front of it stopped OVMF from trying the
disk at all).

### GRUB (`BOOTLOADER=grub`)

```
p1  1 MiB    BIOS boot
p2  512 MiB  ESP (FAT32)            -> /boot/efi
p3  1 GiB    ext4 (only when FDE)   -> /boot
p4  [swap]   Linux swap           (optional)
pN  rest     ext4 root (or LUKS2 → ext4)
```

With FDE and GRUB, `/boot` **must** live outside the container. Otherwise
`grub-install` aborts with:

```
attempt to install to encrypted disk without cryptodisk enabled.
Set `GRUB_ENABLE_CRYPTODISK=y'
```

and, if you do enable it, GRUB asks for the passphrase *and then* the initramfs
asks again. Keeping `/boot` on a plain ext4 partition gives exactly one prompt,
handled by Booster.

### systemd-boot / UKI / EFISTUB (`BOOTLOADER=systemd-boot|uki|efistub`)

```
p1  512 MiB  ESP (FAT32)            -> /boot
pN  rest     ext4 root (or LUKS2 → ext4)
```

The ESP itself is `/boot`, as systemd-boot expects (kernel, initramfs/UKI and
loader entries all live there, so nothing has to be decrypted by the
bootloader).

Whichever the layout, `ESP_SIZE` can be overridden (`512M`, `1G`, ...).


## Full disk encryption

* `cryptsetup luksFormat --type luks2 --cipher aes-xts-plain64 --key-size 512
  --hash sha512 --pbkdf argon2id` on the root partition only.
* `/etc/crypttab`:
  `cryptroot UUID=<luks uuid> none luks,discard,x-initrd.attach`.
  The `x-initrd.attach` option is **required** for booster: only entries marked
  with it are bundled into the generated initramfs (booster's manpage states
  this explicitly). `discard` enables TRIM on SSDs.
* The kernel command line is `root=/dev/mapper/cryptroot` — booster's documented
  pairing for a crypttab-based unlock ("Entry for root with `x-initrd.attach` in
  the options and `root=/dev/mapper/<name>` in cmdline"). Booster creates the
  mapper, then mounts the ext4 filesystem inside it.
  * Alternatives booster also supports, if you ever rewrite this by hand:
    `rd.luks.name=<luks-uuid>=cryptroot root=/dev/mapper/cryptroot` with no
    crypttab at all, or `root=<the LUKS container device>` for the auto-named
    `/dev/mapper/root` case, or a GPT root partition GUID for zero-parameter
    autodiscovery.
* With GRUB, `/boot` is a separate plain partition (see [Disk layout](#disk-layout)) — one prompt per boot.
* With systemd-boot/UKI, the ESP holds kernel + initramfs, still one prompt.
* The keymap used for the prompt is the one you picked (`vconsole.conf` for
  Booster, `KEYMAP=y` + console-setup for initramfs-tools).
