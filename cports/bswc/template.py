# bswc -- binkd's simple wayland compositor
#
# Builds with BSD make and DERIVE=1 (pure Wayland, no X11 bridge, static).
# bswc's Makefile takes PREFIX from the environment, so the install step
# redirects it into the cbuild destination directory.
#
# Not built with cbuild yet -- if the install step misbehaves, check the
# Makefile's install target and adjust the arguments below.

pkgname = "bswc"
pkgver = "0.0.1"
pkgrel = 0
build_style = "custom"
hostmakedepends = ["bmake", "pkgconf"]
makedepends = [
    "libdrm-devel",
    "libinput-devel",
    "libxkbcommon-devel",
    "neuswc",
    "neuipc",
    "neuwld",
    "pixman-devel",
    "udev-libs",
    "wayland-devel",
    "wayland-protocols",
]
depends = ["neuswc", "neuipc", "neuwld"]
pkgdesc = "Simple dynamic tiling wayland compositor"
license = "MIT"
url = "https://codeberg.org/binkd/bswc"
_commit = "f2d175af1c69a4ae75a40f8b31e60c1da8f45dd4"
source = f"{url}/archive/{_commit}.tar.gz"
sha256 = "974e23ec97ab0494ed0bbfe572821c85d2d1c1083727b577537effabd1171eab"


def build(self):
    self.do("bmake", "DERIVE=1")


def install(self):
    self.do("bmake", "install", f"PREFIX={self.chroot_destdir}/usr")
    self.install_file("src/bswc.conf.example", "etc/bswc", name="bswc.conf")


def post_install(self):
    self.install_license("LICENCE")
