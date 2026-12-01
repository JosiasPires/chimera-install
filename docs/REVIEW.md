# Revisão do projeto — 01/12/2026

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
