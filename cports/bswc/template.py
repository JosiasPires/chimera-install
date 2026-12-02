# bswc -- binkd's simple wayland compositor
#
# Builds with BSD make against clang: Chimera is musl and has no static libc,
# so DERIVE=1 (which appends -static) cannot link.
#
# bswc's Makefile has no install target, so the binaries are installed by hand
# in install(). `bswcctl` talks to the compositor over /tmp/wsxwm.sock.
pkgname = "bswc"
pkgver = "0.1_git20260520"
pkgrel = 0
build_style = "makefile"
make_cmd = "bmake"
hostmakedepends = ["bmake", "pkgconf"]
makedepends = [
    "fontconfig-devel",
    "libdrm-devel",
    "libinput-devel",
    "libxkbcommon-devel",
    "neuipc",
    "neuipc-devel",
    "neuswc",
    "neuswc-devel",
    "neuwld-devel",
    "neuwld-devel-static",
    "pixman-devel",
    "udev-devel",
    "wayland-devel",
]
depends = ["neuswc", "neuipc", "neuwld"]
pkgdesc = "Simple dynamic tiling wayland compositor"
license = "MIT"
url = "https://codeberg.org/binkd/bswc"
_commit = "f2d175af1c69a4ae75a40f8b31e60c1da8f45dd4"
source = f"{url}/archive/{_commit}.tar.gz"
sha256 = "974e23ec97ab0494ed0bbfe572821c85d2d1c1083727b577537effabd1171eab"
# no check target upstream
options = ["!check", "etcfiles"]


def build(self):
    # DERIVE=1 adds -static, and Chimera ships no static libc/libwayland: the
    # link fails. PKGS_X11= keeps the X11 bridge out even when wayland-devel is
    # present in the chroot.
    self.env["CC"] = "clang"
    self.do("bmake", "CC=clang", "PKGS_X11=")


def install(self):
    # bswc's Makefile has no install target at all, so install by hand
    self.install_bin("bswc")
    self.install_bin("bswcctl")
    self.install_file("src/bswc.conf.example", "etc/bswc", name="bswc.conf")


def post_install(self):
    self.install_license("LICENCE")
