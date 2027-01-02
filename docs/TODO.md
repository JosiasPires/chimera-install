# Estado do projeto

> **Nota (stack trocada).** Este arquivo é registro de sessões. O desktop agora é
> `charawc` — com `charabar` (barra) e `charactl` (controle), um único
> `~/.config/charawc/config.lua`, wallpaper desenhado pelo compositor, `grim`+`slurp`
> para captura e `swaylock` para lock. Não existem mais `bswc`, `neuipc`, `mojito`,
> `wawa`, `swiv`, `chum`, `hst`, `physlock` nem `wallust` compilado com cargo.
> As entradas abaixo que citam esses nomes descrevem o que havia **naquele
> momento**; para o comportamento atual, `README.md` §10, `docs/wiki/Desktop.md` e `site/desktop.md`.
>
> **Nota (04/12/2026).** `CPORTS_TEMPLATES` e o wrapper `cports-build` também
> saíram (commit fd5ef24): não existe mais instalação de templates no alvo, e a
> seção que os descreve é histórica. O overlay tem **sete** pacotes — `booster`,
> `charawc`, `luciole`, `neuswc`, `neuwld`, `wallust` em `cports/extra` e o
> template de categoria em `cports/main` —, não os dez que o texto abaixo lista.
> `neuipc` não existe. O notificador é `mako` (Chimera `main`); `dunst` saiu do
> projeto em 04/12.

Documento de estado, não diário. Substitui o antigo TODO cronológico, que
mantinha como pendentes vários itens já implementados e testados (teste com
`DESKTOP=yes`, config do bswc, cports, screenlock) e por isso enganava mais do
que ajudava. O histórico virou a seção [Lições](#5-lições), que guarda o que
custou tempo e continua valendo.

Última atualização: 02/01/2027.

> **Nota (rodada final, 02/01/2027).** `neuwld` r4: merge `f092a0e` de
> `diag/amdgpu-compute-fallback` (`3f43aa3`) em `sdma-backend` — **sem mudança de
> comportamento do blend**: só diagnóstico. O `compute_setup()` registra o
> resultado das duas queries (`query_gpu_info`, `query_compute_ip`), família/revisão,
> compute e rings, e cada saída (`enabled` ou `disabled` com o motivo: supported=false,
> `WLD_AMDGPU_COMPUTE=0`, falha de IB, alocação ou mapeamento do shader). Com
> `WLD_AMDGPU_STATS=1` (definido antes de iniciar `~/start-charawc.sh`), a linha
> `wld: amdgpu stats fallback:` imprime os contadores de fallback de
> `blend_region`/`blend_scaled` por motivo (disabled, broken, source, same, format,
> small, ib, batch, transform), pixels e formatos origem→destino. `meson test` (7/7)
> e `compute-blend-test` (15/15 default e compute=1, 13/13 fallback) passaram.
> Diagnóstico da sessão antiga: `grep -E 'libwld|libswc' /proc/$(pgrep -n -x charawc)/maps | grep deleted`
> não mostrou nada (não era biblioteca antiga); numa sessão nova o foot fez
> `blend_gpu=443, blend_cpu=0`; na sessão antiga `compute_enabled` ficou falso.
> **Direct scanout (encerrado):** o teste isolado
> `test/legacy_pageflip_test.c` (`experiment/direct-scanout`, não mergeado) provou
> que o page flip legado aceita XR24→XR24, mas **rejeita AR24 com EINVAL** — tanto
> dumb quanto dmabuf AR24 linear do cliente em VRAM, com e sem `FB_MODIFIERS`.
> Direct scanout não foi implementado; o branch ficou só com o teste.
> O instalador ganhou a opção `MPV=yes` (padrão no desktop): instala `mpv` e
> escreve `~/.config/mpv/mpv.conf` com `vo=gpu` e `hwdec=vaapi`; `MPV=no` omite
> ambos (e `DESKTOP=no` ignora a opção). `WIREGUARD=yes` agora instala também
> `wireguard-tools-wg-quick` e `nftables` (além de `openresolv`), e a FAQ ganhou
> o guia de DNS/Cloudflare e DNS dentro da VPN.

> **Nota (02/01/2027).** Stack atual: `neuwld` r3 (`c631bc9`), `neuswc` r7
> (`3fe35d8`; pelo caminho: viewport do proxy, foco de layer exclusivo e clique
> fora fechando o rofi), `charawc` r9 (`9eeb35e`: barra esconde workspaces
> vazios, `cliphist` com previews de imagem/URI de arquivo, screenshots copiam
> PNG para o clipboard) e `luciole` r0 1.3.0. O `wallust` ficou só com as
> paletas (acentos quentes: `color3` dourado, `color1` coral no secundário);
> fundo do rofi e do swaylock vem do `config.lua` via wrappers
> `~/.local/bin/{rofi,swaylock}`. `BLUETOOTH=yes` no instalador instala
> `bluez` + `bluetui` (deps, incluindo `bluez-dinit` e `pipewire-bluetooth`,
> vêm com o `bluez`) e habilita `bluetoothd`. CI passou a reutilizar pacotes publicados,
> indexar antes de compilar e cachear ccache (rodadas de PR em ~1–2 min).
>
> **Nota (31/12/2026).** O `neuwld` publicado passou a `pkgrel 3` (commit
> `c631bc9` em `sdma-backend`, merge de `overview-solid-fills`): preenchimentos
> parciais copiam blocos de um tile sólido 256x256 num cache LRU de 16 entradas
> (4 MiB), o overview com 6 janelas fica em ~52 fps (60 fps com 1–2) e o mpv
> `--vo=gpu --hwdec=vaapi` mantém o decode por hardware ativo. `neuswc`
> continua em `e323a30`.

---

## 1. Verificado com execução real

Tudo abaixo rodou em QEMU/KVM (6 GiB, 12 vCPU, virtio, OVMF) com
`tools/qemu-test.py`. A evidência veio do console serial, de `/var/log/messages`
ou de captura VNC — não de inspeção de código.

| Item | Evidência |
| --- | --- |
| instalação fase 1 (ISO → disco, base-full, LUKS2) | disco estabiliza em ~4,6 GB após 11–17 min |
| fase 2 (`TWO_PHASE=yes`) | `~/finish-chimera-setup.sh` em 2m07s–2m09s, termina com `Reboot:` |
| booster compilado do fonte | imagem de 12,2 MB (contra 65 MB do initramfs-tools) |
| UKI trocada de forma atômica | 25 MB, anterior preservada como `chimera.efi.prev` |
| Secure Boot, ponta a ponta | dentro da máquina instalada: `Setup Mode: ✓ Disabled`, `Secure Boot: ✓ Enabled`, `Vendor Keys: microsoft`, `sbctl list-files` com as duas UKIs, `sbctl verify` **limpo** (3 assinadas, nenhum ✗) |
| boot pela UKI assinada com booster | `BdsDxe: starting Boot0005 "Chimera Linux" … \EFI\Linux\chimera.efi`, `Enter passphrase for cryptroot`, `Unlocking...`, nenhuma linha `Begin: Loading essential drivers` |
| ESP sem kernel cru | depois da UKI, `/boot/vmlinuz-<kver>` é removido (a imagem embute kernel+initrd): o ESP fica com `EFI/Linux/{chimera,chimera-rescue}.efi`, `EFI/BOOT/BOOTX64.EFI`, `booster-<kver>.img` e, só com `BOOT_FALLBACK=yes`, `initrd.img-<kver>` |
| boot sem FDE | verificado depois do conserto do `modules_force_load`: `vda` enumerado, `/dev/vda2` montado, `[  OK  ] elogind`, `login:` no serial |
| autologin no tty1 | verificado: `boot.d/agetty` ligado e a sessão do usuário sobe (antes o unit era escrito e nunca iniciado) |
| desktop (prebuilt: bswc/neuswc/neuwld/wawa/mojito/rofi) | capturas de desktop, bar, rofi, emoji, thunar, foot, librewolf |
| zram | `zram-device@zram0` no boot, `swapon --show` |
| `SCREENLOCK=yes` (physlock) | compila com `HAVE_SYSTEMD=0 HAVE_ELOGIND=1`, setuid, PAM em `/usr/lib/pam.d/physlock`, trava o VT (`root: Password:`) e destrava com a senha |
| `KMSCON=yes` | kmscon v10.1.2 no tty1 com login e sessão no `seat0`; bswc sobe e desenha **com o kmscon vivo** (janela `foot` na tela) |
| `CPORTS_TEMPLATES=yes` | `/usr/local/src/chimera-cports` com os templates atuais (charawc, neuswc, neuwld, booster, luciole, wallust) + `/usr/local/bin/cports-build` |
| `SYSLOG=yes` | `dinitctl status syslog-ng` = STARTED, `/var/log/messages` populado |
| memória em idle | 517 MiB de 5919; AnonPages ~32 MB; bswc 17 MB de RSS |
| boot até o `login:` | 8,5 s (LUKS em 3,8 s) |

## 2. O que falta

### 2.1 Testes que nunca rodaram — resultado (02/12/2026)

Rodados numa instalação `TWO_PHASE=yes` + `DESKTOP=yes` +
`CPORTS_TEMPLATES=yes` (6 GiB, virtio, OVMF comum):

| Item | Resultado |
| --- | --- |
| `cports-build` | **verificado de ponta a ponta.** `./cbuild keygen`, `./cbuild bootstrap` (559 MiB, 43 s) e `./cbuild pkg user/pfetch` (5 s) geraram `pfetch-0.0_git20240101-r0.apk`; `apk add --allow-untrusted` instalou e `pfetch` roda. O `cports-build` do instalador foi reescrito com esse fluxo. |
| microcode | **verificado até a UKI.** Com `ucode-amd-full` instalado, `/boot/amd-ucode.img` (305.152 B) e a UKI passou a ter exatamente esse tamanho a mais (26.265.088 → 26.570.240). O kernel da VM não aplica microcode, então a aplicação em si continua não observável. |
| poda de kernels | **verificada com kernel real.** `apk add linux-lts` gerou `booster-6.18.66-0-generic.img` e reconstruiu as duas UKIs; `apk del linux-lts` registrou `Pruning obsolete kernel: 6.18.66-0-generic`, apagou imagem, `config` e `initrd` daquele kernel e reconstruiu as UKIs de volta para o 7.3.7 (com `.prev` preservada). |
| `FILEMANAGER=luciole` | **verificado no sistema instalado.** luciole 0.1.0 (musl) roda sob bswc (`connected compositor=yes`, EGL 1.5, 185 MiB RSS), abre janela, registra `org.freedesktop.FileManager1` e `dev.noctalia.luciole`, e o portal responde `FileChooser version 4` com `portals.conf` preferindo luciole. |
| matriz #4, #5 | **não rodados.** grub+FDE e initramfs-tools+systemd-boot. (Sem FDE foi coberto: EFISTUB + UKI + booster em ext4 puro, até o prompt de login.) |

Três bugs apareceram só porque esses testes rodaram:

- **"travar no splash do TianoCore" era medição, não boot.** Com `<video
  model='virtio'/>` o framebuffer continua mostrando o logo do firmware (não há
  KMS inicial) e o booster imprime o pedido de passphrase **uma vez** no serial,
  então anexar o `virsh console` depois mostra tela vazia — três instalações
  foram perseguidas por isso. O mesmo ESP boota com secboot, com secboot+SMM e
  com secboot+SMM+virtio-gpu; o teste que isola o problema de verdade é bootar o
  ESP direto no `qemu-system-x86_64` com `-serial stdio`;
- **o microcode era procurado só no install**: se o pacote falhasse (DNS), o
  caminho ficava vazio no helper de refresh para sempre. Agora o helper procura
  `/boot/*ucode*.img` em runtime e o `setup_microcode` tenta 3 vezes;
- **`base-cbuild-host` não traz `cbuild`** — cbuild é o script de um checkout do
  cports. O `cports-build` agora clona a árvore, gera chave, faz bootstrap e
  compila; e o instalador adiciona `ruff`, sem o qual o cbuild aborta na
  validação do template.

### 2.1.1 O boot silencioso: `modules_force_load`

Uma instalação **sem FDE** nunca bootava: nenhuma mensagem, nenhum panic, CPU
ociosa, `sbctl verify` limpo e a UKI assinada correta — o suspeito natural era o
Secure Boot, e não era. A causa: o booster não carregava o driver do disco
(`virtio_blk`), então `root=` nunca aparecia, e o `mount_timeout` do booster
espera **para sempre** quando vale 0, sem imprimir nada.

Por que só aparecia sem FDE: com LUKS o caminho do `crypttab` acaba carregando os
módulos de armazenamento, mascarando o problema. A correção é forçar os drivers
de mídia no `/etc/booster.yaml`:

```yaml
modules_force_load: ext4,virtio_pci,virtio_blk,nvme,ahci,sd_mod,usb_storage
```

Diagnóstico que fecha em minutos, se aparecer de novo: bootar o kernel e o initrd
extraídos da UKI direto no `qemu-system-x86_64` com
`booster.log=debug,console`; se parar depois de `loading keymap file
/console/keymap` e o `dmesg` não mostrar `vda`, é isso.

### 2.1.2 O overlay de .apk no GitHub Actions

Os pacotes compilam aqui, um a um, com `cbuild`: `neuwld`, `neuswc`, `charawc`,
`booster`, `wallust` e `luciole` (e o template de categoria em `cports/main`).

No runner do GitHub o job falhava, e a causa era **a imagem do runner**:
`ubuntu-latest` passou a apontar para 26.04, e lá os *triggers* do apk não
executam dentro do sandbox do cbuild:

```
* execve: Permission denied
ERROR: lib/apk/exec/shadow-4.17.2-r0.trigger: exited with error 127
4 errors; 891.9 MiB in 165 packages
=> neuwld: ERROR: failed to install dependencies
```

As 91 dependências instalam; só os scripts de trigger morrem com EPERM, e o
cbuild traduz isso como `failed to update bldroot`. As mesmas operações
(`apk update`, `apk upgrade --available`) rodam sem erro **fora** do sandbox na
mesma máquina — ou seja, não é repositório, template nem disco.

Correção: o job está fixado em `ubuntu-24.04`, onde os triggers executam. Se
algum dia o 24.04 for retirado do catálogo do GitHub, o caminho é investigar o
`enter()` do cbuild (bwrap + fakeroot) na imagem nova.

### 2.2 Fora de escopo (decisão)

- **TPM/FIDO2 para destravar o LUKS**: não haverá autounlock. Além de o
  `systemd-cryptenroll` não ser empacotado no Chimera, um segredo deslacrado por
  TPM pode ser reproduzido contra um kernel comprometido, o que anula o motivo de
  assinar a UKI.
- **`dbx`**: `sbctl enroll-keys --microsoft` não escreve a lista de revogação, e
  não vamos escrever. dbx só serve contra bootloaders *revogados*; aplicá-lo é
  irreversível, pode inutilizar a máquina com uma lista ruim e não protege nada
  que a assinatura da UKI já não proteja aqui.

### 2.3 Bloqueado de fora

`freeway` (compositor alternativo sobre neuswc) para em
`[68/93] 'wld/drm.h' file not found`: o `neuwld` instala `wayland-client.pc` e
`wayland-server.pc`, não esse header. Fora do escopo por decisão explícita.

## 3. Decisões de projeto

**Boot**: EFISTUB + UKI + booster, sem bootloader, raiz LUKS — e é o **default**
desde 01/12/2026 (a variável ainda apontava para `grub`, contra o caminho
principal do projeto). `uki`, `systemd-boot` e GRUB continuam como escolha no
wizard. Pedir um caminho UEFI com `FIRMWARE=bios`, seja pelo wizard ou por answer
file, troca o layout para UEFI com aviso — não existe EFISTUB em BIOS.

**`ukify` não assina neste sistema.** Ele delega ao `sbsign`, que o Chimera não
empacota (404 em `main` e `user`). A imagem é gerada limpa e assinada com
`sbctl`, inclusive no hook de kernel — senão uma atualização deixaria a UKI sem
assinatura e o boot morreria no firmware.

**Seat**: `elogind` + `turnstiled` sempre. O modo kiosk sem elogind
(`SEAT=none`) foi **removido**: `swc-launch` abre o DRM sem seat manager, mas
áudio, notificações, screenshots e gvfs dependem de sessão e degradam calados.

**Notificações**: `mako`. (O `dunst` foi removido do projeto em 04/12.)

**Papel de parede**: desenhado pelo próprio `charawc` (PNG via libspng, até
64 MiB) a partir de `appearance.wallpaper` no `config.lua`; a paleta vem do
`wallust`, e os fundos do rofi e do swaylock usam o mesmo `config.lua` pelos
wrappers `~/.local/bin/{rofi,swaylock}`. `wawa` e `wbg` são história.

**Log**: `syslog-ng` vem do `base-full` e fica **ligado por padrão**
(`SYSLOG=yes`, recomendado): escreve em `/var/log/messages`. Sem ele, o que loga
em `/dev/log` (o `swc-launch`, por exemplo) perde a mensagem — foi assim que uma
falha de compositor ficou sem explicação por uma sessão inteira. Use
`SYSLOG=no` para desligar.

**Tamanho em disco não é objetivo.** O número que motivou o projeto era RAM em
idle, mal interpretado por um tempo como tamanho instalado. `LEAN`, `LIGHT` e
`PROFILE=minimal` existiram e foram removidos; `base-full` é a única base.

**cports** (histórico — a opção e o wrapper saíram em 04/12):
`CPORTS_TEMPLATES=yes` **não instalava** nada da stack, só deixava os templates
em `/usr/local/src/chimera-cports` e o `cports-build` para compilar como usuário.
Hoje isso é manual: `apk add base-cbuild-host`, clonar o cports, copiar os
templates e `./cbuild pkg` (ver `cports/README.md`). Quem só quer o desktop usa
`prebuilt` ou `git`. `DESKTOP_SOURCE=cports` deixou de existir como opção de
instalação: o `cbuild` recusa rodar como root, e o wizard oferecia a opção para
depois morrer com o disco já escrito.

**Sem automount.** O `devmon` do Chimera não é automounter: é o monitor de
dispositivos do dinit por trás de `early-devmon`, e mascará-lo quebra
dependências de dispositivo. O thunar monta via gvfs ao clicar.

## 4. Como testar

```sh
make check                                             # sh -n, dash -n, shellcheck
make smoke                                             # VM curta, só fase 1
make e2e                                               # duas fases
make e2e-sb                                            # duas fases + Secure Boot
python3 tools/qemu-test.py --answers examples/answers-desktop.txt \
    --phase2 --name teste --keep        # precisa de vncdotool no PATH
make site                                              # gen-packages + vitepress -> build/site
```

O harness cria a VM com vídeo `virtio` — **obrigatório**: com `vga`/bochs não há
render node e o compositor morre com `Could not determine render node path`, o
que já foi confundido com bug de kmscon.

Ferramentas de diagnóstico usadas nas sessões:

* console serial por `virsh console` com um pty controlado por arquivo;
* VNC (`vncdotool`) para a tela — atenção: o teclado do VNC come `~`, come `//` e
  às vezes desbalanceia quotes, então prefira comandos sem caracteres
  especiais;
* `openvt -f -c N -- comando` para dar um VT real a um processo que exige um (foi
  assim que o physlock foi testado);
* `SYSLOG=yes` + `grep /var/log/messages` para o que não aparece na tela.

## 5. Lições

**Um nome de pacote errado derruba a instalação inteira.** O `apk` recusa a
transação toda se um nome não existe (`pam-devel` não existe; é
`linux-pam-devel`), e isso acontece minutos depois de apagar o disco. O
instalador agora confere a lista com `apk search -x` antes de formatar.

**O Chimera não tem `/etc/pam.d`.** Os serviços PAM vivem em `/usr/lib/pam.d`;
escrever no caminho do FHS falha calado e o desbloqueio nunca autentica.

**`sbctl` só assina `*.efi`.** O temporário `.chimera.efi.new` era ignorado; hoje
é `chimera.tmp.efi`, assinado sem `-s`, e o caminho final é registrado depois do
`mv`.

**`apk-dist` duplica módulos no `booster build`.** O hook de refresh move
`/usr/lib/modules/<kver>/apk-dist` de lado antes de compilar, igual ao instalador.

**Verificar é melhor que confiar na substituição.** Um `INITRAMFS_TYPE` chegou
truncado (`"booste"`) numa geração e o helper caiu no ramo do initramfs-tools
reportando sucesso — a UKI ficou com o initrd antigo. O instalador agora faz
`grep` de cada valor substituído no arquivo gerado e aborta se divergir.

**Precisa de um DRM device, e o caminho é o gbm.** O `neuwld` tenta os backends
na ordem `gbm`, `amdgpu`, `intel`, `nouveau`, `dumb`: `gbm` pede o renderer à
Mesa (`virgl` numa VM com virtio-gpu), então AMD, Intel e NVIDIA funcionam com o
mesmo pacote; `amdgpu` é o segundo (SDMA 4.x, compute GFX9 em Renoir/gfx90c por
padrão) e o *dumb* continua por último para hardware sem EGL, e é lento. Em
QEMU: `<model type='virtio'/>` com virglrenderer no host, ou passthrough de GPU.

**`swc-launch` resolve o VT sozinho.** Ele escolhe um VT livre, troca e toma o
DRM; por isso convive com o kmscon, que fica no tty1. O `kmscon-launch-gui` (OSC
`setBackground` → `kmscon_session_set_background`) só é necessário para
compositores que tomam o VT atual, como sway via libseat.

**Assinatura no `ukify` exige as chaves antes do build.** Argumento apontando para
arquivo gerado por outro passo tem que ser condicional — o `die` de um
`ukify`/`booster`/`apk` não diz qual arquivo faltou.

**A barra é processo filho do compositor.** `charabar` recebe um snapshot do
`bar` já validado por `--settings` e é reiniciado quando essa seção muda; não há
`bar.sh` nem stdin a alimentar.

**`swaylock` serve, e é o que o instalador usa.** A nota antiga dizia que não,
porque o neuswc não teria `ext-session-lock-v1` — ele tem: o `libswc.so` exporta
`ext_session_lock_manager_v1`, `ext_session_lock_v1` e
`ext_session_lock_surface_v1`. O `wlr-input-inhibitor` que o swaylock 1.7 pedia
não existe aqui, mas o 1.8 não o usa. O physlock fazia o lock pelo VT/PAM e saiu
com a stack antiga.

## 6. Estrutura

```
chimera-install.sh          instalador (POSIX sh, wizard + answer file, duas fases)
tools/check.sh              sh -n / dash -n / shellcheck, guardas de estilo
tools/qemu-test.py          harness de VM: instala, responde prompts, valida fim
Makefile                    check, smoke, e2e, e2e-sb, site, clean
cports/extra/               templates (charawc, neuswc, neuwld, booster,
                            luciole, wallust) para cbuild
cports/main/                template da categoria extra
extras/                     rofi (tema + emoji), powermenu e cliphist-menu;
                            captura é grim+slurp (copia PNG para o clipboard);
                            ~/bin/audio é gerado pelo instalador, não fica aqui
examples/answers-*.txt      answer files de exemplo (rastreados no git)
local-test/                 answer files e scripts das minhas rodadas; ignorado
                            pelo .gitignore, não vai para o repositório
docs/img/                   (removido) capturas da stack antiga, sem uso
docs/REVIEW.md              revisão de qualidade do instalador
site/*.md                   páginas do site (VitePress)
site/.vitepress/            config + tema gruvbox-material (claro e escuro)
tools/gen-packages.py       gera site/packages.md a partir dos templates
package.json                vitepress; `npm run build` -> build/site
.github/workflows/pages.yml site + repositório apk publicados juntos
```
