# charawc -- a small Wayland compositor built on neuswc + neuwld by paddle1407.
#
# It replaces bswc, and with it the whole toolbox the old stack needed:
# charawc speaks wlr-output-management (wlr-randr / kanshi), layer-shell with
# exclusive zones (the bar reserves its space), session lock (hyprlock or its
# own locker), idle-notify, clipboard, drag and drop and input methods. It also
# starts and stops charabar itself (bar.enabled in config.lua), so there is no
# bar script and no wallpaper tool to run.
#
# charabar is built from the same tarball (src/charabar) and its Makefile expects
# the neuswc checkout beside it -- the two protocol XMLs it needs are not in
# wayland-protocols. The submodules are empty in the release tarball, so neuswc
# comes in as a second source and a symlink recreates the layout it expects.
pkgname = "charawc"
pkgver = "0.1_git20261014"
pkgrel = 6
_neuswc_commit = "c7b4e105c50cce5fc6b0cc4704a45ae72390984c"
_charawc_commit = "c94e0a67952e3865fe0e8ad6d3a603bc1b2a4c86"
build_wrksrc = f"charawc-{_charawc_commit}"
hostmakedepends = ["pkgconf", "wayland-progs", "lua5.4"]
makedepends = [
    "cairo-devel",
    "libspng-devel",
    "libxcursor-devel",
    "libxkbcommon-devel",
    "lua5.4-devel",
    "neuswc",
    "neuswc-devel",
    "pango-devel",
    "wayland-devel",
    "wayland-protocols",
]
depends = ["neuswc"]
pkgdesc = "Small Wayland compositor with a Lua config and charabar"
license = "MIT"
#
# paddle1407 took the repositories down (GitHub 404, Dec 2026). The tarballs are
# vendored in vendor/<pkg>-<pkgver>/ of this repository and published at the URL
# below, so the build never depends on somebody's fork staying up. The sha256
# values are the original ones: the archives are byte-identical to what
# github.com/paddle1407/<repo>/archive/<sha>.tar.gz served.
url = "https://josiaspires.github.io/chimera-install/apk/sources"
source = [
    f"{url}/charawc-{_charawc_commit}.tar.gz",
    f"{url}/neuswc-{_neuswc_commit}.tar.gz",
]
sha256 = [
    "56c6cd85e786e7aaa948a20905a430216aca44b4a2f9704505f0432823204fb0",
    "f6a0a18fc996a4e4b868c8b5f91166d460eb9ea06ae947b1baa578af3491bb53",
]


def prepare(self):
    # src/charabar/Makefile reads ../neuswc/protocol/*.xml, and the submodule is
    # empty in the tarball. Both sources land side by side in the work dir, so a
    # relative symlink points charabar at the neuswc tree; relative because the
    # build runs inside a chroot where the host path does not exist.
    # wrksrc/{charawc-<sha>,neuswc-<sha>}, and the link lives two levels down, so
    # "../../neuswc-<sha>" is the path -- relative on purpose, because the build
    # runs inside a chroot where the host paths do not exist
    link = self.cwd / f"charawc-{_charawc_commit}" / "src/neuswc"
    target = f"../../neuswc-{_neuswc_commit}"
    # the tarball carries src/neuswc as an empty directory (the submodule), and
    # a symlink cannot take the place of an existing directory
    if link.is_dir() and not link.is_symlink() and not any(link.iterdir()):
        link.rmdir()
    if not link.is_symlink():
        link.symlink_to(target, target_is_directory=True)


def build(self):
    self.do("make", "-C", "src/charawc", "PNG=1")
    self.do("make", "-C", "src/charabar")


def install(self):
    self.install_bin("src/charawc/charawc")
    self.install_bin("src/charawc/charactl")
    self.install_bin("src/charabar/charabar")
    self.install_license("LICENSE")
