# wallust -- generate colour schemes from an image (used by the bswc stack)
#
# Not packaged in Chimera, so it is built here. Two things were learned building
# it by hand on Chimera (musl, clang):
#
#   * cargo needs a linker it can find: `cc` does not exist, so CC and the musl
#     target linker both point at clang;
#   * a clean build takes ~6m30s with 12 cores, so it is worth caching.
#
# The runtime side is simple: `wallust run <image>` reads the picture and writes
# ~/.config/wallust/wallust.toml plus the files configured in its templates.
#
# Pin the release tag, not a commit: the tarball is stable, its Cargo.toml says
# 3.4.0, and cbuild can verify a real hash before the first build.
pkgname = "wallust"
pkgver = "3.4.0"
pkgrel = 0
build_style = "cargo"
hostmakedepends = ["cargo", "llvm-clang", "binutils", "pkgconf"]
# libgit2-sys links the system library, and it pins >= 1.9 < 1.10
makedepends = ["libgit2-devel"]
depends = ["ca-certificates"]
pkgdesc = "Colour scheme generator for terminals and window managers"
license = "MIT"
url = "https://codeberg.org/explosion-mental/wallust"
source = f"{url}/archive/refs/tags/{pkgver}.tar.gz"
sha256 = "d7d9197722581c82f4629b87d33986abcd3cd210395c2c0f4642cc03143034e9"
env = {
    "CC": "clang",
    "CARGO_TARGET_X86_64_UNKNOWN_LINUX_MUSL_LINKER": "clang",
    "CARGO_NET_OFFLINE": "false",
}
# upstream's test suite needs network and a live terminal; not worth it here
options = ["!check"]


def post_install(self):
    self.install_license("LICENSE")
