# neuswc -- swc fork by paddle1407, the compositor toolkit charawc is built on.
#
# It carries its own IPC now: there is no neuipc dependency, and the protocol
# set is much larger than shrub900's fork (output management, layer shell,
# session lock, idle notify, pointer constraints, input method...), which is
# what makes wlr-randr, grim and a real screen locker work in charawc.
#
# The X11 bridge is deliberately off: this is a pure Wayland desktop.
pkgname = "neuswc"
pkgver = "0.1_git20261231"
pkgrel = 6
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
# paddle1407 took the upstream repositories down (GitHub 404, Dec 2026); the
# tarballs are vendored in vendor/<pkg>-<pkgver>/ and published at the URL
# below. This version is the JosiasPires fork (fab7fd2): shm clients are read
# only in the damaged region straight into the mapped proxy; the fork also adds
# wp_viewporter/wp_viewport (mpv --vo=gpu and --vo=wlshm work without a preload,
# destination (0,0) stays bad_value per the XML, wl_surface.enter only after the
# first buffer) and the overview label cache plus engine-grouped card rendering
# (labels copied with wld_copy_region, invalidated on title/size/scale/selection).
# fab7fd2 keeps the default input region (do not trim it on bufferless commits:
# foot and luciole lost pointer input completely) and enables touchpad tap and
# natural scrolling by default. The two patches in patches/ still apply on top
# of it.
url = "https://josiaspires.github.io/chimera-install/apk/sources"
source = f"{url}/neuswc-b18382053ea2b5e1122a424b1188401931ae13e4.tar.gz"
sha256 = "39d6195f2ea0932771e70f07301a23697a24f61a35b840b74d7340865226386a"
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
