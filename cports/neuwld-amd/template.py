# neuwld-amd: a mesma biblioteca do `neuwld`, construída da branch
# `notjustamdgpu` (main + backend AMD).
#
# Existe porque o `neuwld` publicado vem da `main`, que só traz intel e nouveau:
# num AMD o compositor cai no fallback "dumb" e não há aceleração. As duas
# variantes instalam os mesmos arquivos, então `replaces` permite a troca e
# `provides` faz o apk satisfazer as dependências que pedem `neuwld`
# (neuswc, neuipc, mojito, chum, swiv, bswc).
#
# Commit 0046e83c, HEAD da branch em 27/06/2026 (lido de /refs no git.sr.ht).
pkgname = "neuwld-amd"
pkgver = "0.1_git20260627"
pkgrel = 0
build_style = "meson"
hostmakedepends = ["meson", "pkgconf"]
makedepends = [
    "fontconfig-devel",
    "libdrm-devel",
    "linux-headers",
    "mesa-devel",
    "pixman-devel",
    "wayland-devel",
    "wayland-protocols",
]
provides = ["neuwld"]
replaces = ["neuwld"]
pkgdesc = "Wayland DRM/EGL abstraction library with the AMD backend"
license = "MIT"
url = "https://git.sr.ht/~shrub900/neuwld"
source = "https://git.sr.ht/~shrub900/neuwld/archive/0046e83cb7f6abf2b910e9966678322b278eefe7.tar.gz"
sha256 = "a30bef890ec03812c92d44184b6f1f4e046624ce94ff5e7a2b6aad8f6e79c7be"


def post_install(self):
    self.install_license("COPYING")


@split("devel")
def _(self):
    return self.default_devel()
