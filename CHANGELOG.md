# Changelog

## 0.5.1 — 2026-12-07

- The public author name is now the GitHub handle `lrm7`, in `manifest.json` and in the LICENSE copyright line. No functional changes.

## 0.5.0 — 2026-12-06

- **Removed: pulling icons out of other plugins' drawers (Pocket, Bar Folder, ...) and its Undo.** That feature (added in 0.3.7) had to change another plugin's own settings in `shell.json` together with Cubby's tray, in several steps. Omarchy 4.6 gives a bar widget no way to do that as one safe step: only a plugin of kind `bar` can edit the config in-process, and the shell's commands each change one thing. Rather than keep a best-effort version, Cubby no longer does it. `drawers.sh` is deleted.
- Cubby now only moves icons between the bar and its own tray, each with a single Omarchy command (`omarchy bar move`, plus `omarchy plugin enable` / `disable` to swap the tray arrow, as before). It never writes `shell.json` and never edits another plugin's settings.
- If you used Pocket or Bar Folder: take the icon out of that plugin first (its own menu), then bring it into Cubby. An icon Pocket only hides is still a normal bar icon and shows up in the list like any other.
- Undo of a single move names the section the icon must still be in (`--from-section`), so the shell refuses it if the icon has been moved again since. Undo of a bulk move does the same for each icon.
- **Bulk move:** the steps run in order and stop at the first failure. The toast says how many icons moved and still offers Undo for exactly those. Before, a failure half-way gave no message and no Undo.
- A move or Undo that fails now shows a toast with the shell's message (it used to be recorded where nothing showed it, so a closed panel gave no sign). A failure toast shows a warning, not a check mark.
- Undo of a bulk move puts each icon back in its original section, next to its neighbour (not just after the neighbour wherever it happens to sit).
- **Fixed a shell-injection risk in the bulk Undo.** An icon id was pasted into a shell command without being checked. All moves and Undos now pass ids as separate arguments, never as part of a shell string.
- Refreshed first-run screenshots.
- Restart the bar once after updating (`omarchy-restart-shell`).

## 0.4.3 — 2026-12-06

- **Undo's safety check and its write are now one guarded step.** In 0.4.2 the check ran on one read of `shell.json` and the write on a second read, so a change landing in between (for example a widget setting restored by someone else) could still be overwritten. Now the check, the new configuration and the import journal are all computed by a single `jq` run over one snapshot of the file, and that result is swapped in only if the live file is still byte-for-byte that snapshot. If anything changed in the meantime, Cubby recomputes from the fresh file, so the check is re-run against it. Undo is then applied on top of the change or, if it touches what the move touched, refused. After 5 tries without a stable file it gives up and writes nothing.
- The swap uses `mv --exchange` (an atomic rename that also hands back the file it replaced), so even a write that slips in between the final comparison and the swap is detected and put straight back. Without `mv --exchange` (coreutils older than 9.5, or a filesystem without it) Cubby compares right before a plain rename.
- Two Cubby updates never run at the same time (a lock in `~/.local/state/cubby/`).
- The import journal is built from the exact configuration the import is written on, in that same step (it used to be built from a separate earlier read).
- `drawers.sh import` now requires the journal path.
- Restart the bar once after updating (`omarchy-restart-shell`).

## 0.4.2 — 2026-12-06

- **Undo no longer replaces your whole bar configuration.** Moving an icon out of another drawer (Pocket, Bar Folder, ...) used to save a full copy of `shell.json`, and Undo wrote that copy back, so anything changed on the bar between the move and Undo was lost. Now the move records only what it changed, and Undo reverses just that against your current configuration. Every other setting is left as it is.
- If what a move touched has been changed again since (the icon was moved or edited, or put back in its drawer by hand), Undo is refused: nothing is written and the toast says "Can't undo: the bar changed since the move".
- Undo now reports whether it worked (it used to be fire-and-forget), and a failed Undo no longer updates Cubby's list of seen icons.
- The full-copy restore path (`drawers.sh restore`) is removed. The safety copy saved before the first-run / **Bring more** Move in `~/.local/state/cubby/backups/` is still made, for you to look at; Undo never uses it.
- Restart the bar once after updating (`omarchy-restart-shell`).

## 0.4.1 — 2026-12-06

- App names and icons come from the same tray fields Omarchy already uses (tooltip, title, and icon). A leftover unread counter such as `" (1)"` is stripped from the label. If that value is empty or only a technical name (`__main__.py`), Cubby falls back to the app's desktop or package name.
- Opening a plugin tile uses Omarchy's own panel API (`shell.toggle` / `bar.summonBarWidget`), the same path as a bar icon click. If that fails, Cubby tries the plugin's click target, then offers to keep the icon on the bar.
- The README is rewritten for new users (install options, how it works, troubleshooting, uninstall) and now has real screenshots.
- After updating Cubby, restart the bar once (`omarchy-restart-shell`). A hot reload may keep the old widget code.
- Hover tooltips stay fully inside the popup (they no longer clip on the first or last column). Long tile names wrap or ellipsize at two lines, without cutting a glyph in half.
- Right-click on an app tile opens that app's own tray menu, the same way the Omarchy tray does. Right-click on a plugin tile offers to move it back to the bar, or to open Manage.
- Right-click menus no longer close Cubby, no longer pile up, and no longer get stuck open. They are drawn inside the Cubby window (not as separate popups that the bar treats as another panel), one at a time. Click outside, Escape, picking an item, or closing Cubby closes them. They stay inside the screen, and use the Omarchy tray menu's own look (same card, border, rows, hover and font).
- Cubby stays open while a menu is open. A click anywhere in Cubby outside the menu closes only the menu. Picking an item or button (an app's menu entry, "Move back to bar") closes the menu and Cubby; "Manage" closes the menu and shows the Manage page. Apps with no D-Bus menu (or that draw their own) get Cubby closed first, then their own menu.


## 0.4.0 — 2026-12-05

First public release. Same reviewed code as the 0.3.7 candidate, with the public version number set to 0.4.0.

- Colorful icons in the grid (can be turned off with `colorIcons`).
- Readable names for tray apps such as TRCC, taken from the process and the app launcher — no hard-coded labels. Nexthop no longer shows as "N".
- First-run import in one click (**Move**). Icons already in Pocket or Bar Folder can be imported too.
- Skip button copy: "Skip for now" / "Pular por enquanto", with "Your bar stays as it is." / "Sua barra continua como está."
- Move runs in a way that a bar reload mid-import does not leave the tray half-finished.
- Tray-app name lookup retries if it misses the first time.
- Nothing is written to `shell.json` until you confirm Move. A backup is saved first.
