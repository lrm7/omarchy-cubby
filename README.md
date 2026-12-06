# Cubby

**A tray drawer for the Omarchy bar.**

Cubby tucks the icons you rarely use into one arrow on your bar, so the bar stays clean and everything is still one click away. Import your tray in one click, and undo a move right after.

<img src="docs/hero.png" width="840" alt="Cubby: a tray drawer for the Omarchy bar">

## What Cubby is

Cubby is an Omarchy Shell plugin (a bar widget). It replaces the stock tray arrow with its own icon once you import. Click the arrow and a grid opens right under it, on the screen you are using, aligned to the right.

The grid holds:

- **Apps**: the icons of your tray apps (the system tray, also called SNI).
- **Plugins**: the bar plugins you have tucked away.

Stored plugins come first, then an APPS section with your tray apps. Each tile shows the real icon with its name underneath. Colorful icons are on by default. Cubby follows your active Omarchy theme.

## Why use it

- **One click to tidy up.** On first open, every icon currently in your tray starts selected. Click **Move** and they all go into the grid. No dragging them in one by one.
- **Nothing is uninstalled.** Cubby only moves icons between your bar and the grid. You can put any of them back, and **Undo** is there right after a move, for a few seconds.
- **It uses what Omarchy already provides.** App names and icons come from the system tray itself, and plugin panels open the same way a click on a bar icon would.

![First-run import](images/first-run-en.png)

## Install

Pick one. All of them need Omarchy 4.5.0 or later (see [Compatibility](#compatibility)).

**1. From the Omarchy plugin marketplace, with Outfit.** Open [Outfit](https://github.com/ctl0v0/outfit), search for **Cubby** and install it. (This works once Cubby's marketplace listing is approved. Until then, use option 2 or 3.)

**2. With the `omarchy` command:**

```sh
omarchy plugin add https://github.com/lrm7/omarchy-cubby.git
omarchy plugin enable io.github.lrm7.cubby
```

`plugin add` only clones the plugin. It stays off until you run `plugin enable`. You don't need `omarchy bar put`.

**3. Manually, with git:**

```sh
git clone https://github.com/lrm7/omarchy-cubby.git ~/.config/omarchy/plugins/io.github.lrm7.cubby
omarchy plugin enable io.github.lrm7.cubby
```

### Restart the bar after installing or updating

After you enable Cubby, and every time you update it, restart the bar once:

```sh
omarchy-restart-shell
```

A hot reload ("Local plugin changed") can keep running the old widget code, so new versions only load after a restart.

### First open

On first open, Cubby shows **Tidy up your bar**. Click **Move** to replace the stock tray arrow and import the selected icons, or choose **Skip for now**. The line under that button says **Your bar stays as it is.** You can bring icons later from **Manage** → **Bring more from my bar**.

Before each Move, Cubby saves a copy of your `shell.json` to `~/.local/state/cubby/backups/`.

## How it works

### Open and close

Left-click the Cubby arrow to open the grid. Click the arrow again, press **Esc**, or click outside to close it.

<img src="docs/open.png" width="700" alt="Cubby open: plugins first, then an Apps section with tray apps">

### Names and icons come from the system tray

For an app tile, Cubby shows what Omarchy's own tray shows: the app's tooltip title (or its title, or its id) and the app's tray icon. A leftover unread counter such as `(1)` is dropped from the name. If that value is empty or only a technical name (for example `__main__.py`), Cubby falls back to the app's desktop or package name. Hover a tile to see a tooltip. Long names wrap onto two lines.

### Click a tile

- **App tile:** click for the app's main action. Middle-click for its secondary action.
- **Plugin tile:** the grid closes and that plugin's own panel opens under the arrow.

### Move icons into Cubby and back, with Undo

- **Import in one click** from the first-run screen, or later from **Manage** → **Bring more from my bar**.
- When a new icon appears on your bar after that, Cubby shows a small notice with **Move to Cubby** and **Keep on bar**.
- Every move offers **Undo** for a few seconds, either way.
- Undo puts each icon back where it was, and only that icon. If an icon has been moved again since, the Omarchy shell refuses that step and Cubby tells you it couldn't undo; the rest of your bar is left alone.
- Cubby moves icons only with Omarchy's own commands (`omarchy bar move`, and `omarchy plugin enable` / `disable` to swap the tray arrow). It never edits `shell.json` or another plugin's settings.

<img src="docs/undo.png" width="700" alt="Every move offers Undo for a few seconds, either way">

### Right-click on an app

Right-click an app tile and Cubby shows that app's own tray menu, the entries the app publishes, laid out like the Omarchy tray menu. Cubby stays open while the menu is open.

- Click anywhere else in Cubby, or press **Esc**, and only the menu closes.
- Pick an entry and both the menu and Cubby close.
- Only one menu is open at a time.

Some apps publish no menu over D-Bus, or draw their own. For those, Cubby closes first and then asks the app to show its menu, the same way the Omarchy tray does.

### Right-click on a plugin

Right-click a plugin tile for a small menu with two choices:

- **Move back to bar** puts the icon back on the bar (with **Undo** for a few seconds) and closes Cubby.
- **Manage** opens the Manage page inside Cubby.

### The Manage page

Open it from the **Manage** button in the grid header. It has two lists with counts, **On your bar** and **In Cubby**. Each row has a **Bar | Cubby** switch to move it. Changes apply right away, with no Save button. **Bring more from my bar** is at the bottom.

<img src="docs/manage.png" width="700" alt="Manage Cubby: switch any icon between your bar and Cubby">

### When a plugin panel will not open

Cubby opens a plugin's panel the way a click on its bar icon would, trying these in order:

1. Omarchy's own panel toggle (`shell.toggle`).
2. Omarchy's summon call for the widget (`shell.summon` / `bar.summonBarWidget`).
3. The plugin's own click target on the bar.
4. The `omarchy-shell shell toggle <id>` command.

If none of them works, Cubby asks **Cubby can't open this panel. Keep it on the bar?** with a **Keep on bar** button, which moves that icon back to the bar. Each open writes a `CUBBY_PANEL <id> via=<method>` line to the journal, which helps when reporting a problem.

## Configuration

There is no separate settings panel. **Manage** is for moving icons between the bar and Cubby.

Colorful icons are on by default. To turn them off:

```sh
omarchy bar set io.github.lrm7.cubby colorIcons false --json
```

![Grid with colorful icons turned off](images/grid-plain-icons.png)

Cubby shows English or Portuguese, following your system locale. Its own state lives under `~/.local/state/cubby/`. Please don't edit it by hand.

## Compatibility

Cubby is an Omarchy Shell plugin (Quickshell). It is not a Waybar module.

It requires Omarchy 4.5.0 or later. It has been tested on Omarchy 4.5.0 and 4.6.0, with Quickshell 0.3.2. No extra packages are required.

Cubby only uses Omarchy's own commands (`omarchy bar`, `omarchy plugin`) and its tray and panel APIs. It does not hard-code any plugin.

## Troubleshooting

- **Cubby does not show up, or still looks like the old version.** Restart the bar with `omarchy-restart-shell`.
- **A plugin tile does not open its panel.** Cubby will usually offer to keep that icon on the bar. Please open an issue with the *Plugin not opening from Cubby* template. It asks for the plugin id, your Omarchy version and the `CUBBY_PANEL` log line:

  ```sh
  journalctl --user | grep CUBBY
  ```

- **An app shows a technical name.** Open an issue with the app's name and what Cubby shows.
- **Back to the stock tray right after an import.** Use **Undo**, or see Uninstall below.

Issues: <https://github.com/lrm7/omarchy-cubby/issues>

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

If you installed by hand, delete `~/.config/omarchy/plugins/io.github.lrm7.cubby` instead. Cubby's state under `~/.local/state/cubby/` can be deleted too.

## License

MIT. See [LICENSE](LICENSE). Cubby has no external dependencies beyond Omarchy itself.

## Notice

Omarchy is a trademark of its owner. Cubby is an independent community project and is not affiliated with or endorsed by 37signals, the Omacom Foundation, or Basecamp.
