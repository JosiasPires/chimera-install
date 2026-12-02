# TODO e backlog — chimera-install

Revisão completa feita em 2026-11-30 (fim do dia), depois de:

- 6 auditorias independentes (instalação base, booster, bootloaders/Secure Boot,
  stack Wayland, templates cports, zram/rede/serviços) confrontando o código com
  a ISO `chimera-linux-x86_64-LIVE-20261103-base`, os índices do
  `pkgs.chimera-linux.org` e as fontes upstream;
- duas instalações completas na VM libvirt (booster+UKI e booster+fallback),
  com boots reais dos dois caminhos;
- build e execução de **bswc** e **luwm** dentro da VM;
- comparação com dois scripts de referência do usuário (`Downloads/teste.sh` e
  `Documents/suckless/chiTest.sh`).

Legenda: **P0** quebra instalação/boot · **P1** bug provável em cenário comum ·
**P2** robustez/manutenção · **P3** funcionalidade a decidir.

---

## 1. O que está verificado com execução real

Não é estimativa — cada linha abaixo foi exercitada.

| item | evidência |
| --- | --- |
| instalação base completa | `E2E_RC=0`, sistema boota e loga |
| LUKS2 + ext4 + crypttab | passphrase aceita no boot |
| booster + UKI | firmware → systemd-boot → UKI → booster → dinit → login |
| fallback initramfs-tools | boot com **só** a entrada de resgate → `Please unlock disk cryptroot` → login |
| ESP no `/etc/fstab` | `/dev/vda1 on /boot type vfat` depois de reiniciar |
| zram | `swapon --show` → `/dev/zram0 1024M PRIO 100` |
| senha (root/usuário) | login real com a senha definida |
| bswc compilado e rodando | RSS 13.796 kB, 1 thread, 0,2 % CPU em idle (dumb) |
| luwm compilado e rodando | RSS 9.176 kB, 1 thread, 0 % CPU (dumb) |
| 77/82 nomes de pacote | conferidos com `cmd:`/`pc:` no índice |
| `sed -i` do Chimera é BSD | `sed -i '' ...` obrigatório; corrigido |

**Nada** da stack bswc foi testado com GPU real (a VM só tem virtio-gpu). O
caminho EGL/GLES do `notjustamdgpu` nunca rodou.

---

## 2. P0 — precisa fazer antes de qualquer release

### 2.1 Teste ponta a ponta com `DESKTOP=yes`
O instalador agora compila a stack (o `bmake install` inexistente foi
substituído por `install -Dm755`, `PKGS_X11=` no lugar de `DERIVE=1`,
`-Ddrivers=auto`, `-Dxwayland=disabled`), mas **esse caminho nunca foi
executado**. É o único item que transforma o resto deste documento em fato.
Tempo estimado: 20 min de VM.

### 2.2 Poda de artefatos de kernels removidos
`booster-<kver>.img`, `00-booster-<kver>.conf` e `EFI/Linux/*-<kver>.efi` ficam
para sempre. Os hooks do Chimera só varrem `/boot/initrd.img-*`
(`50-initramfs.sh`) e `/usr/lib/modules` (`05-prune-kernels.sh`). Numa ESP de
1 GB isso enche.
→ implementar no `chimera-kernel-refresh`: para cada kver ausente de
`/usr/lib/modules`, apagar imagem, entrada e UKI.

### 2.3 Refresh para `BOOTLOADER=uki` + `INITRAMFS=initramfs-tools`
`install_kernel_refresh` começa com `[ "$INITRAMFS" = booster ] || return 0`.
Nesse combo, kernel novo = UKI velha (o `systemd-boot-ukify` só instala
`/usr/bin/ukify`; não há hook `kernel.d`, e o Chimera não tem `kernel-install`).

### 2.4 `bswc` sem config = não sobe
Resolvido em parte: o config agora vai para `~/.config/bswc/bswc.conf`. Falta
(i) gerar config também quando `USER_NAME` está vazio de forma explícita,
(ii) mensagem no resumo final dizendo onde ele está.

### 2.5 Bindings mortas na config do bswc
`spawn footclient` foi trocado por `spawn foot`; a binding do `neumenu_run`
ficou comentada. Ou instalar `neumenu` (ver 5.3) ou remover de vez.

---

## 3. P1 — bugs prováveis

### 3.1 `chimera-bootstrap -f` incondicional
O script sempre passa `-f`, anulando a proteção contra destino não vazio
(documentado como "verifique que é o destino certo"). → rodar sem `-f`, e só
repetir com `-f` após confirmação.

### 3.2 Instalação local (`-l`) ignorada
O `chimera-bootstrap` do ISO suporta `-l` (copia `/run/live/rootfs`),
`-L PATH`, `-C DIR` (cache de pacotes) e `-r REPO`. Hoje o instalador sempre
baixa tudo pela rede, mesmo bootado do live. → oferecer `BOOTSTRAP=local|net`
no wizard, com `-C` para cachear.

### 3.3 Perfil minimal depende de `install_if`
`base-bootstrap` traz só apk-tools + chimerautils + chimera-repo-main. Getty,
syslog, chrony e udevd chegam por `*-dinit`/`*-dinit-links` implícitos. Se um
split não vier, `enable_service` emite "not found, skipping" e o sistema sobe
sem getty. → listar explicitamente `nyagetty-dinit-links`, `syslog-ng-dinit`,
`chrony-dinit-links`, `dhcpcd-dinit`, `dinit-chimera-udev` e tratar
syslog/agetty ausentes como fatais.

### 3.4 `resolv.conf` do live fica no destino
O `chimera-chroot` oficial substitui durante a sessão e restaura no fim. Nós
copiamos e deixamos. → remover no `finalize` (ou deixar vazio quando
`NETSTACK=none`).

### 3.5 `partprobe` não existe no Chimera
`partprobe "$DISK" 2>/dev/null || true` é no-op permanente. → `udevadm settle` +
`blockdev --rereadpt` (com `have` antes) ou simplesmente remover.

### 3.6 GRUB com FDE: entradas automáticas sem `root=`
Resolvido em parte (`GRUB_CMDLINE_LINUX="root=/dev/mapper/cryptroot"`), mas o
`10_linux` continua gerando entradas com `root=UUID=<ext4 dentro do LUKS>`, que
não bootam. → avaliar remover essas entradas do menu (`GRUB_DISABLE_...`) ou
marcá-las.

### 3.7 `systemd-boot`: fixar o ESP
`gen-systemd-boot` autodetecta; já falhou com "Couldn't find EFI system
partition" dentro de chroot. → gravar `SD_BOOT_ESP_PATH=/boot` e
`SD_BOOT_BOOT_PATH=/boot` em `/etc/default/systemd-boot`.

### 3.8 booster clonado do master
`git clone --depth 1` sem tag = build não reprodutível (a 0.13 foi a versão
auditada). → `--branch 0.13` (ou SHA) e gravar a versão em `/etc/booster.version`.

### 3.9 workaround do `apk-dist` é um hack
Hoje o instalador move `apk-dist` para fora, builda e devolve. O
`chiTest.sh` faz o certo: **patch no gerador** (`generator/kmod.go`) para pular
`apk-dist` e tolerar módulo não resolvido. → adotar o patch (cports ou sed
aplicado ao fonte antes do build) e, idealmente, mandar upstream.

### 3.10 `apk add` um por um
~35 transações apk separadas. → uma chamada com todos os nomes, separando apenas
os opcionais que podem falhar.

### 3.11 microcode
`--microcode` do `ukify` e o encadeamento no GRUB existem, mas nunca foram
testados com `ucode-amd` real no boot (só o arquivo `.img` aparece em `/boot`).

### 3.12 Secure Boot de verdade
O fluxo `sbctl create-keys`/`enroll-keys --microsoft`/`sign` nunca rodou com
firmware em setup mode. O teste de setup mode foi corrigido
(`grep -qi 'setup mode.*enabled'`), mas o caminho completo (incluindo
`sbctl sign` em arquivos que o `ukify` não assinou) merece um teste em VM com
OVMF + secure boot ligado.

---

## 4. P2 — robustez e manutenção

- **Restaurar `apk-dist` em qualquer saída**: hoje só é devolvido no caminho
  feliz; um `die` no meio deixa a árvore de módulos sem a cópia pristine. O
  `trap cleanup` cobre mounts, não isso.
- **Segredos na linha de comando**: `openssl passwd -6 -salt S "$_pw"` expõe a
  senha em `ps`. → `openssl passwd -6 -stdin` (ou `usermod -p` com o hash).
- **Log**: `chmod 600` já é feito; falta garantir que nenhum echo de senha entre
  no log (o `ask_secret` loga `<hidden>`, ok) e apagar o arquivo de answers
  temporário.
- **Idempotência**: rodar o instalador duas vezes no mesmo alvo deve falhar
  limpo, não pela metade. O `-f` do bootstrap atrapalha (3.1).
- **`check_only` (`-c`)**: hoje só valida pré-requisitos; poderia validar
  conectividade, espaço, existência dos pacotes e o layout escolhido.
- **Testes automatizados no repo**: um harness que roda o instalador em QEMU com
  answer file e verifica os artefatos (entradas, imagens, fstab, serviços). Hoje
  o "teste" é manual via console serial.
- **`sh -n`/`mksh -n` no CI** + `shellcheck` (com supressões para mksh) para não
  voltar a introduzir `sed -i` GNU ou `local`.
- **`mount /run` no chroot**: o `mount_pseudo` faz `--rbind /run`, o que vaza
  `/run/live` para o sistema instalado; o `chimera-chroot` oficial usa `/tmp`.
  → usar `tmp` e manter `/run` vazio.

---

## 5. P3 — funcionalidades a decidir

### 5.1 EFISTUB puro (sem bootloader)
O `chiTest.sh` faz assim: copia `vmlinuz` e `initrd.img` para
`/efi/EFI/Linux/` e registra com `efibootmgr --unicode "root=UUID=... rw
initrd=\\EFI\\Linux\\initrd.img"`. Zero bootloader, zero menu, boot direto.
→ oferecer como `BOOTLOADER=efistub` (é o mais leve e combina com o objetivo
<100 MB), com o custo de não ter menu de seleção nem fallback automático.

### 5.2 Instalação em duas fases (base → reboot → finish)
O `chiTest.sh` separa: instalação base + entrada EFI temporária, reinicia, e o
`finish-chimera-setup.sh` (rodando como usuário) monta a UKI definitiva.
É o único jeito honesto de suportar **cports**, porque o `cbuild` se recusa a
rodar como root e precisa de bwrap. → avaliar adotar como opção
(`TWO_PHASE=yes`), o que resolve 2.3 e o caminho cports de uma vez.

### 5.3 Extras Wayland (do `teste.sh`)
`neumenu` (launcher), `mojito` (barra), `wawa` (wallpaper), `chum`
(screenshot), `swiv` (visualizador de imagens). Hoje o bswc sobe sem launcher e
com a binding de menu morta. → checkboxes no wizard, com `apk` quando existir e
build do fonte quando não.

### 5.4 `SEAT=elogind|none`
Para kiosk single-user: `elogind` + `polkitd` + `turnstiled` custam ~14 MB de
RAM e não são necessários ao bswc (o `swc-launch` setuid abre os devices e cria
`/tmp/XDG_RUNTIME_DIR_<uid>`). → opção no wizard, com aviso do que se perde
(`/run/user`, polkit para o NetworkManager, áudio via pipewire).

### 5.5 Perfil `lighter=yes` (números medidos)
- `/var/cache/apk`: **1,2 GB** → apagar no finalize;
- `/usr/lib/modules/*/apk-dist`: **183 MB** (o `kernel/` real tem 4,8 MB) →
  apagar, com o custo de `apk fix` reinstalar;
- `/usr/share/fonts/noto`: **197 MB** → fonte bitmap (~1 MB);
- `/usr/lib/python3.14`: **67 MB** → só existe por causa do `ukify`; sem UKI não
  precisa;
- `/usr/share/locale`: **63 MB**, `/usr/share/man`: **36 MB** → cortar.

### 5.6 zram: caminho documentado e swappiness
O `chiTest.sh` usa `/etc/dinit-zram.d/zram0.conf` (`[zram0]`, `size`, `algorithm
= zstd`, `format = mkswap -U clear %0`) e `vm.swappiness=100` em
`/etc/sysctl.d/`. Nós gravamos `/etc/dinit-zram.conf`. Ambos funcionam (o helper
lê `*.conf` do `dinit-zram.d` e depois o arquivo único), mas o caminho `d`
permite várias instâncias → migrar e adicionar o sysctl.

### 5.7 Opções de instalação que faltam (vistas nos dois scripts)
`sshd` (habilitar/não), backend Wi-Fi do NetworkManager
(`wpa_supplicant|iwd`), `EDITOR`, `PKG_CONFIG_PATH` para `/usr/local` (só se
alguém quiser instalar stack fora do `apk`).

### 5.8 Templates cports
Se o caminho cports for para frente: `build_style` não existe (`custom`/`meson`
errados para neuwld/bswc), neuwld é BSD make com `DRM_DRIVERS=`, bswc não tem
`install`, falta `options=["etcfiles"]`, `LICENCE`→`COPYING`, `pkgdesc` com
parênteses, listas fora de ordem, `-devel` não é automático. O `cbuild lint`
passa depois dessas correções (validado por auditoria em scratch).

---

## 6. Comparação com os scripts de referência

### `Downloads/teste.sh` (pós-instalação, roda como usuário com `doas`)

**Acerta (e nós já adotamos):** `swc-launch bswc`; `notjustamdgpu` +
`-Ddrivers=amdgpu`; `mesa-devel`; `bmake` + `cp` (sem `install`); config em
`$XDG_CONFIG_HOME`; `sed -i ''`; espera do socket `wayland-0` antes de subir
barra/terminal/wallpaper; `PKGS = ${PKGS_CORE}` para tirar X11.

**Erra:** `-Ddriver=intel`/`-Ddriver=nouveau` (a opção é `drivers`, array — só o
caminho AMD funciona); `bmake` sem `CC=clang` (o `config.mk` usa `CC ?= cc` e o
Chimera não tem `cc`); instala em `/usr/local` e resolve com `PKG_CONFIG_PATH`
no `~/.profile`; roda como root mas escreve no `$HOME` do usuário; sem
`set -u`; todo erro de build vira `warn`.

### `Documents/suckless/chiTest.sh` (instalador em duas fases + cports)

**Idéias boas:** EFISTUB puro como boot temporário; patch no `kmod.go` do
booster para ignorar `apk-dist`; cports rodando como **usuário** (correto); UKI
gerada por trigger apk do próprio pacote; `@/etc/kernel/cmdline` no `ukify`;
`swappiness=100`; `dinit-zram.d`; `genfstab`; `ask_password` com `stty -echo` e
`trap` de restauração (nós temos os dois).

**Problemas:** instala `python-flake8`/`python-black`/`base-cbuild-host` no
sistema final (só para formatar um `template.py`); `apk upgrade --available`
numa rolling no meio da instalação; UKI escrita sempre em
`/efi/EFI/Linux/chimera.efi` (um kernel sobrescreve o outro, sem fallback);
`booster.trigger` é criado no diretório do template mas não é instalado por
`install()` — o trigger provavelmente nunca roda; `apk del --force-broken-world
initramfs-tools`; `passwd` via stdin (PAM — verificar antes de confiar, como já
aconteceu com o `chpasswd`); sem verificação de que o boot funciona.

---

## 7. Matriz de testes que falta cobrir

| # | FDE | initramfs | bootloader | fallback | perfil | desktop | status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | sim | booster | uki | — | standard | não | ✔ testado |
| 2 | sim | booster | systemd-boot | sim | standard | não | ✔ testado |
| 3 | sim | booster | uki | sim | standard | não | ✔ testado (efistub + resgate) |
| 4 | sim | booster | grub | sim | standard | não | ✗ |
| 5 | não | booster | systemd-boot | sim | standard | não | ✗ |
| 6 | sim | initramfs-tools | systemd-boot | — | standard | não | ✗ |
| 7 | sim | booster | uki | — | minimal | não | ✗ |
| 8 | sim | booster | uki | — | standard | **sim** | ✔ testado (prebuilt) |
| 9 | não | booster | efistub | — | minimal | sim | ✗ (5.1) |
| 10 | sim | booster | uki | — | standard | sim | parcial: desktop ok, Secure Boot real ✗ |

---

## 8. Decisões já tomadas (2026-11-30, fim do dia)

- **EFISTUB + UKI sem bootloader é o caminho principal** (`BOOTLOADER=efistub`,
  agora o default). O firmware carrega a UKI assinada direto; a ESP só guarda
  imagens assinadas, então a raiz pode ficar 100 % criptografada — não existe
  mais o `/boot` não-cifrado que o GRUB exigia. É também o boot mais rápido.
- **`uki` (UKI + menu do systemd-boot) continua existindo** para quem quiser
  escolher kernel no menu.
- **`SEAT`: elogind + polkit + turnstile por padrão.** A opção `SEAT=none`
  continua no backlog (5.4), mas não é o default.
- **Fallback do initramfs-tools continua ligado por default** (`BOOT_FALLBACK=yes`).
  São 65 MB **de disco** por kernel, não de RAM (ver 2.5); só é carregado se
  alguém escolher a entrada de resgate no menu da firmware.
- **Instalação em duas fases: implementada** (`TWO_PHASE=yes`, forçada quando
  `DESKTOP_SOURCE=cports`). A fase 1 instala a base com initramfs-tools; a fase 2
  (`~/finish-chimera-setup.sh`, rodando como usuário) compila o booster, roda o
  `chimera-kernel-refresh` e deixa a UKI definitiva no ar.

## 8.1 Pendências que ainda dependem de você

1. `DRM_DRIVER` default: hoje `amdgpu`. Vale virar `auto`?
2. `DESKTOP` default: hoje `no`. Virar `yes`, já que é o objetivo do projeto?
3. Remover de vez `DESKTOP_SOURCE=cports` ou manter (agora que a fase 2 existe)?

## 8.2 Correção sobre o fallback (resposta à dúvida)

O "65 MB" é **peso em disco** (a imagem `initrd.img-<kver>` do initramfs-tools
na ESP), não consumo de RAM. Em RAM ele só custa algo quando é a entrada
efetivamente bootada — e nesse caso o custo é o normal de um initramfs Debian
(uns 20–40 MB durante o boot, liberados ao trocar para a raiz).

Como o `chiTest.sh` faz: **não tem fallback**. Ele escreve uma única UKI em
`/efi/EFI/Linux/chimera.efi`, apontada por uma entrada EFI fixa, e sobrescreve
esse arquivo a cada versão de kernel — logo só existe a versão mais nova, sem
resgate. Ele até pergunta se quer remover o `initramfs-tools`, mas não mantém
uma segunda imagem.

O nosso modelo com `BOOT_FALLBACK=yes` custa 65 MB por kernel na ESP e ganha uma
segunda entrada ("Chimera Linux rescue") que abre o LUKS com o initramfs-tools
se o booster quebrar.

## 9. Ordem sugerida de execução

1. 2.1 teste com `DESKTOP=yes` (valida o que acabou de mudar);
2. 2.2 poda + 2.3 refresh do UKI (evita sistema que enche/fica sem boot);
3. 3.1 / 3.2 (`-f`, `-l`) + 3.3 (perfil minimal) — estabilidade da base;
4. 3.8 / 3.9 (pin do booster + patch do `apk-dist`) — reprodutibilidade;
5. 5.3 extras + 5.5 `lighter` — os objetivos do projeto (<100 MB);
6. 5.1 EFISTUB e 5.2 duas fases — simplificação estrutural.

## 10. Verificado em 2026-12-01 (madrugada) — EFISTUB de ponta a ponta

Duas instalações completas na VM com OVMF:

1. `DESKTOP=yes` + `BOOT_FALLBACK=yes` + booster + fastfetch → **compilou e
   instalou a stack bswc inteira** (`launcher written`, `wayland stack ready`,
   0 falhas). Fecha o item 2.1.
2. `BOOTLOADER=efistub` (sem bootloader) → UKI de 26 MB em
   `EFI/Linux/chimera.efi`, resgate de 79 MB em `chimera-rescue.efi`, cópia em
   `EFI/BOOT/BOOTX64.EFI`, entradas NVRAM "Chimera Linux" / "Chimera Linux
   rescue". Boot real: firmware → UKI → booster → LUKS → dinit → login.
   `ls /boot/EFI` mostra **só** `BOOT` e `Linux` (nenhum systemd-boot).
   `BootCurrent: 0002`, fastfetch com a arte da Glenda funcionando.

Bugs encontrados e corrigidos nesse teste:

- a validação do answer file ainda recusava `BOOTLOADER=efistub`
  ("must be grub, systemd-boot or uki");
- o caso `efistub)` da lista de pacotes (ukify + efibootmgr) estava ausente;
- `install_bootloader` não despachava para `install_efistub` (a instalação
  terminava **sem bootloader nenhum** — sintoma: ESP com `EFI/` vazio);
- `efibootmgr` prepende cada entrada nova ao BootOrder, então o resgate subia
  como default; agora a primária é criada por último.

Ainda em aberto do teste: `fastfetch` mostra `Shell sh` para o root (o root usa
`/bin/sh`; só o usuário tem mksh) e a arte fica 1 coluna desalinhada por causa
do `padding` do logo.

## Validado em VM (dez/2026) — instalação `DESKTOP_SOURCE=prebuilt`

Com o `git.sr.ht` recusando clientes não-browser (TLS completa em 0,34 s e a
resposta HTTP nunca chega; `418` para páginas, silêncio no `git-upload-pack`),
a stack foi instalada pelos `.apk` publicados no overlay do `chimera-suckless`.
O `APKINDEX.tar.gz` desse overlay **não é gzip** (começa com `ADBd`), então o
caminho prebuilt resolve os nomes pela API do GitHub e instala por URL com
`--allow-untrusted`.

Resultados medidos (VM 6 GB / 12 vCPU, virtio-gpu + virgl):

| item | resultado |
| --- | --- |
| boot até `login:` (firmware + UKI + LUKS + dinit + getty) | **8,5 s** (desbloqueio LUKS em 3,8 s) |
| RAM em idle (bswc + kmscon, sem apps) | **517 MiB usados** de 5919, 5401 disponíveis |
| RSS do bswc | 17,4 MiB (+ 13,1 MiB do `swc-launch`) |
| parse do `bswc.conf` | **`config: loaded 28 binding(s)`** — nenhum atalho rejeitado |
| foot | ok (`super+t`) |
| rofi | ok, `-show run` e `-show drun`, tema embutido aplicado |
| thunar | ok, navega `/home/alucard`, UI em pt-BR |
| firefox | ok, `example.com` renderizado em Wayland (`MOZ_ENABLE_WAYLAND=1`) |

### Defeitos abertos na stack

1. **`grim` não funciona**: `compositor doesn't support the screen capture
   protocol` — o neuswc não implementa `wlr-screencopy`. O `swcsnap` que o
   `fullscreenshot.sh` usa vem do fonte do neuswc (sr.ht), e não está nos
   `.apk`. Workaround usado no teste: `ffmpeg -f kmsgrab -vf
   hwdownload,format=bgr0` como root.
2. **`wbg` falha**: `shm.c:96: failed to mmap SHM backing memory file`, e o
   output é reportado como `1280x800, scale=0` (escala inválida). `/dev/shm`
   tem 1 GB e está vazio — não é falta de espaço, é a implementação de
   `wl_shm`/layer-shell do neuswc.
3. **`mojito` não desenha**: imprime `setup done` e nada aparece — mesma classe
   de problema (bar precisa de layer-shell + shm).
4. **wallpaper do instalador falha** no download (Wikimedia responde 403 ao
   `fetch`/`curl` sem User-Agent). Precisa de `-A` e de um fallback local.

### Screenlock

`swaylock` é o candidato: a documentação atual exige **`ext-session-lock-v1`**
e as versões antigas usavam `wlr-layer-shell`. O neuswc fala layer-shell (a
mojito chega a inicializar), então há chance real. Se nenhum dos dois
protocolos existir, o que se escreve é pequeno: superfície layer-shell em
fullscreen + prompt de senha via PAM.

## Segunda rodada (dez/2026): bar, wallpaper e o que falta

Depois do E2E, os defeitos de wbg/mojito foram investigados um a um.

### `wbg`: neuswc não envia `wl_output.scale`

O log mostrava `output: unknown unknown (1280x800, scale=0)` e o erro vinha de
`shm.c:96`: o buffer é criado como `width * scale, height * scale` (main.c:151),
então **scale=0 gera um buffer de tamanho zero** e o `mmap` falha.

Correção aplicada (patch local, precisa ir para o cports/upstream):

```diff
-    const int scale = output->scale;
+    int scale = output->scale; if (scale <= 0) scale = 1;
```

Dois problemas de build no Chimera, também encontrados:

1. `linux/memfd.h` não existe no musl/Chimera — o `memfd_create()` vem de
   `<sys/mman.h>` com `_GNU_SOURCE`; a linha do include precisa sair.
2. o build padrão não tem JPEG: ou se compila com `libjpeg-turbo`, ou o
   wallpaper é convertido para PNG antes (foi o que usei).

Com isso o wallpaper aparece. **A correção de raiz é o neuswc emitir
`wl_output.scale`** (hoje ele também não manda make/model, daí `unknown unknown`).

### `mojito`: não estava quebrado

A barra só desenha quando recebe dados na **stdin**; sem isso ela imprime
`setup done` e sai. Rodando `bar.sh | mojito -p -f 'monospace 10'` a barra sobe
normal (hora à esquerda, interface de rede à direita). O instalador já entrega o
`bar.sh`; o problema era a invocação no teste.

### `wallust`: fora do repositório do Chimera

Não existe pacote `wallust` (`apk search` vazio). Compilado do fonte
(codeberg) com clang e target musl: **6m32s**, binário de 8,2 MB. `wallust run`
extrai a paleta em 2s e grava `~/.config/wallust/wallust.toml`.

### Screenlock: resposta definitiva

`swaylock-1.8.6-r0` está empacotado, mas falha com:

```
[main.c:1207] Missing ext-session-lock-v1
```

O neuswc **não implementa `ext-session-lock-v1`** e o swaylock 1.8 exige esse
protocolo (a versão 1.7 aceitava `--layer-shell`). **Correção (01/12/2026):** o
neuswc tem `wlr-layer-shell` v5 de verdade (`libswc/layer_shell.c` registra o
global; o mojito usa e sobe), mas **não tem `wlr-input-inhibitor`** — e o
swaylock 1.7 exige os dois (`state.layer_shell && state.input_inhibit_manager`)
para entrar no caminho layer-shell. Ou seja, 1.7 também não serve.
Caminhos possíveis, em ordem
de custo:

1. empacotar **swaylock 1.7.x** e usar `--layer-shell` (o neuswc tem
   layer-shell — wbg e mojito provam);
2. patch pequeno no swaylock 1.8 trocando a dependência por layer-shell;
3. locker próprio: superfície layer-shell em fullscreen + PAM (~300 linhas).

## Freeway: tentativa completa (dez/2026, sr.ht de volta)

O sr.ht voltou durante a sessão (`200` em 2,5 s) e a stack experimental foi
tentada de verdade. Resultado: **o freeway compila e é aceito pelo neuwld**;
a cadeia para em um header do neuwld, não no freeway.

| passo | resultado |
| --- | --- |
| `git clone https://git.sr.ht/~shrub900/freeway` | ok |
| `bmake` puro | **falha: `/bin/sh: gcc: not found`** — o Makefile fixa `gcc` |
| `bmake CC=clang` | ok (libwayland-client/server/util + scanner) |
| `make install PREFIX=/usr/local` | ok: `wayland-client.pc`, `wayland-server.pc`, `wayland-scanner.pc` — **sem egl e sem cursor**, como o README avisa |
| neuwld: `bmake` | falha (`ENABLE_SHARED` / `ENABLE_WAYLAND` indefinidos — o Makefile espera um `config.mk` que não está no repo) |
| neuwld: `meson setup -Ddrivers=auto` | **ok, e resolve `wayland-server 1.23.0` do freeway** |
| neuswc: `meson setup` com `PKG_CONFIG_PATH=/usr/local` | ok depois de `libxkbcommon-devel`, `libdrm-devel`, `libinput-devel`; `wld found: YES 0.0` |
| neuswc: `ninja` | para em [68/93]: **`'wld/drm.h' file not found`** |

Os nomes de pacote do guia Alpine não valem no Chimera: `expat-devel` →
`libexpat-devel`, `pixman-dev` → `pixman-devel`, `libxkbcommon-dev` →
`libxkbcommon-devel`, e `libinput-devel`/`libdrm-devel` faltavam.

O bloqueio restante é o `neuwld` não instalar `include/wld/drm.h` (ou instalar
em outro prefixo) — o que é ajustável no template do cports. Ou seja: o freeway
não se provou inviável; a integração ficou a um header de distância.

## Correção importante: `wawa` e `swcsnap` (o guia wayland.fyi está certo)

Testes anteriores usaram `wbg` (do dnkl, autor do foot) e `kmsgrab` via root para
screenshot. Isso estava errado para esta stack:

* **`wbg`** é uma ferramenta de fora do ecossistema; ela é a que está empacotada
  no `main` do Chimera, mas depende de `wl_output.scale` — que o neuswc não
  envia — e por isso precisou de patch (scale=0 → buffer zero → mmap falha).
* **`wawa`** é a ferramenta nativa do ecossistema (`wawa stretch <img>`), do mesmo
  autor do neuswc. Validado na VM: `wawa stretch /tmp/wall.png` pinta o
  wallpaper **sem patch nenhum**.
* **`swcsnap` já vem no pacote `neuswc`** (`apk info -L neuswc` → `/usr/bin/swcsnap`).
  `swcsnap image /tmp/x.ppm` funciona como usuário comum, sem root, sem grim.
  Ou seja: o `fullscreenshot.sh` do guia (swcsnap + conversor) é o caminho certo,
  e a conclusão anterior de "grim não funciona, precisa de kmsgrab como root"
  só valia para teste de tela.

Ajustes aplicados no projeto: o launcher prefere `wawa` (com `wbg` como fallback),
e o `fullscreenshot.sh` converte com `magick`, cai para `ffmpeg`, e se não houver
nenhum dos dois salva `.ppm` em vez de um `.png` falso.

### Fontes e emoji (dez/2026)

* **SpaceMono Nerd Font** vem do release asset pinado
  `nerd-fonts/v3.5.1/SpaceMono.zip` (16 MB), não do pacote `fonts-nerd` (que traz
  a coleção inteira). Só as quatro faces planas são extraídas para
  `/usr/share/fonts/SpaceMonoNerd` (`fc-match "SpaceMono Nerd Font"` →
  `SpaceMonoNerdFont-Regular.ttf`). **Atenção:** o bloco antigo usava `curl` no
  ambiente live (que não tem curl, só `fetch`) e `unzip` inexistente — corrigido.
* **rofi-emoji não existe no Chimera** (`apk search emoji` só acha fontes e
  python-emoji). O instalador entrega o modo: lista de 160 emojis +
  `~/.local/bin/rofi-emoji` (script mode) + `wl-copy` para a área de transferência
  + `fonts-noto-emoji-ttf` para desenhar os glifos coloridos.
* **Pegadinha:** rofi aceita `nome:comando` **só** em `-modi` na linha de
  comando. Colocar em `modes:`/`modi:` do `config.rasi` faz o rofi abortar com
  "Mode emoji is not found". Por isso o `super+a` passa
  `-modi "emoji:<home>/.local/bin/rofi-emoji"` e o config fica sem o modo.

### Bar (dez/2026): layout do waybar do dotfiles

`extras/mojito/bar.sh` passou a imitar o `config.jsonc` do dotfiles:

| waybar | bar.sh |
| --- | --- |
| `modules-left: clock` (`{:%H:%M, %d/%m/%Y}`) | mesma formatação à esquerda |
| `modules-center: river/tags` com foco destacado | 1..N do `bswcctl get_workspace` (responde `ok 1 5`), ativa com bloco `3C3836` + `D8A657` |
| `modules-right: network, temperature, battery` | mesmo, lidos de `/sys` |
| `height 30`, `margin 4`, borda inferior 3px `color8` | `-g Wx30+4+4`, `-u 3 -U 3C3836` |
| fonte SpaceMono Nerd Font 13 | idem |

**Limitação encontrada:** mojito desenha com **uma única fonte, sem fallback**.
As runas ᚠ ᚢ ᚦ do dotfiles saem em branco (o `Noto Sans Runic` está instalado,
mas só valeria com fallback do Pango, que é o que o waybar usa e o mojito não).
Por isso o padrão são números; `MOJITO_TAGS='ᚠ ᚢ ᚦ ᚨ ᚱ'` permite tentar as runas.

### Lote de verificação (dez/2026) — microcode, kmscon, dunst, librewolf

| item | resultado |
| --- | --- |
| **microcode** | `ucode-amd-full-20260622-r0 [installed]` e `/boot/amd-ucode.img` (305 KB) gerado; o UKI é montado com `ukify --microcode`. A VM não tem microcode para aplicar (CPU virtual), então o que se prova é a fiação, não a aplicação |
| **kmscon** | processo vivo: `/usr/bin/kmscon --vt tty2 --seats seat0`. `dinitctl status kmscon` diz "service not loaded" — o serviço não fica supervisionado, provavelmente porque o kmscon se desliga do pai; candidato a `type = bgprocess` |
| **dunst** | notificação real na tela (`notify-send`), canto superior direito, tema escuro — `docs/img/dunst.png` |
| **librewolf** | `apk add librewolf` (4161 MiB no sistema) e `example.com` renderizado em Wayland — `docs/img/librewolf.png` |
| **`/boot`** | montado com `umask=0077`: só root lê. `ls /boot` como usuário dá *Permission denied*, o que já me fez achar que faltavam arquivos. UKIs estão lá: `chimera.efi` 26 MB e `chimera-rescue.efi` 79 MB |

`BROWSER=none|librewolf` virou opção do wizard (pacote + bind `super+f`).

## Secure Boot: onde travou (dez/2026)

A tentativa de validar Secure Boot de verdade encontrou o bloqueio **na VM, não
no instalador**:

1. `sbctl status` respondia `system is not booted with UEFI`, apesar de
   `/sys/firmware/efi` existir e `efibootmgr` listar entradas.
2. A causa está no XML do domínio:

```xml
<feature enabled='no' name='enrolled-keys'/>
<feature enabled='no' name='secure-boot'/>
```

Ou seja: o firmware nunca foi configurado para Secure Boot. O `libvirt` só usa
`OVMF_CODE.secboot.4m.fd` (que existe em `/usr/share/edk2/x64/`) quando essas
features estão em `yes`.
3. Com as duas em `yes` e o NVRAM apagado (modo Setup), o OVMF **para no boot
   manager** em vez de cair no `\EFI\BOOT\BOOTX64.EFI`, e o menu não responde
   pelo console serial nem por `virsh send-key`.

Receita para o teste completo, na próxima:

```sh
# 1. features em yes no XML + OVMF secboot (libvirt faz sozinho)
# 2. criar uma entrada de boot antes de reiniciar, ou bootar o ISO com GRUB no
#    serial (console=ttyS0) para conseguir rodar o instalador
# 3. instalar com SECUREBOOT=yes: o instalador já detecta Setup Mode,
#    cria as chaves, faz enroll e assina as UKIs (código verificado, não rodado)
```

**Duas fases (`TWO_PHASE=yes`)** validada em 01/12/2026 (ver o apêndice no fim deste
arquivo). O parágrafo abaixo é o estado anterior a esse teste. Ciclos de VM deste lote
foram para o Secure Boot. Achado de leitura: o script da fase 2 não chama
`sbctl`, então `TWO_PHASE=yes` + `SECUREBOOT=yes` deixaria a fase 1 com uma UKI
não assinada, que o firmware recusaria assim que as chaves estivessem inscritas.
Isso precisa ser resolvido antes de oferecer as duas opções juntas.

### Secure Boot: segunda tentativa (com OVMF secboot) — travou no splash

Receita do que foi feito, para não repetir o caminho errado:

1. O XML original tinha `<feature enabled='no' name='secure-boot'/>` e o loader
   fixo em `OVMF_CODE.4m.fd` (não-secboot). Por isso `sbctl status` respondia
   `system is not booted with UEFI` — a mensagem é enganosa: quer dizer que o
   boot não é *Secure Boot capable*.
2. Usar `<os firmware='efi'>` com as features em `yes` **não basta**: o libvirt
   reescreve as features para `no` e continua escolhendo `OVMF_CODE.4m.fd`.
3. O que funciona no XML é declarar o loader explicitamente:

```xml
<os>
  <type arch='x86_64' machine='q35'>hvm</type>
  <loader readonly='yes' type='pflash' format='raw' secure='yes'>/usr/share/edk2/x64/OVMF_CODE.secboot.4m.fd</loader>
  <nvram template='/usr/share/edk2/x64/OVMF_VARS.4m.fd' templateFormat='raw' format='raw'>/var/lib/libvirt/qemu/nvram/chimera-sb_VARS.fd</nvram>
</os>
<features><smm state='on'/><acpi/><apic/></features>
```

`virsh dumpxml` confirma o loader secboot. Mas nessa configuração a VM **para
no splash do TianoCore**: CPU de ~14 s e parada, sem boot manager, sem mensagem,
sem IP. Secboot + SMM não chega a procurar dispositivo de boot neste QEMU.

### Como depurar firmware em VM sem GUI

Duas ferramentas que resolveram o "não vejo nada":

* `virsh screenshot` **não funciona com `egl-headless`** (`no surface`). Trocar
  para `<graphics type='vnc'/>` + `<model type='vga'/>` dá superfície e permite
  ver o firmware — foi assim que o splash apareceu;
* `virt-fw-vars -p -i <nvram>` (pacote `virt-firmware`, instalado via `uv`)
  imprime o conteúdo do VARS: entradas de boot, `BootOrder`, PK/KEK/db e
  `ConOut`. Mostrou `ConOut = GOP` (só gráfico) e nenhuma chave inscrita, ou
  seja, Setup Mode como esperado — o problema é o firmware não avançar, não as
  chaves.

A VM foi devolvida à configuração que funciona (OVMF sem secboot, egl-headless).
O caminho do instalador (`sbctl` detecta Setup Mode, cria chaves, faz enroll e
assina as UKIs) segue **não exercitado**.

### Secure Boot: funciona (dez/2026) — a receita

Provado na VM: UKI assinada, firmware em User Mode, raiz 100% LUKS, boot normal.

```xml
<os firmware='efi'>
  <type arch='x86_64' machine='q35'>hvm</type>
  <firmware>
    <feature enabled='no'  name='enrolled-keys'/>   <!-- setup mode -->
    <feature enabled='yes' name='secure-boot'/>
  </firmware>
</os>
<features><smm state='on'/></features>
```

`enrolled-keys='yes'` é o erro: faz o libvirt usar um template de NVRAM com as
chaves já inscritas (User Mode) e o firmware **para no splash do TianoCore**.
Com `no`, o libvirt escolhe `OVMF_CODE.secboot.4m.fd` (dumpxml confirma
`secure='yes'`) e o firmware sobe em **Setup Mode**.

Sequência verificada, na ordem:

```
sbctl status                  -> Setup Mode: Enabled / Secure Boot: Disabled
sbctl create-keys
sbctl enroll-keys --microsoft
sbctl sign -s /boot/EFI/Linux/chimera.efi
sbctl sign -s /boot/EFI/Linux/chimera-rescue.efi
sbctl sign -s /boot/EFI/BOOT/BOOTX64.EFI
reboot
```

No boot, o firmware agora escreve no serial e passa:
`BdsDxe: starting Boot0002 "UEFI Misc Device"` → `Enter passphrase for cryptroot`.
Depois do login: `Secure Boot: ✓ Enabled`, `Vendor Keys: microsoft`.

O `sign_efi_files()` do instalador faz exatamente isso (detecta setup mode,
`create-keys`, `enroll-keys [--microsoft]`, assina cada arquivo), e o `ukify`
recebe `--secureboot-private-key/--secureboot-certificate`. O script da fase 2
ganhou a mesma etapa (`sbctl create-keys`, enroll se estiver em setup mode,
`sign -s` nas três imagens), com aviso quando o firmware não está em setup mode.

### kmscon: não era bug (dez/2026)

`dinitctl status kmscon` como usuário responde `service not loaded`; com root:

```
$ doas dinitctl status kmscon
Service: kmscon
    File: /etc/dinit.d/kmscon
    State: STARTED
    Process ID: 838
838 /usr/bin/kmscon --vt tty2 --seats seat0
```

Ou seja, o serviço é supervisionado normalmente e `type = process` está certo
(kmscon fica em foreground). A conclusão anterior vinha de rodar `dinitctl` sem
privilégio — o socket de controle do dinit exige root.

### Itens 1 e 2 (duas fases / instalação com SECUREBOOT=yes): bloqueio

Os dois dependem de uma instalação nova a partir do ISO, e o ISO não bootou:

* a ISO é **limine** (`EFI/BOOT/BOOTX64.EFI` + `limine-bios-cd.bin` + `efi.img`);
* com `<boot dev='cdrom'/>` o firmware foi direto para o disco instalado — o CD
  não foi honrado nesta combinação secboot + SMM;
* o `sudo` do host passou a recusar autenticação no meio da sessão, então não deu
  para **apagar o NVRAM** (pré-requisito para voltar ao Setup Mode) antes de
  reinstalar.

Próximo passo definido: `virsh undefine chimera-bswc --nvram` (não precisa de
sudo, usa polkit) para zerar o NVRAM, subir com `-boot order=d`/cdrom primeiro e
conferir se o limine aceita OVMF secboot; se não aceitar, usar uma ISO com GRUB
ou instalar por PXE.

A VM segue com **Secure Boot: Enabled** (chaves inscritas, UKI assinada), que é o
estado provado da sessão anterior.

### Infra de teste: dois tropeços que travam a sessão (dez/2026)

1. **`virsh console` deixa um lock**: se o cliente morre mal (SIGKILL, timeout),
   toda tentativa seguinte falha com `Active console session exists for this
   domain`, e matar o processo não limpa — o lock é do libvirtd. Saída:
   `sudo systemctl restart libvirtd` (no Artix, `rc-service libvirtd restart`).
2. **O pty do serial não é legível pelo usuário**: QEMU expõe `/dev/pts/N` com
   dono `libvirt-qemu` e modo 600, então um bridge direto (`console_pty.py`,
   escrito para contornar o lock) só funciona com `sudo chmod 666 /dev/pts/N`.

Com os dois, o loop de teste vira: console travado → sem como digitar a
passphrase do LUKS → VM parada no prompt.

### Estado no fim da sessão

A VM ficou no prompt `Enter passphrase for cryptroot` (XML em **setup mode**,
hd apenas). Para voltar ao estado com Secure Boot ativo, depois de entrar:

```
doas sbctl enroll-keys --microsoft
doas sbctl sign -s /boot/EFI/Linux/chimera.efi
doas sbctl sign -s /boot/EFI/Linux/chimera-rescue.efi
doas sbctl sign -s /boot/EFI/BOOT/BOOTX64.EFI
sudo reboot
```

### Secure Boot: fluxo que funciona na prática (dez/2026)

O ISO do Chimera **não boota com o firmware secboot**: o GRUB para em
`Loading module 'boot'...` e não sai disso (com e sem SMM; o mesmo ISO boota
normalmente no OVMF comum). Ou seja, não é possível *instalar* já com
`SECUREBOOT=yes` nesta VM — mas dá para ativar o Secure Boot depois, e o
resultado é idêntico:

1. instalar normalmente (firmware OVMF comum);
2. trocar o firmware da VM para secboot em **setup mode**:
   `<feature enabled='no' name='enrolled-keys'/>` + `<feature enabled='yes'
   name='secure-boot'/>` (+ `<smm state='on'/>`);
3. entrar no sistema e rodar

```sh
doas sbctl enroll-keys --microsoft
doas sbctl sign -s /boot/EFI/Linux/chimera.efi
doas sbctl sign -s /boot/EFI/Linux/chimera-rescue.efi
doas sbctl sign -s /boot/EFI/BOOT/BOOTX64.EFI
```

4. reiniciar.

Verificado duas vezes nesta sessão: o firmware imprime
`BdsDxe: starting Boot0002 "UEFI Misc Device"` e chega ao
`Enter passphrase for cryptroot:`; depois do login, `Setup Mode: Disabled`,
**`Secure Boot: Enabled`**, `Vendor Keys: microsoft`.

Detalhe que custou tempo: `sbctl sign` via `doas sh -c "..."` falha com
`sbctl requires root to run: open /: permission denied` (ele checa o cwd);
rodando `doas sbctl sign -s <arquivo>` direto funciona. E arquivo já assinado
responde `File has already been signed` — não é erro.

### Duas fases: tentativa de teste (dez/2026)

O ISO **bootou** no firmware comum (a VM pegou IP 192.168.122.12), mas o shell
do live não apareceu no console serial nas tentativas seguintes, e a VM acabou
caindo no disco instalado. Sem console interativo não há como rodar o instalador
nem a fase 2.

O que ficou pronto para o teste:

* `local-test/answers-2f.txt` — `TWO_PHASE=yes`, `SECUREBOOT=no`, prebuilt,
  librewolf, hostname `chimera-2f`;
* fase 2 (`~/finish-chimera-setup.sh`) agora assina as UKIs e inscreve chaves
  quando o firmware está em setup mode (commit anterior);
* o wizard avisa quando duas fases e Secure Boot se combinam.

Para rodar: bootar o ISO com console serial funcionando (`console=tty0
console=ttyS0` na cmdline do live), executar o instalador com esse answer file,
reiniciar, entrar como usuário e rodar `~/finish-chimera-setup.sh`.

A VM foi devolvida com **Secure Boot: Enabled** (chaves inscritas, UKI assinada).

### Duas fases: validado de ponta a ponta (01/12/2026)

O ciclo completo rodou numa VM libvirt (6 GB, 12 vCPU, firmware OVMF comum,
vídeo virtio, `TWO_PHASE=yes` em `local-test/answers-2f.txt`):

1. **fase 1** — instalação inteira a partir do ISO live, ~35 min com
   `librewolf` e `linux-stable` no `apk add`. Terminou com
   `Installed size: 4.3G`, `boot: /dev/vda (uefi, efistub, initramfs: booster)`,
   `hostname: chimera-2f`. A UKI gravada nesta fase usa o
   `initrd.img-7.3.7-0-generic` do initramfs-tools.
2. **reboot** — o firmware carrega `\EFI\Linux\chimera.efi` (nenhum
   bootloader), pede a passphrase do cryptroot no console serial, sobe o
   sistema (`Chimera 7.3.7-0-generic (chimera-2f) (ttyS0)`).
3. **fase 2** — `~/finish-chimera-setup.sh` como `alucard`: instala o Go
   (46,7 MiB), compila o booster, grava `/etc/booster.yaml` e regenera as UKIs.
   Levou **2m07s**:
   ```
   ==> 4/5 building the booster image and the UKI
   chimera-kernel-refresh: booster image /boot/booster-7.3.7-0-generic.img
   Wrote unsigned /boot/EFI/Linux/chimera.efi
   chimera-kernel-refresh: UKI /boot/EFI/Linux/chimera.efi
   Wrote unsigned /boot/EFI/Linux/chimera-rescue.efi
   ==> 5/5 Secure Boot
   Secure Boot not requested; nothing to sign.
   ```
4. **reboot** — boot pela UKI com booster, confirmado no serial: o segmento do
   boot tem `BdsDxe: starting Boot0008 "Chimera Linux"` apontando para
   `\EFI\Linux\chimera.efi`, `Enter passphrase for cryptroot:` (o booster
   desbloqueia o LUKS) e **nenhuma** linha `Begin: Loading essential drivers`
   ou `/scripts/init-premount` do initramfs-tools — no lugar aparecem
   `Unlocking...`, `zram-device@zram0` e `Checking root file system`.

Três defeitos reais apareceram só porque o teste rodou:

* `ROFI_IMAGE_URL` e `SPACEMONO_URL` eram usadas e nunca definidas; com
  `set -u` o instalador morria no passo do rofi **depois** de instalar o sistema
  base (`0c50809`);
* a fase 1 chamava `ukify` com `booster-<kver>.img`, que só existe na fase 2
  (`FileNotFoundError`, `ukify failed`); agora a fase 1 monta a UKI temporária
  sobre `initrd.img-<kver>` (`8a8fa74`);
* instalação headless terminava sem getty serial — tty1 tem autologin e o
  console do kernel não é getty, então não havia como entrar. Agora o
  instalador escreve `/etc/dinit.d/agetty-serial` quando a cmdline tem `ttyS0`
  (`b1663ce`).

**bswc precisa de um render node.** Nesta VM o vídeo estava em `vga` (driver
`bochs`) para os screenshots: `/dev/dri` só tinha `card0`, e o compositor
morria com

```
bswc: ERROR: Could not determine render node path
bswc: ERROR: Could not initialize video backend
wsxwm: swc_initialize failed
```

o que fazia o autologin do tty1 entrar em laço (getty reinicia a sessão a cada
saída). Com `<model type='virtio'/>` aparecem `card0` e `renderD128`, e o
`bswc` sobe normalmente (`pgrep -a bswc` → `627 bswc`). Em hardware real é o
mesmo requisito: GPU com driver DRM que exponha render node (AMD, Intel,
NVIDIA com nvk).

Observação: `virsh screenshot` sai **preto** com vídeo virtio — a captura só
funciona com `vga`, que por sua vez não serve para o bswc. Para foto do desktop
é preciso `swcsnap` dentro do guest ou um cliente VNC.

A captura da tela do sistema de duas fases (`docs/img/two-phase-bswc-cursor.png`,
feita com `swcsnap image` dentro do guest e enviada ao host por `curl -T`) mostra
**fundo preto e o cursor do compositor** — que é o esperado ali, não uma falha:
aquele answer file (`local-test/answers-2f.txt`) tem `MOJITO=no` e `WAWA=no`, e
o download do wallpaper em `upload.wikimedia.org` falhou. O `start-bswc.sh` só
chama o `wawa` quando o arquivo existe (`[ -f ... ] &&`), então o fundo fica
preto mesmo. O instalador agora tenta uma segunda origem para o wallpaper.


---

## Apêndice: o que foi implementado em 01/12/2026 (segunda rodada)

Pedido: "faça tudo isso exceto freeway". O que entrou no script, por item:

| Item | Estado |
| --- | --- |
| `LEAN=yes` (RAM) | áudio sob demanda (`~/bin/audio`), sem syslog-ng/chrony, sem gvfs, devmon mascarado |
| `SEAT=none` (5.4) | elogind/polkitd/dbus-daemon/dinit-dbus/turnstiled mascarados (antes só eram "não habilitados" e subiam como dependência) |
| `LIGHT=yes` (5.5) | apk cache, `modules/*/apk-dist`, python3 sem UKI, man, locales (poupa pt_BR/en/C), noto quando há SpaceMono |
| screenlock | build do swaylock 1.7.3 com `--layer-shell` + `/etc/pam.d/swaylock` + `super+l` |
| cports (5.8) | copia `cports/` para `/usr/local/src/chimera-cports` e escreve `/usr/local/bin/cports-build` (cbuild recusa rodar como root) |
| zram (5.6) | `/etc/dinit-zram.d/zram0.conf` + `/etc/sysctl.d/60-zram.conf` (swappiness 100) |
| opções 5.7 | `SSHD`, `NM_WIFI` (backend do NetworkManager), `EDITOR` |
| robustez | senha via `-stdin` (não aparece em `ps`), `apk-dist` restaurado em qualquer saída, `/run` como tmpfs própria (não rbind do live), `guard_previous_run`, `-c` valida tamanho do disco e existência do pacote |
| CI/harness | `tools/check.sh` (`sh -n`, `mksh -n`, shellcheck, guardas contra `sed -i` GNU e senha em argv), `tools/qemu-test.py`, `Makefile` com `smoke`/`e2e`/`e2e-sb` |

O `neumenu`/`chum`/`swiv`/`hst` já existiam como opção desde antes; o que faltava
era o resto da lista.

### Sobre a memória (medido, não estimado)

Sistema instalado, bswc no ar, nada aberto:

```
MemTotal 5919 MB   MemAvailable 5487 MB
AnonPages 32 MB    Slab 63 MB (48 MB irrecuperável)   Cached 157 MB
VmallocUsed 32 MB  módulos 16 MB em 128 módulos carregados
RSS: bswc 17,1 MB · wireplumber 22,8 · syslog-ng 11,1 · polkitd 9,5 · pipewire 8,9
     gvfsd 7,5 · pipewire-pulse 7,4 · gvfsd-fuse 7,2 · chronyd 7,0 · udevd 5,2
```

Parar áudio + gvfs + syslog-ng + chrony baixou `MemAvailable` de 5487 para 5500
MB: **13 MB**, não os ~70 MB que a soma de RSS sugere — RSS conta cada página
compartilhada uma vez por processo, e a métrica honesta é PSS (23 MB para os
processos do usuário).

Conclusão: o usuário não é o gargalo. O que pesa é kernel (slab, vmalloc,
módulos). O `linux-tiny` do chimera-suckless ataca exatamente isso: 1115
`CONFIG_*=y`, zero módulos, sem áudio/debug embutido — e o "~110 MB idle" deles
é medido **no tty**, sem compositor; com o desktop o número deles fica perto do
nosso.

### Lição: assinatura no `ukify` exige as chaves antes do build

Com `SECUREBOOT=yes`, `install_uki`/`install_efistub` passavam
`--secureboot-private-key=/var/lib/sbctl/keys/db/db.key` para o `ukify`, mas as
chaves só nasciam dentro de `sign_efi_files()`, que roda **depois** do build. O
resultado era só `[error] ukify failed`, sem nenhuma pista — o instalador
chegava ao fim da cópia do sistema (4,8 GB escritos) e morria no último passo.

Agora existe `sbctl_ensure_keys()`, chamada antes de `install_bootloader`: cria
as chaves e, se o firmware estiver em setup mode, inscreve (`--microsoft` com
`SBCTL_MS=yes`). Os argumentos de assinatura só são passados quando
`db.key` existe de fato; caso contrário o build sai não assinado e
`sign_efi_files()` assina depois.

Regra geral que vale para o resto do script: **qualquer argumento que aponte
para um arquivo gerado por outro passo tem que ser condicional** — o `die` de
um `ukify`/`booster`/`apk` não diz qual arquivo faltou.

### Duas fases + Secure Boot: validado (01/12/2026)

A combinação que faltava, com firmware OVMF em setup mode (`--sb` no harness):

1. **fase 1** — instalação completa (14 min, 4,97 GB). Antes de montar qualquer
   imagem, `sbctl_ensure_keys` cria as chaves e inscreve as do firmware em setup
   mode (`Enrolled keys to the EFI variables!`); as UKIs são geradas **sem
   assinatura** e assinadas com `sbctl sign`.
2. **reboot** — o firmware carrega a UKI assinada e o Secure Boot fica ativo: o
   DVD não assinado passa a ser recusado (`Access Denied -- rejected probably by
   Secure Boot`), que é a prova de que a política está sendo aplicada.
3. **fase 2** — `~/finish-chimera-setup.sh` em 2m09s: compila o booster, gera as
   UKIs definitivas e assina as três:
   ```
   /boot/EFI/BOOT/BOOTX64.EFI     Signed: ✓ Signed
   /boot/EFI/Linux/chimera.efi    Signed: ✓ Signed
   ```
4. **reboot** — `Boot0004 "Chimera Linux"` → `\EFI\Linux\chimera.efi`, LUKS
   desbloqueado pelo booster, sem nenhuma linha do initramfs-tools.
5. **`sbctl status` no sistema instalado**:
   ```
   Owner GUID:   1dceffb5-4f05-44e2-a951-844ad4918642
   Setup Mode:   ✓ Disabled
   Secure Boot:  ✓ Enabled
   Vendor Keys:  microsoft
   ```

O bloqueio real era simples e invisível: `ukify` assina chamando **`sbsign`**, e
o Chimera não empacota `sbsigntools` nem `sbsign` (404 em `main` e em `user`).
Qualquer `--secureboot-*` no `ukify` morre com
`ValueError: sbsign, required for signing, is not installed`. Agora a imagem é
gerada limpa e assinada depois com `sbctl`, inclusive no
`chimera-kernel-refresh` (senão uma atualização de kernel deixaria a UKI sem
assinatura e o boot morreria no firmware).

### LEAN removido; serviços, áudio e automount (01/12/2026)

O `LEAN=yes` saiu. Os padrões agora são explícitos:

* `syslog-ng` e `chrony` são **instalados mas não habilitados** — nada nesta
  stack precisa de daemon de log (o launcher do bswc cai para `/tmp/bswc.log`
  quando `/dev/log` não existe) e o relógio não vale 7 MB de RSS.
  `dinitctl enable syslog-ng|chrony` traz de volta.
* **áudio é o padrão da distribuição**: pipewire, wireplumber e pipewire-pulse
  sobem no login. `~/bin/audio on|off|status` fica só como interruptor.
* `gvfs` continua vindo junto do `thunar` (é o que dá lixeira e pontos de
  montagem) — a pergunta era legítima, ele nunca foi instalado sozinho.
* `devmon` (o automounter do udevil) é **mascarado**: pendrive é montado sob
  demanda pelo thunar ou na mão, sem daemon rodando.

### kmscon + bswc no mesmo tty: validado com kmscon-launch-gui

Testado na VM (kmscon v10.1.2):

```
$ kmscon --vt tty2                 # com o bswc rodando
Error: drm_shared: Cannot set drm master for /dev/dri/card0 (Error -1)

$ kmscon --vt tty0
Warning: vt: cannot enter VT 0 (6): No such device or address

$ kmscon --vt tty2                 # com o bswc parado
terminal: Display pci-0000:00:01.0[Virtual-1] with backend [drm2d] ...

$ (dentro do kmscon) kmscon-launch-gui /home/alucard/start-bswc.sh
# pgrep: 2213 bswc · 1922 kmscon --vt tty2 · 2206 kmscon-launch-gui ...
# ls /run/user/1000/wayland-0 → existe
```

Ou seja: kmscon precisa ser dono do VT primeiro e depois **entregar** a GPU. O
instalador agora faz isso — `KMSCON=yes` coloca o kmscon no tty1, desliga o
autologin (que brigaria pelo VT), e escreve `~/start-gui.sh`
(`exec kmscon-launch-gui "$HOME/start-bswc.sh"`).

Detalhes que custaram tempo: `--seats` não existe mais (é `--libseat`, e passá-lo
explicitamente falha com "not connected to seat manager" porque o serviço sobe
fora de uma sessão de seat), e `tty0` não é VT de verdade — é alias do VT atual.

### Pesquisa externa (01/12/2026) — o que foi aplicado

Quatro investigações paralelas (assinatura de UKI, initramfs, stack Wayland,
convenções do dinit). O que virou código:

**dinit (a mais produtiva).** `depends-on = login.target` estava invertido — a
camada certa é `depends-on = local.target` + `before = login.target`, senão o
serviço (a) sobe junto com o alvo de login e (b) **morre quando ele para**.
Corrigido nos três serviços (kmscon, agetty, agetty-serial). Além disso:
`enable_service` agora usa `dinitctl --offline enable` (valida o nome e cria o
link relativo) em vez de symlink manual; e o "mask" de `SEAT=none` deixou de ser
`ln -sf /dev/null` — o dinit não tem mask, e um arquivo vazio carrega como
serviço *internal* que reporta `STARTED` sem rodar nada. Agora a descrição do
pacote é sombreada por um `type = internal` explícito, com o motivo escrito.

**UKI atômica.** O `ukify` escrevia direto em `/boot/EFI/Linux/chimera.efi`, que
é exatamente o caminho que a NVRAM aponta: queda de energia no meio = máquina
sem boot e sem menu para escolher outro. Agora os dois caminhos (instalador e
`chimera-kernel-refresh`) geram `.chimera.efi.new`, assinam com `sbctl sign -s`
(entra no banco do sbctl), verificam com `sbctl verify --json` e só então movem,
guardando a anterior como `chimera.efi.prev`.

**Hook do kernel renomeado** de `50-booster` para `60-uki`: no Chimera,
`/usr/lib/kernel.d/50-initramfs.sh` roda por ordem de nome e só regenera o
`initrd.img` quando ele falta; com o hook antes dele, o initrd de resgate podia
sair depois da UKI e ficar velho.

**Screenlock trocado.** A pesquisa mostrou que swaylock 1.7 **não** funciona
(falta `wlr-input-inhibitor`) e 1.8+ exige `ext-session-lock-v1`. Também não há
`ext-idle-notify` no neuswc, então `swayidle` não existe aqui. O instalador agora
compila o **physlock** (muennich): ele não fala Wayland — troca de VT e pede
senha por PAM, o que nenhum cliente consegue falsificar desenhando por cima
(é a falha histórica `swaylock#107`, marcada como segurança).

### O que a pesquisa recomendou e eu NÃO apliquei

- **TPM2/FIDO2 para LUKS**: o único caminho para unlock sub-segundo, mas
  `systemd-cryptenroll` não está empacotado no Chimera e o plugin FIDO2 do
  booster exige build com CGO. Fica como projeto à parte.
- **Baixar o custo do keyslot** (`--iter-time 500 --pbkdf-memory 262144`, de
  3,8 s para ~0,6-0,7 s): é uma decisão de segurança do usuário, não default.
- **`mako` em vez de `dunst`** (112 KiB vs 245 KiB, layer-shell nativo): troca
  fácil, mas muda a config que já está pronta; fica anotado.
- **dbx via fwupd**: `sbctl enroll-keys --microsoft` **não instala dbx**, e sem
  dbx o Secure Boot é decorativo contra loaders revogados. Aplicar dbx é
  irreversível (pode matar mídia de resgate antiga), então vira aviso no fim da
  instalação, não passo automático.

### Correções de fato que a pesquisa trouxe

- `neuswc` **tem** `wlr-layer-shell` v5 (eu tinha escrito que não). Falta
  `ext-session-lock-v1`, `wlr-input-inhibitor`, idle-notify, xdg-activation,
  screencopy e text-input-v3.
- `booster` 0.13 está mantido (último commit 02/11/2026), suporta LUKS2
  argon2id em Go com desempenho equivalente ao libargon2, e **exige**
  `/etc/vconsole.conf` quando `vconsole: true` — arquivo que o instalador já
  escreve, então não quebra.
- `ukify` 256 **só aceita** `--signtool=sbsign|pesign` (enum, não caminho);
  `systemd-sbsign` só existe do 257 em diante. O fluxo "gera sem assinatura e
  assina com sbctl" é o correto para o Chimera hoje, não um paliativo.

### Ciclo completo validado sem intervenção (01/12/2026)

`tools/qemu-test.py --answers local-test/answers-2f-sb.txt --phase2 --sb` rodou
sozinho do começo ao fim, e o sistema resultante:

```
/boot/initrd.img-7.3.7-0-generic   12,2 MB   (booster; era 65 MB do initramfs-tools)
/boot/EFI/Linux/chimera.efi        25,1 MB   (era 79 MB)
/boot/EFI/Linux/chimera.efi.prev   79,1 MB   (a anterior, preservada)
sbctl: Setup Mode ✓ Disabled · Secure Boot ✓ Enabled · chimera.efi ✓ signed

boot: BdsDxe: starting Boot0004 "Chimera Linux" -> \EFI\Linux\chimera.efi
      Enter passphrase for cryptroot: *** -> Unlocking... -> zram-device@zram0
```

Nenhuma linha `Begin: Loading essential drivers` — o initramfs é o booster.

O caminho até aqui exigiu quatro correções que só o teste ponta a ponta
revelaria: `sbctl` só assina `*.efi` (o temporário era `.chimera.efi.new`), o
hook de refresh não escondia o `apk-dist` (módulos duplicados quebravam o
`booster build`), a fase 2 não tinha retry de `apk` (um `DNS: transient error`
derrubou a instalação inteira uma vez) e o `INITRAMFS_TYPE` chegou truncado numa
das gerações — para esse último, que eu não consegui reproduzir, o instalador
agora **verifica** cada valor substituído no helper e aborta se divergir, e o
helper normaliza o valor em runtime.

### kmscon + swc: não há conflito (corrigido em 01/12/2026)

A primeira medição dizia que o `kmscon-launch-gui` não entregava a GPU ao bswc.
Estava errada, e a causa foi o harness: a VM era criada com
`<video><model type='vga'/></video>` (bochs), que dá só `card0` e **nenhum**
`/dev/dri/renderD128`. O erro real do compositor era outro:

```
running on /dev/tty7 ... ERROR: Could not determine render node path
ERROR: Could not initialize video backend / wsxwm: swc_initialize failed
```

Com o vídeo em `virtio` (renderD128 presente) e o kmscon vivo no tty1, o bswc
inicializa e **desenha** — verificado com uma janela `foot` na tela. O motivo é
que `swc-launch` escolhe um VT livre (tty7), faz a troca e toma o DRM por conta
própria; ele não depende de o kmscon largar o master. O `kmscon-launch-gui`
(OSC `setBackground` → `kmscon_session_set_background` → `seat_go_background`)
existe para compositors que tomam o VT atual, como sway/libseat.

Consequência prática com `KMSCON=yes`: a GUI sobe no VT que o `swc-launch`
escolher, não no tty1 do kmscon — a tela troca sozinha ao subir e volta ao
console ao sair. O harness agora usa `virtio`: testar compositor com `vga`
produz falso negativo, porque falta render node.

Notas da pesquisa (issues reais): kmscon#143 (`no-drm` como contorno antigo),
kmscon#268 (race entre o escape e o drop do master), kmscon#604 (VT fica em
VT_AUTO depois que a GUI sai), PR#385 (o `sleep 0.2` do launcher é justamente
para essa race) e aerynOS#2310 (`kmscon-launch-gui mango` funciona; o que
quebra é `--no-switchvt`).
