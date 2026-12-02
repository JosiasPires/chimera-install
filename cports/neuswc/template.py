# neuswc -- swc fork (compositor kit) that bswc is built on
#
# Needs libwld from the neuwld package; the X11 bridge is deliberately not
# enabled (pure Wayland).
pkgname = "neuswc"
pkgver = "0.1_git20261002"
pkgrel = 0
build_style = "meson"
hostmakedepends = ["meson", "pkgconf"]
makedepends = [
    "libdrm-devel",
    "libinput-devel",
    "libxkbcommon-devel",
    "neuipc-devel",
    "neuwld",
    "neuwld-devel",
    "neuwld-devel-static",
    "pixman-devel",
    "udev-devel",
    "wayland-devel",
    "wayland-protocols",
]
depends = ["neuwld"]
pkgdesc = "Wayland compositor toolkit"
license = "MIT"
url = "https://git.sr.ht/~shrub900/neuswc"
_commit = "d1ec3e24c7e0b7400dc5c0e4dfb7194e805a489d"
source = f"{url}/archive/{_commit}.tar.gz"
sha256 = "fb00eb77282f34c64be372a5e0730d86b500b27491b041c5cf63a4195cf5fae9"
# swc-launch opens DRM/input and switches VT: setuid root is by design
file_modes = {"usr/bin/swc-launch": ("root", "root", 0o4755)}


def post_install(self):
    self.install_license("LICENSE")


@split("devel")
def _(self):
    return self.default_devel()
