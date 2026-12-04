# Popups do `xdg-shell` não aparecem (`charawc` / `neuswc`)

Estado: **corrigido** no `neuswc` (patch `0001-child-views-above-parent.patch`,
`pkgrel 10`), e o crash do Luciole que apareceu no caminho também
(`0002-popup-parent-without-grab.patch`). O texto abaixo é o registro da
investigação, na ordem em que ela aconteceu — inclusive as hipóteses que caíram.

## Correção importante: o menu é subsurface, não popup

A primeira leitura deste documento tratava o menu como `xdg_popup`. **Está
errado.** Rodando o LibreWolf com `WAYLAND_DEBUG=1` e clicando com o botão
direito, a contagem no log do cliente é:

```
get_popup: 0
get_subsurface: 2
```

Ou seja: o LibreWolf desenha o menu de contexto como **subsurface da própria
janela**, e não cria `xdg_popup` nenhum. Todo o caminho de `xdg_shell.c` que
este documento investigou nunca é exercitado por esse menu — o que explica por
que nenhuma instrumentação de popup disparava.

O que continua valendo do material abaixo: o `configure` do popup (que veio de
outra janela/aplicativo), a prova de que nada é pintado na tela, e a técnica de
comparação de pixels.

## Sintoma relatado

- LibreWolf: o menu de clique direito "fica debaixo da janela".
- Luciole: o app fecha ao abrir certos menus (esse é outro problema, do próprio
  aplicativo — ver o fim).

## Como foi reproduzido

VM do `tools/qemu-test.py` instalada com `SSHD=yes`, `FILEMANAGER=luciole`,
`BROWSER=librewolf`. Depois de entrar por SSH:

```sh
export XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0
WAYLAND_DEBUG=1 librewolf about:blank >/tmp/lwdbg.log 2>&1 &
# clique direito via VNC na janela do browser
charactl list_windows      # continua com 2 janelas: foot e librewolf
```

## Evidência

1. **~~É um `xdg_popup`, não um toplevel.~~ Errado — ver a correção no topo.**
   O que o `WAYLAND_DEBUG` mostrou depois: `get_popup` = 0 e
   `get_subsurface` = 2. O menu é desenhado pelo próprio cliente numa
   subsurface; a superfície `#50`, que é pai das duas, é a janela
   (`xdg_surface#53.get_toplevel` = 1, `set_window_geometry(20,20,560,750)`).
   Ou seja: não é o tiling transformando o menu numa janela.

2. **O compositor configura o popup com coordenadas plausíveis.**

   ```
   xdg_positioner#73.set_size(296, 215)
   xdg_positioner#73.set_anchor_rect(290, 460, 1, 1)
   xdg_positioner#73.set_offset(-2, -2)
   xdg_positioner#73.set_anchor(8)      # bottom_right
   xdg_positioner#73.set_gravity(8)     # bottom_right
   xdg_positioner#73.set_constraint_adjustment(63)
   ———
   xdg_popup#46.configure(-8, 459, 296, 215)     # clique no meio da janela: flip para a esquerda
   xdg_popup#81.configure(9, 259, 296, 231)      # clique perto da borda esquerda: sem flip
   ```

   O `x = -8` do primeiro caso sai da matemática correta do positioner
   (`anchor_x + 1 - 2 - width`), e explica por que o menu "vaza" para a esquerda
   da janela quando a tela não tem espaço à direita. Não é erro de cálculo.

3. **O cliente desenha.** O log do LibreWolf mostra o buffer indo para a
   superfície do popup e o commit:

   ```
   -> wl_surface#51.attach(wl_buffer#80, 0, 0)
   -> wl_surface#51.commit()
   ```

4. **Nada aparece na tela.** Comparação pixel a pixel da tela com o menu fechado
   e aberto (mesma sessão, mesmas janelas):

   ```
   colunas com mudança: 10, 697, 708  (bordas das janelas, ring de foco)
   nenhuma região com tamanho de menu
   ```

   Nada em 296×231, nada de 8 px na borda, nada fora da tela. Trocar de workspace
   e voltar (repaint completo) também não revela o popup — **não é dano perdido**.

## O que o código mostra

`libswc` mostra uma view quando o pai fica visível:

```c
/* compositor.c */
void compositor_view_set_parent(struct compositor_view *view, struct compositor_view *parent)
{
        ...
        if (parent->visible) compositor_view_show(view);
}
```

e o popup chama exatamente isso na colocação, **antes de ter buffer**
(`xdg_shell.c`, `xdg_popup_place`):

```c
popup->view->always_top = parent->always_top;
compositor_view_set_stack_layer(popup->view, parent->stack_layer, true);
view_move(...);
compositor_view_set_parent(popup->view, parent);
```

Em `view_show()` o buffer só é exigido de **subsurfaces**:

```c
subsurface = view->surface ? view->surface->subsurface : NULL;
if (subsurface) { if (!subsurface->added || !view->base.buffer) return; }
...
view->visible = true;
update_extents(view);        /* zero, ainda não há buffer */
update_view_screens(view);   /* máscara vazia */
```

E `xdg_shell.c` **nunca** chama `compositor_view_show`/`compositor_view_hide`
para um popup — os únicos `view_show` do tree estão em `subsurface.c`,
`layer_shell.c`, `text_input.c`, `drag.c`, `window.c` e `session_lock.c`.

Já descartado:

- **~~empilhamento~~** — esta linha dizia que empilhamento estava descartado
  porque "a falta de desenho é total, não parcial". Estava errada: era o
  empilhamento. Filhas entram acima do pai, mas abaixo de **qualquer** janela que
  esteja acima do pai, e é exatamente o comportamento parcial que se via;
- **toplevel azulejado** — `charactl list_windows` não muda;
- **dano perdido** — repaint completo não revela;
- **posição errada** — não há pixels do menu em nenhum lugar da tela.

Conclusão: a view do popup é criada, posicionada e configurada, o cliente manda
o buffer, e a view nunca entra no desenho. O caminho mais provável é a ordem em
`compositor_view_set_parent`/`view_show` acima: a view é marcada visível com
`extents` vazios e nada a reavalia quando o buffer chega.

## Instrumentação (o que o compositor reportou)

Foi construído um `neuswc` com `fprintf` em `commit()` e em
`surface_apply_pending()` (só para views com pai), instalado na VM de teste.
Resultado, lendo `~/.config/charawc/log/charawc.log` depois de um clique direito:

```
popupdbg: now visible view=0x...0580 screens=0x0 ext=0,0 0x0 buf=0
popupdbg: now visible view=0x...db00 screens=0x0 ext=0,0 0x0 buf=0
```

Duas views de popup ficam visíveis com **buffer nulo, extents vazios e máscara
de telas zero** — ou seja, nunca entram no desenho. Em paralelo, a view da
janela (decoração) aparece 205 vezes em `commit()` e 54 em `attach`, sempre com
buffer.

E, decisivo: as duas views de popup **nunca aparecem em `commit()`**. O cliente
commita a superfície do popup (o `WAYLAND_DEBUG` do LibreWolf mostra
`attach`+`commit`), mas o servidor não vê esse commit na view correspondente.

O que isso descarta: não é `drm_syncobj`, não é `shm_buffer_read`, não é
`logical_buffer` — as três portas de saída de `surface_apply_pending()` deixariam
um `popupdbg: dropped by ...` no log, e não há nenhum.

O que sobrou como suspeita: `surface->view` dessas superfícies não está
apontando para a view do popup no momento do commit (as duas condições que a
instrumentação testava). É o próximo ponto a olhar, e o caminho barato é logar
em `commit()` sem filtro, imprimindo `surface` e `surface->view`.

## Instrumentação do caminho de subsurface

Patch em `commit()`, no flush de filhos sincronizados e em
`subsurface_update_visibility()`, com um clique direito no LibreWolf:

```
popupdbg: ssv sub=0x…e7160 added=1 parentvis=1 buf=0x…81a20   (dezenas de vezes)
popupdbg: ssv sub=0x…e8120 added=1 parentvis=1 buf=0
```

O subsurface que carrega conteúdo fica `added=1`, `parent_view` visível e **com
buffer** — ou seja, `compositor_view_show()` é chamado. Os outros ficam com
`added=1` e `buf=0` (correto: ainda vazios).

Conclusão: a lógica de visibilidade de subsurface **não** está obviamente
quebrada. Se o menu não aparece com esse estado, o suspeito passa a ser o
caminho de desenho de views filhas (clip/posição/ordem), não a visibilidade.

Ressalva honesta: essa medição foi feita numa sessão em que o LibreWolf já
estava instável (diálogo de "closed unexpectedly"), então ela precisa ser
repetida numa instalação limpa antes de virar conclusão.

## Próximo passo, se for mexer

Patch em `libswc` (o template do `neuswc` em `cports/extra/neuswc/`, com os
patches em `patches/`), não em `charawc`:

1. em `view_show()`, exigir buffer também quando a view tem pai e não é janela
   (espelhando o caso da subsurface);
2. reavaliar a visibilidade quando o buffer chega — o lugar natural é o fim de
   `attach()` em `compositor.c`, ou um `popup_update_visibility()` chamado no
   commit da superfície, como `subsurface_update_visibility()` já faz.

Cada tentativa custa um build do `neuswc` (`cbuild pkg extra/neuswc`, ~2 min),
um `apk add --force-overwrite` na VM e um reboot para a sessão subir com a
biblioteca nova — e a verificação é a comparação de pixels descrita acima.

## O crash do Luciole é outra coisa

`settings.toml: cannot inspect base configuration` vem da camada de configuração
do próprio Luciole, e os menus que derrubam o app são popups `xdg-shell` dele (o
Luciole fala Wayland direto, sem GTK e sem Qt). Nesta leitura inicial eu achei
que o compositor não participava do crash; nas seções 3 e 4 abaixo está o que o
`WAYLAND_DEBUG` mostrou depois — o compositor participava sim, recusando um grab
fora de ordem.
O pacote já patcheia duas facilidades ausentes no libc++ do Chimera
(`cports/extra/luciole/files/libcxx_compat.h`); um crash ao abrir um `GtkDropDown`
precisa de backtrace do app antes de qualquer conclusão.

## Reprodução em VM limpa (instalação nova, sem instrumentação)

Feita numa instalação nova, com ponteiro injetado por `ydotool` (o clique do VNC
não chega à aplicação nesta VM — ver "Armadilhas" no fim).

- clique direito no meio da página: a janela **ganha foco** (o título na barra
  muda), e **nenhum pixel de menu aparece** em lugar nenhum da tela;
- `charactl list_windows` continua com 2 janelas: **não** há toplevel novo;
- `WAYLAND_DEBUG` no cliente: `get_popup` = 0 — **não** há `xdg_popup`;
- no instante do clique nascem **2 subsurfaces**, filhas da superfície `#50`,
  posicionadas em `(-200, -200)` e `(-198, -198)` — mas `#50` é a **própria
  janela do LibreWolf** (`xdg_surface#53.get_toplevel` = 1,
  `set_window_geometry(20, 20, 560, 750)`), então essas subsurfaces são
  auxiliares da janela, **não** o menu.

Resumo do estado no cliente: o LibreWolf **não cria superfície nenhuma** para o
menu de contexto neste ambiente — nem `xdg_popup` (`get_popup` = 0), nem
toplevel novo, nem desenho dentro do buffer da janela. O clique foca a janela e
morre ali. Portanto o menu **não pode ser reproduzido** com a injeção de input
disponível, e o que está provado abaixo é o comportamento do compositor, não a
causa do sintoma relatado.

## O que acontece quando a filha passa do pai (teste controlado)

Cliente mínimo escrito para isolar isso: um toplevel 600x400 branco com borda
azul e uma subsurface 200x100 vermelha com borda amarela, offset configurável.

| offset da filha | resultado na tela |
|---|---|
| `(100, 100)` (dentro do pai) | vermelho em `106,106`–`293,193` — exato |
| `(650, 40)` (fora do pai) | desenhada, mas **cortada em x=708** |

`x=708` é a borda da janela vizinha (o LibreWolf começa em 709). Ou seja: a
filha é desenhada **fora dos limites do pai**, sem clipping pelo pai — mas fica
**abaixo das janelas que estão acima do pai na ordem de empilhamento**.

Isso é o comportamento esperado do protocolo: uma subsurface é composta junto
com o pai e herda o lugar do pai na pilha. E é exatamente o sintoma relatado:
"o menu fica **debaixo da janela**". Uma aplicação que desenhe menu como
subsurface que ultrapassa o retângulo do pai vai ter o menu coberto pela janela
vizinha, sempre.

## Armadilhas de método (custaram vários ciclos)

- **Clique do VNC não chega à aplicação** nesta VM: `vncdo move/click` não
  produz efeito nenhum (teclado funciona). Solução: `ydotool` com daemon
  (`ydotoold`) iniciado por serviço dinit **antes** do compositor — o charawc
  não pega dispositivos de entrada em hotplug.
- **Sintaxe do `ydotool mousemove`**: é `mousemove -a -x N -y N` (flags), não
  posição solta depois de `-a`.
- **`pkill -f librewolf` via SSH mata a própria sessão** (o padrão aparece na
  linha de comando do ssh). Usar `pkill -x`.
- **O log do compositor é append**: zerar antes de cada medição, senão se lê
  linha de sessão antiga.
- **`grep -a` em binário no Chimera pode devolver 0** mesmo com a string
  presente; conferir por md5 contra o build local.

## Resolvido: view filha (menu) vai para a camada overlay

O sintoma completo era: o menu não aparecia, e depois de um primeiro conserto
ele aparecia mas sumia conforme a posição do mouse. A causa é a mesma nos dois
casos: a view filha fica empilhada **relativa ao pai**, e o pai é uma janela
normal. Quando a janela repinta ou é levantada, ela cobre o próprio menu. O que
dá a impressão de "piscar" é que o menu só reaparece onde ele mesmo acabou de
desenhar (o commit do hover), e some onde a página repintou por cima.

O patch (`cports/extra/neuswc/patches/0001-child-views-above-parent.patch`, uma
única mudança em `compositor.c`, no fim de `attach()`):

```c
if (buffer && !view->window && view->parent && view->parent->visible) {
        if (!view->visible) compositor_view_show(view);
        if (view->stack_layer < STACK_LAYER_OVERLAY)
                compositor_view_set_stack_layer(view, STACK_LAYER_OVERLAY, true);
}
```

Duas coisas foram aprendidas na marra:

- **mexer na lista à mão** (`wl_list_insert(&compositor.views, ...)`) faz o menu
  aparecer, mas sem repintar a região antiga — e como o cliente commita a
  superfície do menu a cada movimento do mouse, o resultado é o menu piscando
  conforme a posição do ponteiro;
- **`always_top = true` sozinho não resolve**: ele só muda a ordem dentro da
  mesma camada, em `raise_window`/`restack_view_for_layer`, e nada disso roda no
  caminho em que a filha é anexada.

A camada OVERLAY é a escolha certa pelo desenho do próprio compositor:
`STACK_LAYER_OVERLAY` (6) fica acima das janelas e abaixo de
`STACK_LAYER_LOCK` (7), então o menu flutua sobre as janelas e a tela de
bloqueio continua cobrindo tudo.

## O que dizem os docs do upstream (paddle1407)

- **neuswc/README.md** lista, entre as funcionalidades: *"experimental
  subsurface support"*. Subsuperfície é explicitamente experimental no neuswc —
  é exatamente o caminho que o menu do LibreWolf usa.
- **charawc/CONFIG.md**, seção *Stacking*, documenta só o empilhamento de
  **janelas** (levantada ao abrir, clicar, arrastar, restaurar, ativar). A
  palavra "menu", "popup" ou "subsurface" **não aparece nenhuma vez** no
  CONFIG.md inteiro: não há regra documentada para views filhas, o que é o
  buraco em que esse bug vivia.
- **charawc/CONFIG.md**, sobre `pin`: *"It also stays below the overlay layer,
  so a lock screen still covers it."* — confirma que OVERLAY é a camada acima
  das janelas (inclusive fixadas) e abaixo do lock, que é onde o menu deve
  morar.
- Nenhuma issue ou PR aberto nos três repositórios menciona popup, menu ou
  empilhamento de view filha, então não há uma correção upstream para importar.

## Ainda em aberto

Os dois casos relatados junto com este não estavam "sem diagnóstico por serem
camada de aplicativo": os dois foram diagnosticados e corrigidos — o crash era
violação de grab do próprio Luciole (seção seguinte) e o `settings.toml` era o
`ENOTSUP` da libc++ vindo de `std::filesystem::equivalent()` (seção depois
dessa).

## Segunda correção: popup filha de popup sem grab não mata mais o cliente

O crash do luciole ao abrir o menu de seleção das configurações não era stack nem
posicionamento: era **erro de protocolo**, e o cliente morria por isso. Capturado
com `WAYLAND_DEBUG`:

```
xdg_surface#28.get_popup(new id xdg_popup#37, xdg_surface#33, ...)
xdg_popup#37.grab(wl_seat#8, 1577)
wl_display#1.error(xdg_popup#37, 0, "parent popup did not take an explicit grab")
```

A sequência no log mostra o menu `#40` nascendo **sem chamar `grab()`** e o
submenu `#37`, que chama, sendo filho dele. No luciole isso é deliberado:
`browser_page.cpp` faz `config.grab = dismiss == PopupDismiss::OutsideClick`, e
`context_menu_popup.cpp` cria o submenu com `grab = true`. O protocolo diz que
esse caso é `invalid_grab`, então o neuswc estava tecnicamente certo — mas o
efeito era matar o aplicativo.

Ao relaxar a primeira checagem apareceu a segunda, do outro lado da cadeia:

```
xdg_wm_base#9: error 2: grabbing popup is not a child of the topmost
```

Ou seja: não bastava marcar a popup-mãe como `grabbed`, ela precisava estar **na
cadeia** de grab. O patch `0002-popup-parent-without-grab.patch` faz as duas
coisas: marca a mãe como grabbed e a insere em `popup_grab.popups` antes de a
filha entrar, então a filha passa na checagem de topmost e o menu inteiro é
dispensado junto.

Decisão consciente: o protocolo permite recusar, e nós aceitamos. Está registrado
no comentário do patch, com o arquivo e a linha do luciole que motivam o caso.
Se algum dia aparecer um terceiro erro encadeado no mesmo caminho, o certo passa
a ser corrigir o cliente, não afrouxar mais o compositor.

## O `settings.toml` do luciole (patch no cliente)

Sintoma: ao selecionar algo nas configurações, "settings.toml: cannot inspect
base configuration: **Not supported**". A mensagem vem de
`src/config/settings.cpp`, que chama
`std::filesystem::equivalent(config.toml, settings.toml, ec)` e trata qualquer
erro diferente de `ENOENT` como fatal:

```cpp
if (aliasError && aliasError != std::errc::no_such_file_or_directory) {
  return std::unexpected(std::format("cannot inspect base configuration: {}",
                                     aliasError.message()));
}
```

"Not supported" é `ENOTSUP`/`EOPNOTSUPP` (95). A causa está no `equivalent()`
da libc++:

```cpp
// libcxx/src/filesystem/operations.cpp
bool __equivalent(const path& p1, const path& p2, error_code* ec) {
  ...
  auto s1 = detail::posix_stat(p1.native(), st1, &ec1);
  if (!exists(s1))
    return err.report(errc::not_supported);   // <- ENOTSUP, não ENOENT
  auto s2 = detail::posix_stat(p2.native(), st2, &ec2);
  if (!exists(s2))
    return err.report(errc::not_supported);
  return detail::stat_equivalent(st1, st2);
}
```

Ou seja: em caminho inexistente a libc++ responde `not_supported`, enquanto a
libstdc++ responde `no_such_file_or_directory`. O padrão diz que
`!exists(p1) || !exists(p2)` **é** erro, mas não diz qual `error_code` — as duas
estão dentro da norma e mesmo assim divergem. O luciole foi escrito e testado
onde a resposta é `ENOENT`, e o `if (aliasError != errc::no_such_file_or_directory)`
só tolera essa. No Chimera não existe libstdc++, então o luciole roda o caminho
da libc++: `~/.config/luciole` está vazio, `config.toml` e `settings.toml` não
existem, e a primeira gravação morre antes de escrever qualquer byte.

Consequência prática: não é "só na primeira vez" — falha sempre que qualquer um
dos dois arquivos não existe, e `config.toml` (o base) normalmente não existe no
usuário.

Os dois caminhos são nomes diferentes no mesmo diretório, então "não consegui
inspecionar" não é razão para recusar a escrita. O template do pacote reescreve
esse trecho em `prepare()` para limpar o erro e seguir; a substituição é
verificada e o build **falha com mensagem clara** se o trecho mudar de lugar no
upstream (`self.error("settings.cpp: the equivalent() guard moved...")`).

É o único uso de `equivalent()` no código de produção (os outros estão em testes,
que o pacote desabilita com `-Dtests=disabled`).
