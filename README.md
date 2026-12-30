# NoctMan

Bar widgets that check for pending Arch updates. The pacman icon uses `checkupdates` from `pacman-contrib`. The AUR icon uses `yay` and then drops every package that pacman already lists. Background checks never run `pacman -Sy` as root and never install or upgrade packages. Terminal actions start an interactive upgrade so you can review and apply updates yourself.

Plugin id: `caleb/pacman-updates`  
Pacman bar widget type: `caleb/pacman-updates:widget`  
AUR bar widget type: `caleb/pacman-updates:aur`  
Requires Noctalia plugin API 48 or newer (Noctalia v5.5.0+).

## What it does

- Shows a package glyph on the Noctalia bar for repo updates, with the update count when a check has finished.
- Shows a second glyph for AUR updates, with its own count, hover tooltip, and panel.
- When an icon’s update count is 0, the bar shows the `square-check` glyph (a box with a check inside) and does not show a 0. When updates are available, the count is shown as before.
- Hover an applet to see the number of available updates, plus status, last check time, and interval.
- Idle, checking, offline, up-to-date, and error states are distinct (glyph, color, and bar text).
- Checks once when the machine gains internet connectivity.
- Checks at least twice a day while the shell is running (default every 12 hours). The interval is configurable from 1 to 12 hours and is shared by both icons.
- Rechecks both icons after pacman or yay finishes an update.
- Skips or defers a check while offline and retries when connectivity returns.
- Left click opens the matching panel (default). The panel can change the interval, check now, or open the default terminal and start the upgrade.
- Right click checks now.
- If `yay` is missing, the AUR icon shows a clear error and the pacman icon keeps working.

The pacman terminal action runs `open-pacman.sh`, which starts `sudo pacman -Syu` in the default terminal. Pacman shows the pending packages and asks you to confirm. The plugin does not pass `--noconfirm` and does not upgrade unless you accept that prompt. After pacman exits, the script leaves an interactive shell so the window stays open.

The AUR terminal action runs `open-yay.sh`, which starts `yay -Sua`. The plugin never starts that upgrade on its own.

## Requirements

On the machine that runs Noctalia:

```sh
sudo pacman -S pacman-contrib yay
```

`checkupdates` must be on `PATH` for the pacman icon. `yay` must be on `PATH` for the AUR icon. A terminal emulator is needed for the upgrade actions (`$TERMINAL`, otherwise Noctalia’s usual discovery). `sudo` is needed when you start the pacman upgrade.

## Install

Clone this repository, then copy the plugin directory from the repository root into Noctalia’s local plugin folder (the directory name can be `pacman-updates`):

```sh
git clone https://github.com/calebwarta-dev/NoctMan.git
cd NoctMan
mkdir -p ~/.local/share/noctalia/plugins
cp -a pacman-updates ~/.local/share/noctalia/plugins/pacman-updates
```

If you already have a checkout, run the `mkdir` and `cp` commands from the repository root (the directory that contains `pacman-updates/`).

If `XDG_DATA_HOME` is set, use `$XDG_DATA_HOME/noctalia/plugins/` instead.

Enable the plugin and add both bar widgets. Either use Settings → Plugins and the bar’s Add Widget picker, or put this in `~/.config/noctalia/config.toml`:

```toml
[plugins]
enabled = ["caleb/pacman-updates"]

[widget.pacman-updates]
type = "caleb/pacman-updates:widget"

[widget.pacman-updates-aur]
type = "caleb/pacman-updates:aur"

[bar.default]
# Keep your existing widgets; add the plugin widgets where you want them.
end = ["pacman-updates", "pacman-updates-aur"]
```

The AUR icon is enabled by adding a widget whose type is `caleb/pacman-updates:aur`. The existing pacman widget type stays `caleb/pacman-updates:widget`.

Optional plugin settings:

```toml
[plugin_settings."caleb/pacman-updates"]
check_interval_hours = 12
notify_on_updates = false
```

Reload Noctalia or run `noctalia msg config reload` if your build uses that command. Confirm with `noctalia msg plugins list`.

You can also add a path source instead of copying:

```sh
noctalia msg plugins source add pacman-updates-dev path /absolute/path/to/NoctMan
noctalia msg plugins enable caleb/pacman-updates
```

The path source should point at the repository root, which contains the `pacman-updates` plugin folder.

## Using the panel

Left-click a bar widget (unless you changed the click action) to open its panel:

- **Check every** — 1, 2, 3, 4, 6, 8, or 12 hours. Default is 12 hours. Connectivity checks still run when the machine comes online.
- **Check now** — run that icon’s check immediately if online.
- **Start pacman** — open the default terminal and run `sudo pacman -Syu`. Review the list, then confirm or cancel.
- **Start yay** — open the default terminal and run `yay -Sua`. Review the list, then confirm or cancel.
- **Plugin settings** — open Noctalia’s settings page for this plugin (same interval key, plus notifications).

The same interval can be set under Settings → Plugins, gear on NoctMan.

IPC:

```sh
noctalia msg plugin caleb/pacman-updates:checker all check
noctalia msg plugin caleb/pacman-updates:checker all check_aur
noctalia msg panel-toggle caleb/pacman-updates:panel
noctalia msg panel-toggle caleb/pacman-updates:aur-panel
```

## How the AUR list is filtered

`yay -Qu` reports upgrades from the same repositories pacman uses, plus AUR packages. The AUR icon therefore:

1. Runs `yay -Qu` for the combined yay list.
2. Runs `checkupdates` for the pacman list.
3. Drops every yay package whose name is already in the pacman list.

The remaining names are packages that are only in the AUR, or were installed with yay and are not in the current pacman update list. If the pacman list cannot be read, the AUR icon shows an error instead of an unfiltered yay list.

## How checks are scheduled

A headless `checker` service ticks every 15 seconds:

1. Treat the machine as offline if `[shell] offline_mode` is true, if `/proc/net/route` has no default route, or if an HTTP probe to `https://archlinux.org` fails at the transport layer.
2. When connectivity returns, check both icons once.
3. While online, check again when the configured interval has elapsed since the last successful check (default 12 hours).
4. If a check is due while offline, mark it deferred and run it when connectivity returns.
5. If pacman or yay finishes an update, recheck both icons.

The plugin detects a finished update in two ways. Pacman and yay hold `/var/lib/pacman/db.lck` while a package transaction is running; when that lock disappears after it was held, the update is treated as finished. The service also watches `/var/log/pacman.log` and rechecks when new lines record `upgraded`, `installed`, `removed`, `reinstalled`, `downgraded`, or `transaction completed`. Query commands such as `checkupdates` and `yay -Qu` do not write those records. The plugin never starts pacman or yay on its own.

`checkupdates` uses a temporary sync database. Background checks do not call `pacman -Sy` and do not need root. Only a user-started terminal action runs an upgrade, and only after you confirm.

## Files

```
README.md
pacman-updates/
  plugin.toml
  service.luau
  widget.luau
  panel.luau
  aur-widget.luau
  aur-panel.luau
  open-pacman.sh
  open-yay.sh
  translations/en.json
  lib/parse.luau
  lib/aur.luau
  lib/activity.luau
  lib/route.luau
  lib/schedule.luau
  lib/quote.luau
tests/
  run.sh
  test_parse.luau
  test_aur.luau
  test_activity.luau
  test_schedule.luau
  test_route.luau
  fixtures/route-offline.txt
  fixtures/route-online.txt
  fixtures/updates.txt
  fixtures/pacman-updates.txt
  fixtures/yay-updates.txt
  fixtures/pacman-log-idle.txt
  fixtures/pacman-log-update.txt
```

## Tests

From the repository root:

```sh
sh tests/run.sh
```

The runner expects `luau-compile` (default `/tmp/luau-bin/luau-compile`) and `lua5.4`. Override with `LUAU_COMPILE` and `LUA` if those tools live elsewhere.

## What was not verified here

This plugin was written against the official Noctalia plugin docs and example/community patterns. The build environment had neither pacman, yay, nor a running Noctalia session, so the bar widgets, panels, hover tooltips, terminal launch, live `checkupdates`, live `yay -Qu`, and real upgrades were not exercised on a real shell. Parser, AUR filtering, update-finish detection, scheduler, route detection, the terminal scripts with mocked tools, and Luau syntax were tested with mocks.
