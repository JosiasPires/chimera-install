# Draft — issue for the neuswc mirror (`JosiasPires/neuswc`)

> The upstream repository (`paddle1407/neuswc`) was deleted in December 2026;
> this draft is kept as the write-up of the bug and of the patch in
> `cports/extra/neuswc/patches/0001-child-views-above-parent.patch`. If there is
> ever an upstream again, the text is ready to paste there.


**Title:** `compositor: a child view (menu, tooltip, subsurface) is composited below the windows`

---

## Summary

A child view — the surface a client uses for a context menu, a tooltip, or a
subsurface that carries content — is stacked relative to its parent and nothing
else. When a normal window happens to cover that spot, or is raised afterwards,
the window paints over the child: the menu of an application is drawn *under*
the window it belongs to.

With two tiled windows the failure is easy to see: a right click in the right
window makes a menu appear **only in the 10 px gap between the two windows**.

## Environment

* `neuswc` at `74ebe020117940545e25fd29edd3f40b8ddb5785` (the commit `charawc`
  main pins in `src/neuswc`)
* `charawc` at `3ee33ae` (main), default config, tiling enabled, two windows
* clients: LibreWolf 161 (Gecko) and GTK4 applications; the menu is the one
  from a right click

## How to reproduce

1. Open two windows side by side (the default master/stack layout does it).
2. Right click inside the second one.
3. The menu is not drawn over the page. It shows up only where no window
   covers the spot.

## Evidence

`WAYLAND_DEBUG=1` in the client, right click:

```
wl_subcompositor#5.get_subsurface(new id wl_subsurface#63, wl_surface#62, wl_surface#50)
wl_subsurface#63.set_position(-200, -200)
wl_subsurface#63.set_position(-198, -198)
wl_subsurface#63.set_desync()
get_popup: 0
```

i.e. this menu is a **subsurface of the toplevel**, not an `xdg_popup`, and
`charactl list_windows` gains no window, so the tiling never touches it.

A screenshot taken inside the session (`grim`) shows the menu drawn but cut
exactly at the neighbouring window's edge: with the second window starting at
`x = 709`, the menu is visible up to `x = 708` and nowhere to the right of it,
even though the client positioned it further right.

A minimal client (a toplevel 600×400 plus a child surface 200×100) isolates it
from any application:

| child offset | what the screen shows |
| --- | --- |
| `(100, 100)` — inside the parent | the child, exactly where asked |
| `(650, 40)` — outside the parent | the child, drawn outside the parent, but **clipped at the neighbouring window's left edge** |

So the child is not clipped to its parent (good), it is simply lower in the
stack than a window that has nothing to do with it.

## Why

A child view is inserted directly above its parent, and that is all
`restore_view_children()` does — `raise_window()` is careful with children (it
takes them out with `take_view_children()` and re-inserts them above the parent
afterwards, so raising a window never pushes it over its own child). What is
missing is the other half: when a window that is *not* the parent is raised above
it, the child stays where it was, below that window. So a menu opened from the
window underneath ends up below the window that is on top — and because the
client repaints the menu on every pointer motion (hover highlight), the visible
slice blinks as the pointer moves.

## Two things that do not work (so nobody repeats them)

* Moving the view to the head of `compositor.views` by hand
  (`wl_list_remove` + `wl_list_insert(&compositor.views, ...)`) does make the
  menu show up, but the region it covered is not repainted, so it blinks on
  every commit — worse than the original bug.
* `view->always_top = true` alone changes nothing: it only orders views within
  their own layer, in `raise_window()`/`restack_view_for_layer()`, and neither
  runs on the path where a child view is attached.

## Patch

In `attach()` in `libswc/compositor.c`, once a child view has a buffer: show it
if it is not visible, and lift it to the overlay layer — only when its layer is
still lower, so that clients that repaint the menu on every pointer motion do
not cause a restack per commit.

```diff
--- a/libswc/compositor.c
+++ b/libswc/compositor.c
@@ -1611,6 +1611,26 @@

 	if (resized || buffer_resized || (!buffer != !view->base.buffer))
 		overview_child_changed(view);
+
+	/*
+	 * A child view -- a menu, a tooltip, a subsurface carrying content -- is
+	 * drawn together with its parent, but it has to stay above the normal
+	 * windows: a client repaints its menu on every pointer motion, and any
+	 * window repainting over that spot would bury it. The overlay layer is
+	 * what the shell panels use and what pinned windows stay below, so a lock
+	 * screen (STACK_LAYER_LOCK) still covers a menu.
+	 *
+	 * Restacking only when the layer is still lower matters: surfacing the
+	 * view on every commit makes the menu blink as the pointer moves.
+	 */
+	if (buffer && !view->window && view->parent && view->parent->visible) {
+		if (!view->visible) {
+			compositor_view_show(view);
+		}
+		if (view->stack_layer < STACK_LAYER_OVERLAY) {
+			compositor_view_set_stack_layer(view, STACK_LAYER_OVERLAY, true);
+		}
+	}
 	return 0;
 }
```

`STACK_LAYER_OVERLAY` was chosen because it is the layer the shell panels
already use and it sits below `STACK_LAYER_LOCK`, so this cannot put a menu over
a lock screen. Verified with `charawc` + LibreWolf + GTK4 clients: the menu now
draws over the page, follows the pointer without blinking, and the lock screen
still covers it.

## Notes

* `README.md` lists *experimental subsurface support*, and the compositor's
  `charawc/CONFIG.md` documents stacking only for windows (the word "menu" does
  not appear in it). This looks like the gap where the bug lived.
* If the intended semantics is "a child inherits its parent's place in the
  stack", then the patch is a deliberate deviation: it keeps menus above the
  windows instead. Happy to rework it if you would rather solve it in
  `restore_view_children()`.
