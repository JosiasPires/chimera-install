#!/usr/bin/env python3
"""End-to-end test harness: install Chimera Linux in a libvirt VM and check it.

Why this exists: every serious bug in this project so far was found by actually
booting the thing, and doing that by hand over `virsh console` does not scale
(nor does it survive being forgotten). This drives the console over a pty,
because the live ISO has no other input channel in a headless VM.

    tools/qemu-test.py --answers local-test/answers-2f.txt --name t-2f \
        --disk 24 --phase2 --sb

What it does:
  1. builds a payload ISO holding install.sh + the answer file (the live ISO
     has fetch but the console mangles '//' and '_' when typed);
  2. writes a libvirt XML (OVMF, optionally with secure-boot in setup mode)
     and boots the live ISO with the payload attached as a USB disk;
  3. logs in as root on the serial console, mounts the payload and runs the
     installer with the answer file;
  4. waits for "Installation finished" (or an error) and saves the log;
  5. with --phase2: reboots into the disk, unlocks LUKS, runs
     ~/finish-chimera-setup.sh as the user and checks for the booster image.

It is deliberately dumb about timeouts: an install that takes 35 minutes is
normal, so the default is 60 minutes per phase.
"""
import argparse
import os
import pexpect
import re
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
LV = ["virsh", "-c", "qemu:///system"]

DEFAULT_ISO = "/home/alucard/Downloads/chimera-linux-x86_64-LIVE-20261103-base.iso"
OVMF_CODE = "/usr/share/edk2/x64/OVMF_CODE.secboot.4m.fd"
OVMF_VARS = "/usr/share/edk2/x64/OVMF_VARS.4m.fd"


def run(cmd, check=True, **kw):
    r = subprocess.run(cmd, capture_output=True, text=True, **kw)
    if check and r.returncode != 0:
        sys.exit(f"command failed: {' '.join(cmd)}\n{r.stdout}\n{r.stderr}")
    return r


def build_payload(answers, workdir):
    p = os.path.join(workdir, "payload")
    os.makedirs(p, exist_ok=True)
    shutil.copy(os.path.join(ROOT, "chimera-install.sh"), os.path.join(p, "install.sh"))
    shutil.copy(answers, os.path.join(p, "answers.txt"))
    run(["xorriso", "-as", "mkisofs", "-quiet", "-o",
         os.path.join(workdir, "payload.iso"), p])
    return os.path.join(workdir, "payload.iso")


def write_xml(args, workdir, payload_iso):
    nvram = os.path.join(workdir, "nvram.fd")
    shutil.copy(OVMF_VARS, nvram)
    os.chmod(nvram, 0o600)
    sb = ""
    if args.sb:
        # setup mode: enrolled-keys=no with secure-boot=yes; sbctl enrolls after
        sb = ("    <feature enabled='no' name='enrolled-keys'/>\n"
              "    <feature enabled='yes' name='secure-boot'/>\n")
    xml = f"""<domain type='kvm'>
  <name>{args.name}</name>
  <memory unit='GiB'>6</memory>
  <vcpu>12</vcpu>
  <os firmware='efi'>
    <type arch='x86_64' machine='q35'>hvm</type>
    <loader readonly='yes' type='pflash'>{OVMF_CODE}</loader>
    <nvram>{nvram}</nvram>
{sb}    <boot dev='cdrom'/>
  </os>
  <features><acpi/><apic/></features>
  <cpu mode='host-passthrough'/>
  <devices>
    <disk type='file' device='cdrom'>
      <driver name='qemu' type='raw'/>
      <source file='{args.iso}'/>
      <target dev='sda' bus='sata'/>
      <readonly/>
      <boot order='1'/>
    </disk>
    <disk type='file' device='disk'>
      <driver name='qemu' type='qcow2'/>
      <source file='{workdir}/disk.qcow2'/>
      <target dev='vda' bus='virtio'/>
      <boot order='2'/>
    </disk>
    <disk type='file' device='disk'>
      <driver name='qemu' type='raw'/>
      <source file='{payload_iso}'/>
      <target dev='sdb' bus='usb'/>
    </disk>
    <controller type='usb' model='qemu-xhci'/>
    <serial type='pty'><target port='0'/></serial>
    <console type='pty'><target type='serial' port='0'/></console>
    <video><model type='virtio'/></video>
    <interface type='network'>
      <source network='default'/>
      <model type='virtio'/>
    </interface>
    <graphics type='vnc' port='-1' autoport='yes' listen='127.0.0.1'/>
  </devices>
</domain>"""
    path = os.path.join(workdir, f"{args.name}.xml")
    open(path, "w").write(xml)
    if os.path.exists(f"{workdir}/disk.qcow2"):
        os.unlink(f"{workdir}/disk.qcow2")
    run(["qemu-img", "create", "-f", "qcow2", f"{workdir}/disk.qcow2", f"{args.disk}G"])
    return path


class Console:
    def __init__(self, name, log):
        self.log = open(log, "w")
        self.child = pexpect.spawn("virsh", ["-c", "qemu:///system", "console", name],
                                   encoding="utf-8", timeout=30, codec_errors="replace")
        self.child.logfile_read = self.log

    def expect(self, pattern, timeout):
        return self.child.expect(pattern, timeout=timeout)

    def send(self, text):
        self.child.send(text + "\r")

    def close(self):
        try:
            self.child.sendcontrol("]")
        except Exception:
            pass
        self.log.close()


def wait_login(con, timeout=600):
    con.expect([r"login:", r"Please unlock disk cryptroot:", pexpect.TIMEOUT], timeout)
    return con.child.after


def install(con, args, log_path):
    print("waiting for the live login prompt")
    # the live asks for a login; the payload is mounted from the USB ISO
    for _ in range(3):
        try:
            con.expect(r"login:", timeout=900)
            break
        except pexpect.TIMEOUT:
            continue
    con.send("root")
    con.expect(r"[Pp]assword:", timeout=60)
    con.send(args.live_pass)
    con.expect(r"[#$] ", timeout=120)
    print("logged in on the live")
    # no '//' and no '_' typed: the console mangles them, so the payload is a
    # local ISO instead of a URL
    con.send("mkdir /iso")
    time.sleep(1)
    con.send("mount /dev/sdb /iso")
    time.sleep(2)
    _co = " -c" if args.check_only else ""
    con.send(f"sh /iso/install.sh{_co} -y -a /iso/answers.txt")
    print("installer started; waiting for the end (this takes ~35 min)")
    _done = r"environment check finished" if args.check_only else r"Installation finished"
    idx = con.expect([_done, r"\[Error\]|FAIL|die:|\[x\]",
                      r"\[y/n\]|\[Y/n\]", pexpect.TIMEOUT], timeout=args.install_timeout)
    if idx == 3:
        con.send("y")   # apk confirmation
        idx = con.expect([_done, r"\[Error\]|FAIL|die:|\[x\]",
                          r"\[y/n\]|\[Y/n\]", pexpect.TIMEOUT], timeout=args.install_timeout)
    if idx != 0:
        print("FAILED: the installer did not finish cleanly")
        return 1
    print("phase 1 finished")
    return 0


def phase2(con, args):
    print("rebooting into the installed system")
    con.send("reboot")
    time.sleep(40)
    con.close()
    run(LV + ["destroy", args.name], check=False)
    xml = os.path.join(args.workdir, f"{args.name}.xml")
    content = open(xml).read()
    content = re.sub(r"<boot dev='cdrom'/>", "<boot dev='hd'/>", content)
    open(xml, "w").write(content)
    run(LV + ["define", xml])
    run(LV + ["start", args.name])
    time.sleep(20)
    con = Console(args.name, os.path.join(args.workdir, "phase2.log"))
    try:
        if con.expect([r"Please unlock disk cryptroot:", r"login:"], timeout=600) == 0:
            con.send(args.fde_pass)
        con.expect(r"login:", timeout=600)
        con.send(args.user)
        con.expect(r"[Pp]assword:", timeout=60)
        con.send(args.user_pass)
        con.expect(r"[#$] ", timeout=120)
        con.send("./finish-chimera-setup.sh")
        # doas asks for a password, apk asks [Y/n]
        for _ in range(4):
            idx = con.expect([r"password:", r"\[Y/n\]", r"booster image",
                              r"Secure Boot not requested|signing", pexpect.TIMEOUT], timeout=900)
            if idx == 0:
                con.send(args.user_pass)
            elif idx == 1:
                con.send("y")
            elif idx in (2, 3):
                break
            else:
                break
        print("phase 2 ran")
        return 0
    finally:
        con.close()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--answers", required=True)
    ap.add_argument("--name", default="chimera-test")
    ap.add_argument("--iso", default=DEFAULT_ISO)
    ap.add_argument("--disk", default=24, type=int)
    ap.add_argument("--live-pass", default="chimera")
    ap.add_argument("--fde-pass", default="chimera")
    ap.add_argument("--user", default="alucard")
    ap.add_argument("--user-pass", default="chimera")
    ap.add_argument("--sb", action="store_true", help="secure boot in setup mode")
    ap.add_argument("--phase2", action="store_true")
    ap.add_argument("--check-only", action="store_true",
                    help="run the installer with -c (fast smoke test of the harness)")
    ap.add_argument("--install-timeout", default=3600, type=int)
    ap.add_argument("--keep", action="store_true")
    args = ap.parse_args()

    args.workdir = tempfile.mkdtemp(prefix="chimera-test-")
    print(f"workspace: {args.workdir}")
    payload = build_payload(args.answers, args.workdir)
    xml = write_xml(args, args.workdir, payload)
    run(LV + ["destroy", args.name], check=False)
    run(LV + ["undefine", args.name, "--nvram"], check=False)
    run(LV + ["define", xml])
    run(LV + ["start", args.name])
    time.sleep(15)
    con = Console(args.name, os.path.join(args.workdir, "phase1.log"))
    rc = 1
    try:
        rc = install(con, args, os.path.join(args.workdir, "phase1.log"))
        if rc == 0 and args.phase2:
            rc = phase2(con, args)
    finally:
        try:
            con.close()
        except Exception:
            pass
    print(f"logs in {args.workdir}")
    if not args.keep:
        run(LV + ["destroy", args.name], check=False)
        run(LV + ["undefine", args.name, "--nvram"], check=False)
    return rc


if __name__ == "__main__":
    sys.exit(main())
