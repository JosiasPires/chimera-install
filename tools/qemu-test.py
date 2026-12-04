#!/usr/bin/env python3
"""End-to-end test harness: install Chimera Linux in a libvirt VM and check it.

Why this exists: every serious bug in this project so far was found by booting
the thing for real, and doing that by hand over `virsh console` does not scale.

Two input channels are used, because the live ISO only offers one of them:

  * phase 1 (live ISO) -- VNC. The live kernel keeps its console on tty0 and has
    no getty on ttyS0, so `virsh console` shows nothing at all -- that is what
    blocked the first attempt at this test. vncdotool types into the emulated
    keyboard instead; the commands below avoid '_', '//' and quotes, which that
    path does not deliver reliably.
  * phase 2 (installed system) -- serial. The installer writes an agetty on
    ttyS0 whenever the cmdline mentions it, so from the first reboot on the
    console is real text.

    tools/qemu-test.py --answers local-test/answers-2f-sb.txt \
        --name e2e --sb --phase2

The payload (installer + answer file) travels as a small ISO on a virtio disk
(/dev/vdb) instead of being typed as a URL: the VNC keyboard mangles '//'.
Completion of phase 1 is inferred from the disk image, since there is no text
channel to grep for.
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
import time

import pexpect

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
LV = ["virsh", "-c", "qemu:///system"]

DEFAULT_ISO = "/home/alucard/Downloads/chimera-linux-x86_64-LIVE-20261103-base.iso"
OVMF_CODE = "/usr/share/edk2/x64/OVMF_CODE.4m.fd"
# The secboot build is only used with --sb: paired with SMM it can stop at the
# TianoCore splash in this QEMU, and without the feature enabled it buys nothing.
OVMF_CODE_SB = "/usr/share/edk2/x64/OVMF_CODE.secboot.4m.fd"
OVMF_VARS = "/usr/share/edk2/x64/OVMF_VARS.4m.fd"
VNC_PASS = "chimera"
def _find_vncdotool():
    """vncdotool, from the environment, PATH or the usual per-user spots.

    The old fallback was a fixed /tmp path, which works only until /tmp is
    cleared (a reboot does it): the run then dies inside pexpect with a
    FileNotFoundError for a path nobody remembers creating, after the live ISO
    has already booted.
    """
    for cand in (
        os.environ.get("VNCDOTOOL"),
        shutil.which("vncdotool"),
        os.path.expanduser("~/.local/bin/vncdotool"),
    ):
        if cand and os.access(cand, os.X_OK):
            return cand
    raise SystemExit(
        "vncdotool not found. Install it once with:\n"
        "    uv tool install vncdotool        # or: pip install --user vncdotool\n"
        "or point VNCDOTOOL at the binary."
    )


VNC = _find_vncdotool()


def run(cmd, check=True):
    r = subprocess.run(cmd, capture_output=True, text=True)
    if check and r.returncode != 0:
        sys.exit(f"command failed: {' '.join(cmd)}\n{r.stdout}\n{r.stderr}")
    return r


def build_payload(answers, workdir, cache_dev=""):
    p = os.path.join(workdir, "payload")
    os.makedirs(p, exist_ok=True)
    shutil.copy(os.path.join(ROOT, "chimera-install.sh"), os.path.join(p, "install.sh"))
    shutil.copy(answers, os.path.join(p, "answers.txt"))
    if cache_dev:
        # the installer keeps apk's downloaded packages on this device instead of
        # the target filesystem, so the next run reuses them
        with open(os.path.join(p, "answers.txt"), "a", encoding="utf-8") as fh:
            fh.write(f"APK_CACHE_DEV={cache_dev}\n")
            # the image belongs to the harness and is often blank: the
            # installer only formats a cache device when this is set, so that
            # a real user pointing APK_CACHE_DEV somewhere never loses data
            fh.write("APK_CACHE_FORMAT=yes\n")
    # the installer looks for cports/ and extras/ next to itself (a repo
    # checkout); without them the payload is not a faithful test and those
    # paths silently fall back to "not installed"
    for _d in ("cports", "extras"):
        _src = os.path.join(ROOT, _d)
        if os.path.isdir(_src):
            shutil.copytree(_src, os.path.join(p, _d))
    iso = os.path.join(workdir, "payload.iso")
    run(["xorriso", "-as", "mkisofs", "-quiet", "-o", iso, p])
    return iso


def qemu_visible(path):
    """Make sure the file can be opened by the libvirt user.

    qemu:///system runs qemu as another user, so a path under a directory
    without o+x (a home directory, usually) fails with "Could not open ...:
    Permission denied" long before the guest boots. Fall back to /tmp, which
    every user can traverse.
    """
    d = os.path.dirname(os.path.abspath(path)) or "/"
    if os.stat(d).st_mode & 0o001:
        return path
    base = os.path.basename(path)
    # libvirt's own directory first: it is traversable already, and /tmp is often
    # a tmpfs where a multi-gigabyte image would eat RAM
    for alt in (os.path.join("/var/lib/libvirt/images", base),
                os.path.join("/tmp", base)):
        ad = os.path.dirname(alt)
        if (os.stat(ad).st_mode & 0o001) and os.access(ad, os.W_OK):
            print(f"warning: {d} is not searchable by other users; using {alt}")
            return alt
    print(f"warning: {d} is not searchable by other users and no fallback is writable")
    return path


def write_xml(args, workdir, payload_iso):
    nvram = os.path.join(workdir, "nvram.fd")
    shutil.copy(OVMF_VARS, nvram)
    sb = ""
    logdisk = ""
    if getattr(args, "log_disk", ""):
        # a raw file the installer can write its log to with `-l /dev/vdc`,
        # so a failure can be read back from the host without OCR on VNC
        logpath = os.path.abspath(qemu_visible(args.log_disk))
        if not os.path.exists(logpath):
            run(["qemu-img", "create", "-f", "raw", logpath, "64M"])
        os.chmod(logpath, 0o666)
        logdisk = ("<disk type='file' device='disk'>\n"
                   "      <driver name='qemu' type='raw'/>\n"
                   f"      <source file='{logpath}'/>\n"
                   "      <target dev='vdc' bus='virtio'/>\n"
                   "    </disk>")
    cachedisk = ""
    if getattr(args, "cache_disk", ""):
        cpath = os.path.abspath(qemu_visible(args.cache_disk))
        if not os.path.exists(cpath):
            # sparse; the installer formats it on its first use (it checks blkid
            # and runs mkfs.ext4 itself when the device carries no filesystem)
            run(["qemu-img", "create", "-f", "raw", cpath, "8G"])
        try:
            os.chmod(cpath, 0o666)
        except PermissionError:
            # an image created by root is already world-writable; chmod would
            # fail and that is fine
            pass
        cachedisk = ("<disk type='file' device='disk'>\n"
                     "      <driver name='qemu' type='raw'/>\n"
                     f"      <source file='{cpath}'/>\n"
                     "      <target dev='vdd' bus='virtio'/>\n"
                     "    </disk>")
    # bswc/libswc needs /dev/dri/renderD128, and a plain virtio-gpu node has
    # none: the guest only gets one with 3D acceleration (virgl). Without it the
    # installed system boots into a compositor that cannot start.
    # virgl needs gl=on on the display backend too, otherwise qemu refuses the
    # virtio-vga-gl device with "The display backend does not have OpenGL support"
    _gl = getattr(args, "gl", True)
    accel = ("<acceleration accel3d='yes'/>" if _gl else "")
    # virgl with VNC on a headless host is done with a second, headless display
    # that owns the GL context; a VNC backend alone has none ("The display
    # backend does not have OpenGL support enabled")
    egl = ("    <graphics type='egl-headless'><gl enable='yes'/></graphics>"
           if _gl else "")
    loader = OVMF_CODE
    if args.sb:
        loader = OVMF_CODE_SB
        # setup mode: secure boot on, no keys enrolled -- sbctl can enroll its
        # own afterwards and the installer signs the UKIs it builds
        sb = ("    <feature enabled='no' name='enrolled-keys'/>\n"
              "    <feature enabled='yes' name='secure-boot'/>\n")
    xml = f"""<domain type='kvm'>
  <name>{args.name}</name>
  <memory unit='GiB'>6</memory>
  <vcpu>12</vcpu>
  <os firmware='efi'>
    <type arch='x86_64' machine='q35'>hvm</type>
    <loader readonly='yes' type='pflash'>{loader}</loader>
    <nvram>{nvram}</nvram>
{sb}  </os>
  <features><acpi/><apic/></features>
  <cpu mode='host-passthrough'/>
  <devices>
    <disk type='file' device='cdrom'>
      <driver name='qemu' type='raw'/>
      <source file='{args.iso}'/>
      <target dev='sda' bus='sata'/>
      <readonly/>
      <boot order='2'/>
    </disk>
    <disk type='file' device='disk'>
      <driver name='qemu' type='qcow2'/>
      <source file='{workdir}/disk.qcow2'/>
      <target dev='vda' bus='virtio'/>
      <boot order='1'/>
    </disk>
    {logdisk}
    {cachedisk}
    <!-- payload on virtio, so it is always /dev/vdb in the guest -->
    <disk type='file' device='disk'>
      <driver name='qemu' type='raw'/>
      <source file='{payload_iso}'/>
      <target dev='vdb' bus='virtio'/>
    </disk>
    <serial type='pty'><target port='0'/></serial>
    <console type='pty'><target type='serial' port='0'/></console>
    <video><model type='virtio' heads='1' primary='yes'>{accel}</model></video>
    <interface type='network'>
      <source network='default'/>
      <model type='virtio'/>
    </interface>
{egl}
    <graphics type='vnc' port='{args.vnc_port}' autoport='no' listen='127.0.0.1' passwd='{VNC_PASS}'/>
  </devices>
</domain>"""
    path = os.path.join(workdir, f"{args.name}.xml")
    open(path, "w").write(xml)
    disk = os.path.join(workdir, "disk.qcow2")
    if os.path.exists(disk):
        os.unlink(disk)
    run(["qemu-img", "create", "-f", "qcow2", disk, f"{args.disk}G"])
    for f in (disk, nvram, payload_iso):
        os.chmod(f, 0o666)
    return path


def vnc_port(name, fallback):
    # `virsh domdisplay` prints the VNC *display* number (5912 -> ":12"), not the
    # TCP port, and with autoport it prints ":0". Using it directly made
    # vncdotool type into port 12 -- connection refused, silently, because the
    # command's exit status was ignored. The XML pins the port, so use that.
    return str(fallback)


def vtype(port, text=None, key=None):
    cmd = [VNC, "-s", f"127.0.0.1::{port}", "-p", VNC_PASS, "--delay=120"]
    if text is not None:
        cmd += ["type", text]
    if key:
        cmd += ["key", key]
    run(cmd, check=False)


def disk_size(workdir):
    try:
        return os.path.getsize(os.path.join(workdir, "disk.qcow2"))
    except OSError:
        return 0


def phase1(args, port):
    """Install from the live ISO, typed over VNC.

    There is no serial console on the live (its console stays on tty0 and no
    getty runs on ttyS0), so nothing here can be verified by reading text. The
    only dependable signal is the install disk: it starts growing within a
    minute of the installer partitioning it. Everything is therefore retried
    until the disk grows -- a login typed before agetty is up simply lands in
    the boot log, and typing it again does no harm.
    """
    print("waiting for the live to finish booting")
    time.sleep(args.boot_wait)
    co = " -c" if args.check_only else ""
    for attempt in range(1, args.attempts + 1):
        print(f"attempt {attempt}: login + payload + installer")
        # reset whatever prompt we might be sitting on (a half-typed login
        # turns every later keystroke into a wrong password and nothing runs)
        vtype(port, None, "ctrl-c")
        time.sleep(1)
        vtype(port, "", "enter")
        time.sleep(2)
        vtype(port, "root", "enter")
        time.sleep(5)
        vtype(port, "chimera", "enter")
        time.sleep(7)
        vtype(port, "mkdir /iso", "enter")
        time.sleep(2)
        vtype(port, "mount /dev/vdb /iso", "enter")
        time.sleep(3)
        extra = f" {args.install_args}" if getattr(args, "install_args", "") else ""
        vtype(port, f"sh /iso/install.sh{co} -y -a /iso/answers.txt{extra}", "enter")
        # give it time to reach the partitioning step
        for _ in range(args.grow_wait // 10):
            time.sleep(10)
            if args.check_only:
                continue
            if disk_size(args.workdir) > args.grow_threshold:
                print(f"installer is writing ({disk_size(args.workdir) // 1048576} MB)")
                break
        else:
            if not args.check_only:
                print("  nothing written yet, retrying")
                continue
        break

    if args.check_only:
        print("check-only run: sent, sleeping 150 s")
        time.sleep(150)
        return 0

    print("waiting for the install to finish")
    last = -1
    stable = 0
    start = time.time()
    while time.time() - start < args.install_timeout:
        time.sleep(30)
        cur = disk_size(args.workdir)
        el = int(time.time() - start)
        if cur == last and cur > 1048576:
            stable += 1
            if stable >= 4:
                print(f"disk quiet at {cur // 1048576} MB after {el // 60} min")
                return 0
        else:
            stable = 0
        last = cur
        if el % 300 < 30:
            print(f"  ... {el // 60} min, disk {cur // 1048576} MB")
    print("timed out waiting for the installer")
    return 1


def disk_grew(workdir, minimum=104857600):
    return disk_size(workdir) > minimum


def phase2(args):
    """Reboot onto the installed system and run the finish script over serial."""
    print("power-cycling onto the installed disk")
    run(LV + ["destroy", args.name], check=False)
    time.sleep(3)
    run(LV + ["start", args.name])
    logpath = os.path.join(args.workdir, "phase2.log")
    log = open(logpath, "w")

    def log_text():
        try:
            return open(logpath, errors="replace").read()
        except OSError:
            return ""
    ch = pexpect.spawn("virsh", ["-c", "qemu:///system", "console", args.name],
                       encoding="utf-8", timeout=60, codec_errors="replace")
    ch.logfile_read = log
    try:
        if ch.expect([r"Please unlock disk cryptroot:", r"login:"], timeout=900) == 0:
            ch.send(args.fde_pass + "\r")
        ch.expect(r"login:", timeout=900)
        ch.send(args.user + "\r")
        ch.expect(r"[Pp]assword:", timeout=120)
        ch.send(args.user_pass + "\r")
        # the shell prompt is starship's (a ❯ on its own line), so waiting for
        # "#" or "$" just times out; give the login a moment instead
        time.sleep(6)
        print("logged in on the installed system")
        ch.send("./finish-chimera-setup.sh\r")
        for _ in range(8):
            # doas prints "doas (user@host) password:"; apk is run with
            # --interactive=no, so a [Y/n] here means something else changed
            idx = ch.expect([r"[Pp]assword:", r"\[Y/n\]", r"[Rr]eboot:",
                             r"Traceback|FAIL|\[x\]"], timeout=1800)
            if idx == 0:
                ch.send(args.user_pass + "\r")
            elif idx == 1:
                ch.send("y\r")
            elif idx == 2:
                # "Reboot: ..." is the last line the finish script prints
                print("phase 2 finished")
                if "Reboot:" not in log_text():
                    print("phase 2: end marker seen but the log has no success line")
                    return 1
                return 0
            else:
                print("phase 2 reported an error")
                return 1
        print("phase 2 did not reach its end marker")
        return 1
    except pexpect.TIMEOUT:
        print("timeout in phase 2")
        return 1
    finally:
        try:
            ch.sendcontrol("]")
        except Exception:
            pass
        log.close()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--answers", required=True)
    ap.add_argument("--install-args", default="",
                    help="extra arguments for the installer inside the live")
    ap.add_argument("--log-disk", default="",
                    help="raw file attached as /dev/vdc, for '-l /dev/vdc'")
    ap.add_argument("--cache-disk", default="",
                    help="raw file attached as /dev/vdd and handed to the installer "
                         "as APK_CACHE_DEV, so apk reuses the downloaded packages "
                         "between runs (created and formatted on first use)")
    ap.add_argument("--name", default="chimera-test")
    ap.add_argument("--iso", default=DEFAULT_ISO)
    ap.add_argument("--disk", default=24, type=int)
    ap.add_argument("--user", default="alucard")
    ap.add_argument("--user-pass", default="chimera")
    ap.add_argument("--fde-pass", default="chimera")
    ap.add_argument("--sb", action="store_true", help="secure boot in setup mode")
    ap.add_argument("--no-gl", dest="gl", action="store_false",
                    help="plain virtio-gpu without 3D acceleration: no "
                         "/dev/dri/renderD* in the guest, so bswc cannot start")
    ap.add_argument("--phase2", action="store_true")
    ap.add_argument("--check-only", action="store_true",
                    help="run the installer with -c (fast smoke test)")
    ap.add_argument("--boot-wait", default=50, type=int)
    ap.add_argument("--vnc-port", default=5912, type=int)
    ap.add_argument("--attempts", default=6, type=int,
                    help="how many times to retry login+install before giving up")
    ap.add_argument("--grow-wait", default=120, type=int,
                    help="seconds to wait for the disk to start growing")
    ap.add_argument("--grow-threshold", default=52428800, type=int)
    ap.add_argument("--install-timeout", default=4800, type=int)
    ap.add_argument("--keep", action="store_true")
    args = ap.parse_args()

    # not under a 0700 directory: libvirt-qemu has to read the images
    base = os.environ.get("CHIMERA_TEST_DIR", os.path.expanduser("~/VMs/chimera-test"))
    os.makedirs(base, mode=0o755, exist_ok=True)
    # A full disk does not fail loudly here: qcow2 keeps growing until the guest
    # or this script dies with ENOSPC halfway through an install. Check first.
    need = args.disk + 6                      # GiB, plus headroom for snapshots
    free = shutil.disk_usage(base).free // (1024 ** 3)
    if free < need:
        sys.exit(f"not enough space in {base}: {free} GiB free, {need} GiB needed "
                 f"(disk {args.disk} GiB + 6); clean up with 'make clean'")
    args.workdir = tempfile.mkdtemp(prefix="chimera-test-", dir=base)
    os.chmod(args.workdir, 0o755)
    print(f"workspace: {args.workdir}")

    payload = build_payload(args.answers, args.workdir,
                            cache_dev="/dev/vdd" if getattr(args, "cache_disk", "") else "")
    xml = write_xml(args, args.workdir, payload)
    run(LV + ["destroy", args.name], check=False)
    run(LV + ["undefine", args.name, "--nvram"], check=False)
    run(LV + ["define", xml])
    run(LV + ["start", args.name])
    time.sleep(8)

    rc = phase1(args, vnc_port(args.name, args.vnc_port))
    if rc == 0 and args.phase2 and not args.check_only:
        rc = phase2(args)
    if not args.keep:
        run(LV + ["destroy", args.name], check=False)
        run(LV + ["undefine", args.name, "--nvram"], check=False)
        if rc == 0:
            shutil.rmtree(args.workdir, ignore_errors=True)
            print("workspace removed (pass --keep to inspect the VM afterwards)")
        else:
            # keep a failed run for inspection, but say so: these are ~5 GiB each
            print(f"kept the failed workspace: {args.workdir} "
                  f"({os.path.getsize(os.path.join(args.workdir, 'disk.qcow2')) // 2**30} GiB)")
    else:
        print(f"logs in {args.workdir}")
    return rc


if __name__ == "__main__":
    sys.exit(main())
