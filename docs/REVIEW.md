# Revisão do projeto — 02/12/2026

> **Nota (stack trocada).** Esta é uma revisão **datada de 02/12/2026**, quando o
> desktop era `bswc` + `mojito` + `wawa`. Ela descreve os bugs daquele momento e
> por que a stack foi trocada depois; o que o instalador faz hoje está em
> `README.md` e em `site/`. Os itens sobre boot, criptografia, empacotamento e CI
> continuam válidos e são o motivo de o arquivo ficar no repositório.

Revisão em quatro frentes (boot/criptografia, stack Wayland, empacotamento/CI,
shell e documentação), cada afirmação conferida contra a fonte primária do
projeto upstream — código do `bswc`, `neuwld`, `kmscon`, `sbctl`, `ukify`,
`booster`, `cbuild`, índice apk do Chimera. Nada aqui é "de memória": quando a
verificação não foi possível, está escrito que não foi.

A revisão de 01/12 vem depois, como histórico; esta é a que vale.

---

## 1. Corrigido nesta rodada (com evidência)

### 1.1 O instalador interativo morria no primeiro menu

`menu()` montava os itens numa string (`_items="$_items tag label"`) e a expandia
**sem aspas**:

```sh
MENU_RESULT=$(dialog ... 22 78 12 $_items ...)
```

Todo rótulo tem espaço e vírgula, então o shell quebrava cada rótulo em vários
argumentos — medido: 21 argumentos para 3 itens. `dialog` responde
`Expected 2 arguments, found extra N` e o `die "aborted by user"` encerrava o
install. **Nenhum teste do repositório pegava isso**, porque todos usam
`-a answers.txt`, que retorna do wizard antes de qualquer prompt.

Agora os pares são remontados com `set -- "$tag" "$label"` dentro de um
`while read`: verificado com um `dialog` falso, 17 argumentos exatos para
3 itens, rótulos inteiros.

### 1.2 `ask` chamado com os argumentos trocados

```sh
ask "Default editor" "$EDITOR_BIN"     # assinatura: ask <var> <pergunta> [default]
EDITOR_BIN=$ASK_RESULT                 # $ASK_RESULT não existe -> set -u aborta
```

Agora `ask EDITOR_BIN "Default editor" "$EDITOR_BIN"`.

### 1.3 `have_dialog()` era sempre verdadeiro

`tty` imprime `not a tty` no **stdout**, então `[ "$(tty)" != "" ]` era sempre
verdadeiro: o caminho de prompt simples (sem dialog) era código morto e todo
install sem TTY tentava abrir o dialog. Trocado por `[ -t 0 ] || [ -t 2 ]`.

### 1.4 GRUB sem FDE gerava entrada que não sobe

`GRUB_CMDLINE_LINUX` era literal `root=/dev/mapper/cryptroot`, mesmo com
`FDE=no`, enquanto `kernel_cmdline()` já calculava `root=UUID=…`. Era a linha
"matriz #5 (sem FDE)" que o TODO registra como nunca rodada. Agora usa
`$(kernel_cmdline)`.

### 1.5 Ordem de instalação quebrava os extras

`install_extras` rodava **antes** de `install_wayland_stack`, mas compila
`mojito`, `chum`, `hst` e `swiv` do fonte contra `wld.pc`/`swc.pc` e
os headers de protocolo que a stack instala. Resultado: todos falhavam no
`warn`. Reordenado (stack primeiro, extras depois).

### 1.6 Atalhos mortos

- rofi emoji: `spawn rofi -modi "emoji:…" -show drun` — `spawn` é `execvp`, não
  shell; as aspas iam literais no argumento. Removidas.
- powermenu: `spawn ~/.local/bin/powermenu` — `~` nunca é expandido por
  `execvp`. Passou a usar o caminho absoluto.
- `foot --server` subia **antes** de o compositor criar o socket, então
  `super+t` (footclient) não tinha servidor. Movido para depois do laço de
  espera do `wayland-0`.

### 1.7 microcode instalado depois do initramfs

`setup_microcode` rodava depois de `build_initramfs_tools`/`build_booster`, e
nenhum hook do Chimera regenera a imagem ao instalar `ucode-*`. O primeiro boot
ficava sem microcode. Movido para antes do bloco de initramfs.

### 1.8 `wallust.toml` era TOML inválido

O arquivo gerado tinha as duas coisas:

```toml
templates = "~/.config/wallust/templates"   # chave duplicada…
[templates]                                  # …com a tabela de mesmo nome
```

O `wallust.toml` de exemplo do 3.4.0 (dentro do próprio tarball) só tem a tabela
`[templates]`, e `template` é um caminho **relativo a `~/.config/wallust/`** — os
arquivos ficam em `templates/`, então as entradas passaram a ser
`template = "templates/foot.ini"` etc.

### 1.9 `DRM_DRIVER` era decorativo

A opção aparecia no wizard e no `summary()`, mas o build do `neuwld` tinha
`-Ddrivers=auto` fixo na linha seguinte. Agora usa `$_meson_args`.

**Nota 29/12/2026**: com o `neuwld` pré-compilado, a opção deixou de existir de
vez. Só há um pacote e o backend `gbm` atende qualquer GPU, então a pergunta
saiu do wizard, `DRM_DRIVER` virou chave aposentada (avisa e ignora, para não
quebrar arquivo de respostas antigo) e a frase dos docs que dizia que ela
"escolhia o backend via `WLD_DRM_DRIVER`" foi corrigida. Registrar por que não
basta religar: `WLD_DRM_DRIVER=amdgpu` não casa com nome nenhum da tabela do
`neuwld` e sobra só o `dumb` (software). **Atualização 31/12/2026:** o fork
`JosiasPires` agora inclui `amdgpu` na tabela, na ordem `gbm`, `amdgpu`,
`intel`, `nouveau`, `dumb`; `WLD_DRM_DRIVER=amdgpu` e `CHARAWC_DRIVER=amdgpu`
selecionam o backend SDMA 4.x.

### 1.10 `hst` clonado de um repositório que não existe

`https://git.sr.ht/~shrub900/hst` → o repo é `~dlm/hst` (é o que o template
cports já usava).

### 1.11 luciole abortava a instalação

`luciole` não está publicado no overlay prebuilt, e estava na lista principal
do `apk add` — qualquer falha ali é `die`, depois do disco apagado. Saiu da
lista: virou `install_luciole_prebuilt`, que instala quando existe e só
`warn` quando não.

### 1.12 Templates cports não passavam no lint

`./cbuild lint` (o mesmo que o CI roda) falhava em 4 de 10. Corrigidos; **os 10
passam** hoje:

| template | erro |
| --- | --- |
| `bswc` | `build_style = "custom"` **não existe** (`ModuleNotFoundError`), linha em branco no bloco inicial, `makedepends` fora de ordem |
| `neuswc` | `pkgdesc` com "(swc fork)", `makedepends` fora de ordem, `udev-libs` no lugar de `udev-devel` |
| `neuwld` | `pkgdesc` com "(swc dependency)", linha em branco |
| `neuipc`, `wallust` | linha em branco no bloco inicial |
| `wallust` | `options = ["!check"]` sem comentário justificando |

### 1.13 `wallust` cports: hash placeholder e versão errada

`sha256` era 64 zeros e o `source` apontava para um commit cujo `Cargo.toml` diz
`4.1.0-alpha`, com `pkgver = "3.4.0"`. Repinado na tag `3.4.0`
(`sha256 d7d91977…`, conferido baixando o tarball).

### 1.14 CI não produzia pacote nenhum

Três bloqueadores independentes, cada um reproduzido:

1. `./cbuild bootstrap` sem `./cbuild keygen` antes → `runner.py` sai com
   "no signing key set".
2. `apk index` é o applet do apk v2: nos pacotes v3 responde
   `file format not supported` e ainda recusa os não assinados. O applet é
   `apk mkndx` (testado: "Index has 10 packages"); a checagem `tar -tzf` também
   estava errada, porque o índice é o formato ADB, não gzip — passou a usar
   `apk adbdump`.
3. `if: secrets.APK_SIGN_KEY != ''` nunca funciona: secrets não existem em
   `if:`. O segredo passou a chegar por `env` e o teste é feito no shell.

Também: filtro de `paths` apontava para `tools/gen-packages.py` (não existe) e Node 20
está EOL.

---

## 1.15 O bug que comia a última letra (`${line%\r}`)

O parser do arquivo de respostas fazia `line=${line%\r}`. Em shell POSIX o
`\r` é o escape de `r`, então o comando remove um **"r" final** — não um CR.
`INITRAMFS=booster` virava `booste`, a comparação `[ "$INITRAMFS" = booster ]`
falhava, o instalador caía no ramo do initramfs-tools e a UKI saía com 79 MB em
vez de 25 MB. Era exatamente o `boot: … initramfs: booste` que o resumo imprimia.

Reproduzido isolando a função com `sh` e `mksh`:

```
antes:  INITRAMFS=[booste]
depois: INITRAMFS=[booster]
```

Qualquer valor terminado em "r" era afetado. Trocado por
`line=$(printf '%s' "$line" | tr -d '\r')`.

## 1.16 `sbctl_ensure_keys` nunca era chamada

A reordenação da rodada anterior levou junto a chamada: a função existia e
ninguém a invocava. O log da instalação mostra a consequência exata —
`open /var/lib/sbctl/keys/db/db.key: no such file or directory` em cada
`sbctl sign`, com o install seguindo até o fim e produzindo UKIs **sem
assinatura**. Chamada restaurada antes de `install_bootloader`.

## 1.17 A UKI de resgate (e a de fallback) não era assinada

`install_efistub` e `install_uki` assinavam só a imagem primária e a cópia
removível. Com Secure Boot, o caminho de recuperação que o instalador promete é
justamente o que o firmware recusa. As duas passaram a ser assinadas.

Medido no ESP depois da instalação (tabela de certificado do PE):

```
chimera.efi          25 MiB  cert=2104 -> ASSINADO
chimera-rescue.efi   75 MiB  cert=2104 -> ASSINADO
```

## 1.18 `sbctl sign -s` em arquivo já assinado não grava o banco

`sbctl` retorna `ErrAlreadySigned` **antes** de escrever a base, então assinar o
nome temporário e depois "registrar" o final não registrava nada: `list-files`
ficava apontando para um caminho que deixou de existir. Agora o rename acontece
primeiro (é atômico, o caminho de boot nunca vê arquivo parcial) e a assinatura
com `-s` é feita no caminho final.

## 1.19 `ble.sh` falhava sempre: Chimera não tem `make`

O log traz `make: not found` e o `warn` de instalação do ble.sh. Passou a usar
`gmake`.

---

## 2. Aberto, com a severidade e o teste que fecha


### Alto

- **Nada em aberto no caminho Secure Boot.** As três suspeitas da rodada
  anterior foram fechadas e verificadas dentro do sistema instalado:

  ```
  Setup Mode:   ✓ Disabled
  Secure Boot:  ✓ Enabled
  Vendor Keys:  microsoft
  /boot/EFI/Linux/chimera.efi        Signed: ✓ Signed
  /boot/EFI/Linux/chimera-rescue.efi Signed: ✓ Signed
  ✓ /boot/EFI/Linux/chimera-rescue.efi is signed
  ✓ /boot/EFI/Linux/chimera.efi is signed
  ✓ /boot/EFI/BOOT/BOOTX64.EFI is signed
  ```

  e o firmware realmente carrega a imagem assinada:

  ```
  BdsDxe: starting Boot0005 "Chimera Linux" from HD(1,GPT,…)/\EFI\Linux\chimera.efi
  Enter passphrase for cryptroot:
     Unlocking...
  ```

  `list-files` mostra as **duas** UKIs, o que prova o conserto do `sbctl sign -s`
  sobre arquivo já assinado (antes o banco ficava vazio/apontando para o
  temporário).

- **Uma UKI que "trava no splash" no libvirt pode ter bootado.** O sintoma que
  passei três instalações perseguindo era de medição, não de boot: com
  `<video><model type='virtio'/></video>` o framebuffer continua mostrando o logo
  do TianoCore (não há KMS inicial), e o booster imprime o pedido de passphrase
  **uma vez** no serial — anexar o `virsh console` depois mostra tela vazia. O
  mesmo ESP boota em qualquer combinação testada fora do libvirt (secboot,
  secboot+SMM, secboot+SMM+virtio-gpu), com `booster:` no serial em todas.

### Corrigido: kernel e initrd crus no ESP

`✗ /boot/vmlinuz-<kver> is not signed` no `sbctl verify` era sintoma de uma
duplicata inútil: com EFISTUB+UKI nada boota `/boot/vmlinuz-*`, e o arquivo é
kernel em claro numa partição sem criptografia. O instalador passou a:

* construir a UKI a partir de `/usr/lib/modules/<kver>/boot/vmlinuz-<kver>`
  (dentro da raiz criptografada — o `base-kernel` mantém essa cópia e rsynca
  para `/boot`, então ela sempre existe), e
* remover `/boot/vmlinuz-<kver>` depois que a imagem assinada está no lugar, e
  também `/boot/initrd.img-<kver>` quando `BOOT_FALLBACK=no`.

O hook de kernel faz o mesmo a cada atualização, e o caminho do systemd-boot se
cura sozinho: se `/boot/vmlinuz-<kver>` faltar, ele é restaurado do módulo antes
de gerar a entrada.

### Médio

- `KEYMAP` é texto livre e o booster roda `loadkeys -b` no build com erro fatal:
  um nome inválido mata o install depois do disco apagado.
- `chown` com caminho do **host** dentro de `tchroot` (falha silenciosa).
- LUKS keyfile e `$TARGET.layout` ficam para trás se o usuário aborta.
- `chum` precisa de `libxcb-devel`/`xcb-util-wm-devel` (herdados do Makefile do
  swc) que o instalador não instala.
- `mojito` não linka contra a libwld estática (`Requires.private`).
- `WALLPAPER=yes` sem `wawa` = desktop preto, sem aviso.
- Screenshots saem em PPM renomeado.
- `neuwld` não declara `fontconfig-devel`/`freetype-devel`.
- Dois conjuntos de templates no projeto: o CI copia ambos e compila o plano —
  o que não tem `-devel`, nem `bard`, nem os patches.

### Baixo / documentação

`README` e `site/` ainda descrevem: `grub` como bootloader padrão, `mksh` como
shell de login, perfil `minimal`, `booster-linux.img` (o código usa
`booster-<kver>.img`), `bootctl` no caminho efistub, `dinit oneshot
kernel-refresh` (é `/etc/kernel.d/60-uki`), `bmake DERIVE=1`, `samurai` (não
existe; é `ninja`), `-Ddriver=` (o certo é `-Ddrivers=`), "9 templates" (são 10),
`~/.cache/cports/packages` (o output é `packages/<repo>/<arch>/`), e
`docs/notes.md` ainda diz que `dinitctl enable` não funciona offline.

---

## 3. Verificado e correto (não "consertar" depois)

- `crypttab` com `x-initrd.attach` + `root=/dev/mapper/<name>` (booster).
- argon2id: o booster implementa por conta própria e o `cryptsetup` do Chimera
  tem argon2 embutido.
- `ukify --microcode` e `--uname` existem na versão que o Chimera empacota;
  ordem microcode → initrd está certa.
- `sbctl`: `enroll-keys` exige setup mode, `--microsoft` não toca `dbx`, e
  `efibootmgr -c` insere no topo.
- `run-kernel-d` executa `50-initramfs.sh` antes do `60-uki`.
- Sintaxe e ações dos `bind` do bswc; lista de `set`; morte sem config;
  `DERIVE=1`/`PKGS_X11=`; `-Dxwayland=disabled`.
- neuswc: layer-shell **v5**, sem `wlr-input-inhibitor`, sem
  `ext-session-lock-v1`, sem `wlr-screencopy` (por isso `grim` falha e
  `swcsnap` é o caminho).
- kmscon: `--seats` não existe, `--libseat` existe e o default é `false`
  (o `[on]` no help é texto velho); `tty0` é alias do VT atual.
- physlock: `HAVE_SYSTEMD=0 HAVE_ELOGIND=1`, PAM em `/usr/lib/pam.d`.
- chaves do `mako`; `wawa stretch`; flags do `mojito`; `swcsnap image *.ppm`.
- `portals.conf` do luciole e o `.portal` `FileChooser`.
- Base path do Pages (`DOCS_BASE=/<repo>/`) — validado com build real.
- `sh -n` e `mksh -n` passam; sem `local`, sem `sed -i`, todos os `read -r`;
  heredocs citados onde precisa.
- XML do domínio qemu valida; `make check`, `gen-packages.py` e o build do site
  estão corretos.

---

## 4. Não verificável nesta rede

`git.sr.ht` responde 418 (go-away, anti-scraping): não foi possível baixar
`neuswc`, `neuwld`, `hst`, `mojito` nem conferir os `sha256` deles. Também não
deu para confirmar se o commit pinado em `neuwld`
(`b619fb04`) é do branch `main` (com `meson.build`) ou do `amdgpu` (só
`Makefile`) — se for o segundo, o `build_style = "meson"` está errado e o
pacote não compila. Isso precisa de uma rede sem bloqueio.

Da mesma forma, os números de tempo/tamanho do projeto (8,5 s de boot, 12 MB do
booster, 25 MB da UKI) não foram medidos nesta rodada; só a soma do microcode
(305.152 B dentro da UKI) é conferível, e confere.

---

# Revisão de 01/12/2026 (histórico)

Revisão de código, teste ponta a ponta e pesquisa externa. Este arquivo registra
achados **reais** (com evidência), não opiniões.

## Achados corrigidos nesta rodada

### 1. `devmon` não é automounter (corrigido)

O código mascarava `/etc/dinit.d/devmon` e a documentação dizia que era "o
automounter do udevil". Medido no sistema instalado:

```
$ cat /proc/$(pgrep devmon)/cmdline
/usr/lib/dinit.d/early/helpers/devmon 4
$ cat /usr/lib/dinit.d/early-devmon
# device monitor; it facilitates device dependencies
type = process
command = /usr/lib/dinit.d/early/scripts/devmon.sh 4
```

É o **monitor de dispositivos do dinit**, do boot inicial, e mascarar isso
quebraria serviços que esperam dispositivo. Além disso o alvo do masking
(`/etc/dinit.d/devmon`) não existe, então o código era um no-op silencioso.
Não existe automounter nesta stack: o thunar monta via gvfs ao clicar, ou se
monta na mão. Código e docs corrigidos.

### 2. `powermenu` e `selectscreenshot.sh` vinham de URL inexistente (corrigido)

```sh
have curl && curl -fsSL --max-time 20 -o ... "$EXTRAS_URL/scripts/powermenu" 2>/dev/null &&
    chmod 755 ...
```

`EXTRAS_URL` aponta para `raw.githubusercontent.com/alucard/chimera-install`,
que não existe. O `curl` falhava, o `&&` curto-circuitava e o script ficava
**silenciosamente ausente** do sistema instalado — apesar dos arquivos estarem em
`extras/scripts/` no repositório. Agora existe `extra_file()`, que usa a cópia
local primeiro e só cai na URL depois, com `warn` quando nenhuma das duas serve.

### 3. Answer files com CRLF (corrigido)

`line=${line%$'\r'}` — um arquivo editado no Windows deixava `\r` no fim de
`FDE_PASS`, e a senha digitada nunca batia.

### 4. Ajuda final não falava do kmscon (corrigido)

Com `KMSCON=yes` o desktop é iniciado por `~/start-gui.sh`; a mensagem final
mandava rodar `~/start-bswc.sh`.

## Verificado e está correto (sem mudança)

- **`eval` no `load_answers`** — testado com `pa$$word`, crase, `$(...)` e
  apóstrofo: o valor é expandido **uma única vez** na atribuição, sem re-scan,
  então não há execução de comando nem corrupção de senha.
- **`openssl passwd -6 -stdin`** existe no Chimera e produz o hash correto
  (`$6$abc$3KzUJ...`) — a senha não passa mais por `argv`.
- **`fstab` da ESP** usa `umask=0077,shortname=winnt`, que é o correto.
- **`crypttab`** usa `x-initrd.attach` (booster) **e** `initramfs`
  (cryptsetup-scripts), documentado no próprio script.
- **`/run` no chroot** é tmpfs privada, não `--rbind` do `/run` do live.
- **`booster` com `apk-dist`**: o `cleanup` restaura a árvore em qualquer saída.

## Observações que ficaram como estão (com justificativa)

- **`luks,discard` no crypttab**: TRIM em cada liberação de bloco vaza padrão de
  uso e custa desempenho; o "correto" moderno é `fstrim` periódico. O Chimera
  não tem serviço de timer para isso (`fstrim` existe em `/usr/bin` mas não há
  unit no dinit), então `discard` é o que funciona de fábrica. Fica documentado;
  quem quiser trocar remove `discard` e agenda `fstrim` por fora.
- **`extras/` duplica heredocs**: `bar.sh`, `dunstrc`, `theme.rasi`,
  `config.rasi` e `colors.rasi` existem em `extras/` **e** embutidos no
  instalador. O instalador usa as versões embutidas; `extras/` só serve de
  referência hoje. Divergência é possível — vale um teste que compare os dois
  (ver "pendências").
- **`eval "$1=$REPLY"` no `ask()`**: todos os chamadores passam literais, então
  é seguro hoje; se algum dia passar valor de usuário, vira execução de código.

## Pesquisa externa (4 frentes em paralelo)

Resultados aplicados e não aplicados estão em `docs/TODO.md`, seção "Pesquisa
externa (01/12/2026)". Resumo do que mudou por causa dela:

| Achado | Ação |
| --- | --- |
| `depends-on = login.target` inverte a camada no dinit | virou `depends-on = local.target` + `before = login.target` nos 3 serviços |
| `ln -sf /dev/null` não é mask (dinit não tem mask) | descrição sombreada por `type = internal` explícito |
| symlink manual em `boot.d` não valida nada | `dinitctl --offline enable` |
| `ukify` escrevia direto no caminho de boot | build em `.new` → `sbctl sign -s` → `verify --json` → `mv`, com `.prev` |
| hook `50-booster` rodava antes do `50-initramfs.sh` | renomeado para `60-uki` |
| swaylock 1.7 precisa de `wlr-input-inhibitor` (ausente) | `physlock` (lock em nível de VT, via PAM) |
| `sbctl enroll-keys -m` não instala dbx | documentado como aviso, não automatizado |
| neuswc **tem** layer-shell v5 | corrigido no TODO |

## Bug introduzido durante a revisão (e a defesa contra ele)

Ao trocar o screenlock, um fatiamento errado duplicou todo o final do arquivo —
o que fazia `main "$@"` ser chamado **duas vezes** (duas instalações seguidas).
O `tools/check.sh` agora afirma que a chamada de `main` aparece exatamente uma
vez. Também vale registrar que a checagem de função duplicada é inútil aqui:
`die`, `msg` e `sed_inplace` são legitimamente redefinidos dentro do heredoc do
script de fase 2.

## Dois bugs que só o teste de ponta a ponta pegou (01/12/2026)

O run `chimera-final` terminou a fase 1 e a fase 2 "passou" — mas o sistema
continuava bootando pelo **initramfs-tools**. Investigando:

### 1. `sbctl sign` só assina arquivos com extensão `.efi`

A UKI atômica era gerada como `.chimera.efi.new`, e o `sbctl` recusava:

```
/boot/EFI/Linux/.chimera.efi.new: open ...: no such file or directory
```

O `ukify` gravava o arquivo (verificado à mão: `Wrote unsigned .t.new`, rc=0),
mas o `sbctl sign -s` falhava e o `return 1` abortava antes do `mv` — a UKI
antiga ficava no lugar e ninguém percebia. Corrigido: o temporário agora é
`chimera.tmp.efi` (mantém o sufixo), é assinado **sem `-s`** (registrar um nome
temporário deixava o `sbctl list-files` reclamando de arquivo inexistente
depois do `mv`) e o caminho final é registrado com `-s` após a movimentação.

### 2. O helper de refresh não escondia o `apk-dist`

`booster build` indexa `/usr/lib/modules/<kver>` inteiro; o `apk-dist` mantém uma
cópia pristine dos módulos, e os nomes duplicados fazem o build falhar:

```
key snd_usb_audio maps to multiple values (apk-dist/kernel/... , kernel/...)
modules.dep: unable to resolve module name for kernel/arch/x86/events/amd/power.ko.zst
```

O instalador já movia o diretório de lado em `build_booster`, mas o hook
`chimera-kernel-refresh` não fazia o mesmo — então, na fase 2, o booster falhava
e a UKI nunca era regenerada. O hook ganhou o mesmo tratamento (mover, buildar,
restaurar).

Depois das duas correções, na mesma VM:

```
booster  -> /boot/initrd.img-7.3.7-0-generic = 12,2 MB (era 65 MB do initramfs-tools)
UKI      -> /boot/EFI/Linux/chimera.efi = 25 MB (era 79 MB), ✓ signed
boot     -> BdsDxe: starting Boot0004 ... chimera.efi  (booster pedindo a passphrase)
```

### 3. O harness mentia no código de saída

`phase 2` imprimia "finished" e retornava 0 mesmo quando o script morria em
`==>[x]`. Agora ele só retorna 0 quando encontra a linha final `Reboot:` no log.

# Revisão de 31/12/2026 — correções aplicadas

Revisão de ponta a ponta (5 subagentes read-only sobre instalador, site, docs,
ferramentas e CI) e o que foi corrigido nesta rodada. Commits no `main`:
`79d4e7c` (CI/check.sh), `de6cb30` (instalador), `595ca87` (cports/repo),
`c7edfec` (README) e o desta documentação. Nada disto mexeu nos pinos de
upstream: `neuswc` subiu
de pkgrel (12) pelos `depends` do `-devel` e pelo hunk novo do patch 0001,
`neuwld` r1 pelo `-devel`.

## Instalador

- `validate_config()` no `summary()`: normaliza booleanos (`FDE=Yes`), exige
  `ZRAM_FRAC` inteiro 1..64, valida enums e combinações (`SECUREBOOT=yes` só em
  `uki|efistub`; `TWO_PHASE=yes` só em `efistub+booster+USER_NAME`), exige
  `FDE_PASS` com `FDE=yes`.
- `-c` lia o answer file depois do `check_target` (DISK vazio → no-op) e o mapa
  do check não conhecia `systemd-boot`.
- `enable_service` criava symlink absoluto para `$TARGET/...`, que não resolve
  dentro do sistema instalado; agora é relativo.
- wallust: rofi (`colors.rasi`) e mako (`colors`) ganharam fallback estático;
  antes um wallust que falhasse deixava `@import "colors"` / `include=`
  apontando para arquivo inexistente (erro de parse no rofi, mako sem config).
- `mako/config` tinha cores estáticas **depois** do `include=`, anulando o
  wallust; ficaram só geometria/timeouts.
- `mod+period` chamava `rofi -modi emoji:~/...` (o `~` não expande no
  `g_shell_parse_argv`); agora chama o wrapper por caminho absoluto.
- `BROWSER=librewolf` prometia `super+f`, que é `maximize`; ganhou `mod+b`.
- Lock: texto/comentário diziam `super+l` (que é `focus_right`) e atribuíam o
  protocolo ao charawc; é `super+Escape` e `ext-session-lock-v1` do `libswc`.
- `cleanup()` não removia o keyfile LUKS (`mktemp /run/...`).
- `setup_serial_getty()` separado: `GRUB_SERIAL=yes` funcionava só com
  autologin ligado.
- `build_booster`: `ensure_fallback_initrd` era chamado depois de escolher o
  nome da imagem; com `BOOT_FALLBACK=no` a entrada apontava para imagem que não
  existe.
- wallpaper: `WALLPAPER_URL_2` era um JPEG com extensão `.png` (libspng do
  charawc recusa); agora é `site/public/wallpapers/brejo.png` (nosso) e o magic
  é conferido depois do download.

## Empacotamento

- `neuswc-devel` e `neuwld-devel` não declaravam `depends` (o `libswc.so` /
  `libwld.so` sem SONAME versão fica no pacote principal) → dependem de
  `self.with_pkgver`.
- Patch `0001` de `neuswc`: o pin já herda `stack_layer`/`always_top` em
  `restore_view_children`, então o `OVERLAY` posto em `attach` se perdia a
  cada `raise`/`set_stack_layer`; hunk novo preserva o layer das filhas.
- `wallust` declara `archs = ["x86_64"]`.
- URL do repositório: `extra.list`, a dica do `apk-index.py` e o site
  publicavam `v3 .../apk/extra/x86_64`; o apk anexa `/<arch>` e `v3` pede
  `Packages.adb`, que não existe (o repo publica `APKINDEX.tar.gz`). Agora é o
  mesmo endereço sem `v3` e sem `/x86_64` que o instalador grava.

## CI

- `APK_SIGN_KEY` era ecoada (40 primeiros caracteres) no log; silenciado, com
  `umask 077`, e fora de `pull_request`.
- Reuse: quando um download falhava, o `rm -f *.apk` apagava os já baixados mas
  eles já estavam em `reused.txt`; o deploy podia subir sem pacote. Cada pacote
  vai a staging e o fim confere o que foi reutilizado.
- `deploy` sem `continue-on-error` no download do artefato e recusa publicar
  sem `APKINDEX`/chave.
- Permissões mínimas por job, `persist-credentials: false`, `concurrency`.
- `check.yml`: instala `mksh`, shellcheck em `extras/scripts/*`.
- `check.sh`: gate de bashismo reescrito e aplicado a todos os scripts.

## Site e documentação

- `site/install.md`: sem partição de swap (não existe pergunta), FDE como
  passo 5, ESP 1 GiB (512 MiB com GRUB), `/boot` separado só em GRUB+FDE, sem
  pergunta de DRM, chaves aposentadas atualizadas, disco 4 GiB.
- `site/index.md`: `ROOT_PASS` no exemplo; o UKI fica **fora** do LUKS (o texto
  dizia que nada decidindo o boot estava fora); teto do `ble.sh`/`TWO_PHASE`.
- `site/_packages.template.md` (gerado para `site/packages.md`): dois patches,
  `./cbuild index`, `CPORTS_REF` pinado, `vendor/` e `/apk/sources/`, build
  manual com `categories = main user extra` e `relink-subpkgs`, origem das
  fontes (mirrors).
- `site/.vitepress/config.mts`: `srcExclude: ["_packages.template.md"]`.
- `README.md`: luciole 1.0.0, árvore `extras/scripts`, `APK_CACHE_FORMAT`,
  "every push" com os paths reais, linhas de verificação do lock/luciole/repo.
- `cports/README.md`: upstream aponta para os mirrors.

## Atualização 31/12/2026 — release neuwld c631bc9

- `overview-solid-fills` (`c631bc9`) foi mergeado em `sdma-backend` (fast-forward,
  sem `overview-gpu-trace` nem `fence-wait-diag`). O `neuwld` publicado sobe a
  `pkgrel 3`, com `neuswc` ainda em `e323a30`.
- Preenchimentos de largura parcial copiam blocos de um tile sólido 256x256
  mantido num cache LRU de 16 entradas (4 MiB; `WLD_AMDGPU_SOLID_TILE=128|256|512`
  escolhe a borda para medição). Eviction faz flush/wait antes de reutilizar o
  tile; 24 cores contra pixman: 8 evictions, 0 diferenças.
- Overview com o tile 512: 60,1 fps com 1 janela, 60,1 com 2 e 50,4–57,6 (~52)
  com 6; screenshots pixel-idênticos ao baseline. A afirmação anterior de que o
  caso de 6 cartões ficava em 30 fps por espera de IB slots está superada pelo
  fill por tile; o branch `fence-wait-diag` não foi mergeado.
- `mpv --vo=gpu --hwdec=vaapi` em H.264 1080p: VA-API ativo, 0 frames perdidos,
  ~8,5% de CPU do mpv contra ~43,1% com `--hwdec=no`; sem `LD_PRELOAD` na main
  publicada do `neuswc` (`e323a30`, inclui `182da42`). `dmabuf-wayland` continua
  limitado a modifiers lineares e não foi implementado.
