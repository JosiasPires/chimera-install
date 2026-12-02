# Estado do projeto

Documento de estado, não diário. Substitui o antigo TODO cronológico, que
mantinha como pendentes vários itens já implementados e testados (teste com
`DESKTOP=yes`, config do bswc, cports, screenlock) e por isso enganava mais do
que ajudava. O histórico virou a seção [Lições](#5-lições), que guarda o que
custou tempo e continua valendo.

Última atualização: 01/12/2026.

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
| Secure Boot | firmware recusa mídia não assinada; `sbctl status`: `Secure Boot ✓`, `Setup Mode ✗`; `chimera.efi ✓ signed` |
| boot pela UKI assinada com booster | `Boot0004 → \EFI\Linux\chimera.efi`, `Enter passphrase`, `Unlocking...`, nenhuma linha `Begin: Loading essential drivers` |
| desktop (prebuilt: bswc/neuswc/neuwld/wawa/mojito/rofi) | capturas de desktop, bar, rofi, emoji, thunar, foot, librewolf |
| zram | `zram-device@zram0` no boot, `swapon --show` |
| `SCREENLOCK=yes` (physlock) | compila com `HAVE_SYSTEMD=0 HAVE_ELOGIND=1`, setuid, PAM em `/usr/lib/pam.d/physlock`, trava o VT (`root: Password:`) e destrava com a senha |
| `KMSCON=yes` | kmscon v10.1.2 no tty1 com login e sessão no `seat0`; bswc sobe e desenha **com o kmscon vivo** (janela `foot` na tela) |
| `CPORTS_TEMPLATES=yes` | `/usr/local/src/chimera-cports` com 9 templates (bswc, neuswc, neuwld, neuipc, mojito, wawa, hst, pfetch, wallust) + `/usr/local/bin/cports-build` |
| `SYSLOG=yes` | `dinitctl status syslog-ng` = STARTED, `/var/log/messages` populado |
| memória em idle | 517 MiB de 5919; AnonPages ~32 MB; bswc 17 MB de RSS |
| boot até o `login:` | 8,5 s (LUKS em 3,8 s) |

## 2. O que falta

### 2.1 Testes que nunca rodaram

| Item | Como fechar |
| --- | --- |
| poda de kernels antigos | implementada em `chimera-kernel-refresh`; provar instalando dois kernels, removendo um e vendo sumir imagem, entrada e UKI |
| `NEUMENU=yes` de ponta a ponta | compila o pacote e o `super+a` aponta para `~/bin/appmenu.sh`; falta abrir o menu numa sessão real |
| `cports-build` de verdade | o `base-cbuild-host` já entra na lista quando `CPORTS_TEMPLATES=yes`; falta um `cports-build <pkg>` completo |
| microcode no boot | só o arquivo aparece em `/boot`; a VM não expõe microcode de CPU, então se prova a fiação, não a aplicação |
| matriz de boot #4, #5, #6 | grub+FDE, sem FDE, e initramfs-tools+systemd-boot — os únicos combos nunca instalados |

Os itens que dependiam do perfil `minimal` (#7 e #9 da matriz antiga) deixaram de
existir junto com o `PROFILE`.

### 2.2 Bloqueado de fora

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

**Notificações**: `mako`. O `dunst` empacotado é X11-only
(`Couldn't initialize X11 output`).

**Papel de parede**: `wawa` (nativo da stack); `wbg` exigia patch e ficou como
alternativa histórica.

**Log**: `syslog-ng` vem do `base-full` e fica desligado; `SYSLOG=yes` liga e
escreve em `/var/log/messages`. Sem ele, o que loga em `/dev/log` (o
`swc-launch`, por exemplo) perde a mensagem — foi assim que uma falha de
compositor ficou sem explicação por uma sessão inteira.

**Tamanho em disco não é objetivo.** O número que motivou o projeto era RAM em
idle, mal interpretado por um tempo como tamanho instalado. `LEAN`, `LIGHT` e
`PROFILE=minimal` existiram e foram removidos; `base-full` é a única base.

**cports**: `CPORTS_TEMPLATES=yes` **não instala** nada da stack — deixa os 9
templates em `/usr/local/src/chimera-cports`, o wrapper `cports-build` e o
`base-cbuild-host` (python, apk-tools, git, bubblewrap) para você compilar e
patchear bswc/mojito/hst depois, como usuário. Quem só quer o desktop usa
`prebuilt` ou `git`. `DESKTOP_SOURCE=cports` deixou de existir como opção de
instalação: o `cbuild` recusa rodar como root, e o wizard oferecia a opção para
depois morrer com o disco já escrito.

**Sem automount.** O `devmon` do Chimera não é automounter: é o monitor de
dispositivos do dinit por trás de `early-devmon`, e mascará-lo quebra
dependências de dispositivo. O thunar monta via gvfs ao clicar.

## 4. Como testar

```sh
make check                                             # sh -n, mksh -n, shellcheck
make smoke                                             # VM curta, só fase 1
make e2e                                               # duas fases
make e2e-sb                                            # duas fases + Secure Boot
/home/alucard/.hermes/cache/scratch/venv/bin/python tools/qemu-test.py \
    --answers examples/answers-desktop.txt --phase2 --name teste --keep
make site                                              # gen-packages + vitepress -> build/site
```

O harness cria a VM com vídeo `virtio` — **obrigatório**: com `vga`/bochs não há
`/dev/dri/renderD128` e o bswc morre com `Could not determine render node path`,
o que já foi confundido com bug de kmscon.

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

**`swc` exige render node.** Sem `/dev/dri/renderD128` não há fallback nesta
camada (o fallback *dumb* existe só no `neuwld`). Em QEMU: `<model type='virtio'/>`
com virglrenderer no host, ou passthrough de GPU.

**`swc-launch` resolve o VT sozinho.** Ele escolhe um VT livre, troca e toma o
DRM; por isso convive com o kmscon, que fica no tty1. O `kmscon-launch-gui` (OSC
`setBackground` → `kmscon_session_set_background`) só é necessário para
compositores que tomam o VT atual, como sway via libseat.

**Assinatura no `ukify` exige as chaves antes do build.** Argumento apontando para
arquivo gerado por outro passo tem que ser condicional — o `die` de um
`ukify`/`booster`/`apk` não diz qual arquivo faltou.

**A barra precisa de stdin.** O `mojito` imprime `setup done` e sai quando não
recebe dados; `bar.sh | mojito -p -f 'monospace 10'` é a invocação correta.

**`swaylock` não serve nesta stack.** 1.8 exige `ext-session-lock-v1` e 1.7 exige
`wlr-input-inhibitor` junto com layer-shell; o neuswc tem layer-shell, não os
outros dois. Daí o physlock, que tranca o VT e autentica por PAM.

## 6. Estrutura

```
chimera-install.sh          instalador (sh/mksh, wizard + answer file, duas fases)
tools/check.sh              sh -n / mksh -n / shellcheck, guardas de estilo
tools/qemu-test.py          harness de VM: instala, responde prompts, valida fim
Makefile                    check, smoke, e2e, e2e-sb, clean
cports/                     templates (bswc, neuswc, neuwld, neuipc, mojito,
                            wawa, hst, pfetch, wallust) para cbuild
extras/                     bar (mojito), rofi (tema + emoji), screenshots
                            (chum/swcsnap) e wallust; ~/bin/audio é gerado
                            pelo instalador, não fica aqui
examples/answers-*.txt      answer files de exemplo (rastreados no git)
local-test/                 answer files e scripts das minhas rodadas; ignorado
                            pelo .gitignore, não vai para o repositório
docs/img/                   capturas usadas na documentação
docs/REVIEW.md              revisão de qualidade do instalador
site/*.md                   páginas do site (VitePress)
site/.vitepress/            config + tema gruvbox-material (claro e escuro)
tools/gen-packages.py       gera site/packages.md a partir dos templates
package.json                vitepress; `npm run build` -> build/site
.github/workflows/pages.yml site + repositório apk publicados juntos
```
