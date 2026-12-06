# Cubby

**A tray drawer for the Omarchy bar.**

Your bar, decluttered. Import the icons already in your tray in one click.

<!-- GIF: one-click import and a plugin panel opening under the arrow. When the clip exists, use a short loop (about 6-8 s) here. The full 15-20 s take is described in gif-plano.md. Suggested markup: ![Cubby: import the icons already in your tray, then open a plugin panel under the arrow](docs/cubby.gif) -->

![Cubby grid on the Omarchy bar](images/grid.png)

## What it does

Cubby replaces the stock tray arrow on the Omarchy bar with its own icon when you import. Until you click **Move**, both arrows stay on the bar. Click the Cubby arrow and a grid opens under it, on the focused screen, aligned to the right.

The grid holds:

- the icons of your tray apps (system tray / SNI)
- the bar plugins you've tucked away

Tray apps come first, then a thin divider, then the stored plugins. Each tile shows the real icon with its name underneath. Colored icons are on by default; you can turn them off so every tile uses one color.

Click a plugin tile and the grid closes. That plugin's panel opens under the arrow, not off to the side.

It follows your active Omarchy theme.

## Why Cubby

No dragging icons in one by one, no default set to fix later. Cubby is built around one action: **import the icons already in your tray, in one click.** On first open, every icon currently in the tray starts selected, including ones already in a drawer. One click on **Move** puts them in the grid.

![First-run import](images/first-run-en.png)

## Install

```sh
omarchy plugin add https://github.com/lrm7/omarchy-cubby.git
omarchy plugin enable io.github.lrm7.cubby
```

`plugin add` only clones the plugin. It stays off until you run `plugin enable`. The bar reloads Cubby on its own. You don't need `omarchy bar put` or a shell restart.

On first open, Cubby shows **Tidy up your bar**. Click **Move** to replace the stock tray arrow and import the selected icons, or choose **Skip for now**. The line under that button is **Your bar stays as it is.** You can bring icons later from **Manage** → **Bring more from my bar**.

To bring the stock tray arrow back right after import, use **Undo**. Later, or from a terminal:

```sh
omarchy plugin enable omarchy.tray --before io.github.lrm7.cubby
omarchy plugin disable io.github.lrm7.cubby
```

Cubby also writes a `shell.json` backup to `~/.local/state/cubby/backups/` before each Move.

## Uninstall

Re-enable the stock tray before you remove Cubby. Otherwise the icons stay in your config but nothing draws them, so they disappear from the bar (they are not uninstalled).

```sh
omarchy plugin enable omarchy.tray --before io.github.lrm7.cubby
```

Icons already in the tray section stay there and show up under the stock arrow. To place them loose on the bar instead, use **Manage** and move them to **Bar**, or:

```sh
omarchy bar move <id> --before io.github.lrm7.cubby
```

Then disable and remove Cubby:

```sh
omarchy plugin disable io.github.lrm7.cubby
omarchy plugin remove io.github.lrm7.cubby
```

## Usage

- Left-click the Cubby arrow to open or close the grid. Esc or a click outside also closes it.
- On first open, import the selected tray icons in one click with **Move**, or choose **Skip for now**.
- Click a tray-app tile to trigger the app's primary action. Middle-click is the secondary action. Right-click closes the grid and opens the app's menu.
- Click a stored-plugin tile to close the grid and open that plugin's panel under the arrow. Right-click a plugin tile for that plugin's context menu.
- Each tile shows its name under the icon.
- To return a plugin to the bar, use **Manage** and move it to **Bar**, or run `omarchy bar move <id> --before io.github.lrm7.cubby`.

## Configuration

There is no separate settings panel. **Manage** is for moving icons between the bar and Cubby.

Colored icons are on by default. To turn them off:

```sh
omarchy bar set io.github.lrm7.cubby colorIcons false --json
```

![Grid with colorful icons turned off](images/grid-plain-icons.png)

Cubby's own state lives under `~/.local/state/cubby/` (do not edit it by hand).

## Compatibility

Cubby is an Omarchy Shell plugin (Quickshell / Quattro). It is not a Waybar module.

It requires Omarchy 4.5.0 or later. It has been tested on 4.5.0 and 4.6.0. No extra packages are required.

The first public version is 0.4.0.

## License

MIT. See [LICENSE](LICENSE).

## Notice

Omarchy is a trademark of its owner. Cubby is an independent community project and is not affiliated with or endorsed by 37signals, the Omacom Foundation, or Basecamp.
