# swiv: visualizador de imagens Wayland do mesmo autor do wld. Sem tarball de
# release: fonte pinada no commit, e o Makefile gera o protocolo xdg-shell com
# o wayland-scanner (por isso `wayland` entra em hostmakedepends).
pkgname = "swiv"
pkgver = "0.1_git20260529"
pkgrel = 0
build_style = "makefile"
make_build_args = [
    "CC=clang",
    # the Makefile appends the pkg-config flags with `CFLAGS += …`, which a
    # command-line CFLAGS (what cbuild passes) silently overrides; CPPFLAGS is
    # only set with ?=, so the include paths survive there
    "CPPFLAGS=-D_POSIX_C_SOURCE=200809L -I/usr/include/pixman-1",
]
make_install_args = ["CC=clang"]
hostmakedepends = [
    "pkgconf",
    "wayland",
]
makedepends = [
    "fontconfig-devel",
    "libxkbcommon-devel",
    "neuwld",
    "neuwld-devel",
    "pixman-devel",
    "wayland-devel",
    "wayland-protocols",
]
pkgdesc = "Small Wayland image viewer built on wld"
license = "ISC"
url = "https://git.sr.ht/~pfr/swiv"
source = f"{url}/archive/17ec70c4c763588bdfc824a59ce81fa38b54764b.tar.gz"
sha256 = "e8a34bd3555564fd4eadebb448d61d55fd8ec6e61a81da03a1d2eb0d22f37059"
# sem suite de testes upstream
options = ["!check"]


def post_install(self):
    self.install_license("LICENSE")
