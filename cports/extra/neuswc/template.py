# neuswc -- swc fork by paddle1407, the compositor toolkit charawc is built on.
#
# It carries its own IPC now: there is no neuipc dependency, and the protocol
# set is much larger than shrub900's fork (output management, layer shell,
# session lock, idle notify, pointer constraints, input method...), which is
# what makes wlr-randr, grim and a real screen locker work in charawc.
#
# The X11 bridge is deliberately off: this is a pure Wayland desktop.
pkgname = "neuswc"
pkgver = "0.1_git20261014"
pkgrel = 12
build_style = "meson"
# the bridge is deliberately off, and this has to say so: the meson option
# defaults to auto, so a transitive xwayland.pc in the build environment would
# compile X11 support into the package without anyone noticing
configure_args = ["-Dxwayland=disabled"]
hostmakedepends = ["meson", "pkgconf"]
makedepends = [
    "libdrm-devel",
    "libinput-devel",
    "libxkbcommon-devel",
    # the devel subpackage carries the header and the .pc, not the library the
    # tests link against: -lwld needs the runtime package too
    "neuwld",
    "neuwld-devel",
    "neuwld-devel-static",
    "pixman-devel",
    "udev-devel",
    "wayland-devel",
    "wayland-protocols",
]
depends = ["neuwld"]
pkgdesc = "Wayland compositor toolkit for charaWC"
license = "MIT"
#
# paddle1407 took the repositories down (GitHub 404, Dec 2026). The tarballs are
# vendored in vendor/<pkg>-<pkgver>/ of this repository and published at the URL
# below, so the build never depends on somebody's fork staying up. The sha256
# values are the original ones: the archives are byte-identical to what
# github.com/paddle1407/<repo>/archive/<sha>.tar.gz served.
url = "https://josiaspires.github.io/chimera-install/apk/sources"
source = f"{url}/neuswc-74ebe020117940545e25fd29edd3f40b8ddb5785.tar.gz"
sha256 = "e899e725ff748dc4f0e18c73134c4f6da2bffb8b6016abfe2c4453479f7929ec"
# swc-launch opens DRM/input and switches VT: setuid root is by design
# cbuild dropped the (owner, group, mode) tuple on 2026-12-27 (commit 2d5b54cf:
# "remove username/group support from file_modes"); now it is just the mode.
# setuid is still applied -- the 0o4755 carries the bit.
file_modes = {"usr/bin/swc-launch": 0o4755}


def post_install(self):
    self.install_license("LICENSE")


@split("devel")
def _(self):
    # the library itself (libswc.so, an unversioned SONAME) stays in the main
    # package, so the headers are useless without it: without this the
    # subpackage declared no dependency at all and `apk add neuswc-devel`
    # installed headers with no library
    self.depends += [self.with_pkgver("neuswc")]
    return self.default_devel()
