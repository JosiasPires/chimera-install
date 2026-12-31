# Draft — issue for noctalia-dev/luciole

> The compositor side of this is `invalid_grab` in `neuswc`'s `xdg_shell.c`, and
> the second patch in `cports/extra/neuswc/patches/0002-popup-parent-without-grab.patch`
> makes neuswc tolerate it. If luciole fixes its side too, the patch can go.


**Title:** `submenu takes an xdg_popup grab while its parent menu never grabbed, which kills the app on spec-compliant compositors`

---

## Summary

A context menu that spawns a submenu makes neuswc (a strict Wayland compositor)
post a protocol error, and luciole exits:

```
xdg_wm_base#9: error 0: parent popup did not take an explicit grab
luciole: Wayland dispatch failed
```

Per `xdg-shell`, a grabbing popup whose parent is another popup requires the
parent to have taken an explicit grab; otherwise "an error will be raised" (the
compositor we test with reports it as `invalid_grab`). luciole reaches that state
deliberately, so the application dies on any compositor that enforces the rule.

## Environment

* luciole `1.0.0` (`be890a1fcc136f55942b5d1858969f525a1ad00d`);
* compositor: neuswc `74ebe020` (charawc's compositor); Mesa virgl, musl
* reproduces with a menu that has a submenu — from the file view's context menu,
  or from a dropdown in the settings dialog

## How to reproduce

1. Open luciole on a compositor that enforces `xdg-shell` grab rules.
2. Open a context menu that has a submenu.
3. The application exits; the compositor log shows the error above.

## Evidence

`WAYLAND_DEBUG=1` in the client, early part of the session (menus that work):

```
xdg_surface#30.get_popup(new id xdg_popup#35, xdg_surface#25, xdg_positioner#34)
xdg_popup#35.grab(wl_seat#8, 1561)          <- this menu grabs
xdg_popup#35.destroy()
xdg_surface#30.destroy()
xdg_surface#33.get_popup(new id xdg_popup#40, xdg_surface#25, xdg_positioner#41)
                                            <- this menu never calls grab()
```

and then the submenu:

```
xdg_surface#28.get_popup(new id xdg_popup#37, xdg_surface#33, xdg_positioner#38)
xdg_popup#37.grab(wl_seat#8, 1577)
wl_display#1.error(xdg_popup#37, 0, "parent popup did not take an explicit grab")
```

`#37`'s parent is `#33`, the surface of popup `#40`, which never grabbed.

The two places involved:

* `src/app/page/browser_page.cpp:3778`

  ```cpp
  config.grab = dismiss == PopupDismiss::OutsideClick;
  ```

  so a menu whose dismissal is not "click outside" is created with
  `grab = false` and never calls `xdg_popup_grab`.

* `lib/ui/controls/context_menu_popup.cpp:101`

  ```cpp
  .grab = true,
  ```

  the submenu does grab.

`lib/wayland/popup_surface.cpp:76` only grabs when `m_config.grab` is set, so
nothing lifts the parent into the grab chain.

## What the protocol says

From `xdg-shell.xml`, `xdg_popup.grab`:

> The parent of a grabbing popup must either be an xdg_toplevel surface or
> another xdg_popup with an explicit grab. […] If the parent is a popup that did
> not take an explicit grab, an error will be raised.

So a compositor that follows the protocol will kill the client here. The one we
test with (neuswc) enforces it and kills luciole; a lenient compositor simply
hides the bug.

Note also the second half, which a workaround has to satisfy — this part is how
**neuswc** implements it, not something xdg-shell spells out: once the child
grabs, it requires the child's parent to be the topmost *grabbing* popup and
posts `xdg_wm_base.error 2` ("grabbing popup is not a child of the topmost")
otherwise. Marking the parent as grabbed is not enough — it has to be in the grab
chain.

## Suggested fix

Any one of these keeps the protocol happy:

1. **Grab the parent as well.** When `PopupSurface::wireGrab()` sees
   `m_config.grab && parent` and the parent popup is alive but not grabbing, take
   a grab for the parent first (it needs a serial; the parent's own open serial
   is the right one), then grab the child.
2. **Always grab menus that can have submenus.** If a popup is a `PopupParent`
   for something else, it needs an explicit grab regardless of its dismissal
   policy — a non-grabbing parent can only be a leaf.
3. **Do not grab the child.** Make the submenu inherit the parent's grab policy:
   if the parent did not grab, the submenu does not either, and both are
   dismissed by the parent's own mechanism.

Option 1 is the smallest change and keeps the current dismiss behaviour.

## Workaround on the compositor side (context, not a request)

We relaxed our compositor: when a grabbing popup's parent has no grab, neuswc now
adopts the parent into the grab chain instead of raising `invalid_grab`. That
fixed the crash for our users, but it is a deviation from the protocol, and any
other strict compositor will still kill the application, so a fix on the client
side is still worth having. Happy to test a branch if you push one.
