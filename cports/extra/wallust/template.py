# wallust -- generate colour schemes from an image
#
# Chimera is musl and upstream publishes a static musl build of every stable
# release, so this ships that binary instead of dragging cargo, llvm-clang and
# libgit2-devel into the build container for a 2.4 MB program: the whole build
# is one extract and a handful of copies. The "with-assets" tarball is the one
# that carries the man pages and the shell completions.
#
# Nothing links against it (it is a static Rust binary), so the only runtime
# dependency is ca-certificates, which it needs to fetch a wallpaper over https.
pkgname = "wallust"
pkgver = "3.5.2"
pkgrel = 0
# the release asset is an x86_64 static binary: the package cannot be built
# for another architecture by accident (cbuild would download x86_64 and ship
# it under aarch64)
archs = ["x86_64"]
depends = ["ca-certificates"]
pkgdesc = "Colour scheme generator for terminals and window managers"
license = "MIT"
url = "https://codeberg.org/explosion-mental/wallust"
# the release page names the file after the cargo target triple; that triple is
# part of the file name, not a choice this package makes. The tarball carries no
# license file, so the LICENSE from the same tag is fetched beside it and packed
# as usual -- a package without its license is a lint error, and rightly so.
source = [
    f"{url}/releases/download/{pkgver}/wallust-{pkgver}-x86_64-unknown-linux-musl-with-assets.tar.gz",
    # cbuild picks the extractor by file name, and "LICENSE" has no suffix it
    # knows; the > form renames it on the way in, so it lands as a text file
    f"{url}/raw/tag/{pkgver}/LICENSE>LICENSE.txt",
]
# each source lands in its own directory: the tarball keeps its top-level one
# (cbuild only flattens when the source is the single thing extracted) and the
# license sits beside it
source_paths = [f"wallust-{pkgver}-x86_64-unknown-linux-musl-with-assets", ""]
sha256 = [
    "fe613e9ccd79e32eec5408afbad16b00335cd32b45db9853ec7c4030a6cd8b7a",
    "3a62887f73cd035ac1068bc0127ce94291f7a03843391f56df3520e2ca2037f8",
]
_pkgdir = f"wallust-{pkgver}-x86_64-unknown-linux-musl-with-assets"


def install(self):
    self.install_bin(f"{_pkgdir}/wallust")
    for man in [
        "wallust.1",
        "wallust.5",
        "wallust-cs.1",
        "wallust-run.1",
        "wallust-theme.1",
    ]:
        self.install_man(f"{_pkgdir}/man/{man}")
    self.install_completion(f"{_pkgdir}/completions/wallust.bash", "bash")
    self.install_completion(f"{_pkgdir}/completions/wallust.fish", "fish")
    self.install_completion(f"{_pkgdir}/completions/_wallust", "zsh")
    self.install_license("LICENSE.txt")
    # completions/wallust.elv is for elvish, which cbuild's install_completion
    # does not handle; the file stays in the tarball
