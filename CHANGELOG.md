# Changelog

## 0.4.0 — 2026-12-05

First public release. Same reviewed code as the 0.3.7 candidate, with the public version number set to 0.4.0.

- Colorful icons in the grid (can be turned off with `colorIcons`).
- Readable names for tray apps such as TRCC, taken from the process and the app launcher — no hard-coded labels. Nexthop no longer shows as "N".
- First-run import in one click (**Move**). Icons already in Pocket or Bar Folder can be imported too.
- Skip button copy: "Skip for now" / "Pular por enquanto", with "Your bar stays as it is." / "Sua barra continua como está."
- Move runs in a way that a bar reload mid-import does not leave the tray half-finished.
- Tray-app name lookup retries if it misses the first time.
- Nothing is written to `shell.json` until you confirm Move. A backup is saved first.
