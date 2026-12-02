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
    "libinput-devel",
    "libdrm-devel",
    "libxkbcommon-devel",
    "linux-headers",
    "neuwld",
    "pixman-devel",
    "udev-libs",
    "wayland-devel",
    "wayland-protocols",
]
depends = ["neuwld"]
pkgdesc = "Wayland compositor toolkit (swc fork)"
license = "MIT"
url = "https://git.sr.ht/~shrub900/neuswc"
_commit = "0a80f1f8a1a0792c61eb74f42933ff09b95e7215"
source = f"{url}/archive/{_commit}.tar.gz"
sha256 = "84c0220c5a6e62cd0b7d97e2522d8502213764435c9a63d2112d0137d4ac6347"


def post_install(self):
    self.install_license("LICENSE")
