# booster: gerador de initramfs em Go, e o initramfs deste projeto.
#
# Não é empacotado no Chimera (ausente de main e de user), então o instalador
# compilava no alvo -- o que exige o toolchain Go e leva minutos. Aqui ele é
# construído no CI e publicado na overlay, como o resto do stack.
#
# O upstream tem dois binários, e o layout é o do PKGBUILD dele em packaging/:
#   generator/generator -> /usr/bin/booster       (o comando que gera a imagem)
#   init/init           -> /usr/lib/booster/init  (o que roda como PID 1 no initramfs)
#   (o upstream não publica página de man: docs/ só tem manpage.md e um png)
#
# Não há vendor/: o cbuild resolve os módulos com `go mod download`, que roda
# com rede (as fases de build não têm).
pkgname = "booster"
pkgver = "0.13"
pkgrel = 0
build_style = "go"
hostmakedepends = [
    "go",
]
pkgdesc = "Fast and secure initramfs generator"
license = "Apache-2.0"
url = "https://github.com/anatol/booster"
source = f"{url}/archive/refs/tags/{pkgver}.tar.gz"
sha256 = "5d6c2b56758380441a46e38f7f760eb1ffbe3008498d68676cd67458816ef5fe"
# os testes do upstream mexem com loop devices e imagens: não cabem no sandbox
options = ["!check"]


def build(self):
    self.golang.build(args=["./generator"])
    self.golang.build(args=["./init"])


def install(self):
    self.install_bin("build/generator", name="booster")
    # dest is a directory, so the file name has to be given explicitly --
    # without `name` this lands as /usr/lib/booster/init/init and `booster build`
    # then fails with "read /usr/lib/booster/init: is a directory"
    self.install_file("build/init", "usr/lib/booster", name="init", mode=0o755)
