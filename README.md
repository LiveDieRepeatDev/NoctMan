# Pacman updates plugin for Noctalia Shell

Bar widget that checks for pending Arch/pacman updates with `checkupdates` from `pacman-contrib`. Background checks never run `pacman -Sy` as root and never install or upgrade packages. The terminal action starts interactive `sudo pacman -Syu` so you can review and apply updates yourself.

Plugin id: `caleb/pacman-updates`  
Bar widget type: `caleb/pacman-updates:widget`  
Requires Noctalia plugin API 48 or newer (Noctalia v5.5.0+).

## What it does

- Shows a package glyph on the Noctalia bar, with the update count when a check has finished.
- Hover the applet to see the number of available updates, plus status, last check time, and interval.
- Idle, checking, offline, up-to-date, and error states are distinct (glyph, color, and bar text).
- Checks once when the machine gains internet connectivity.
- Checks at least twice a day while the shell is running (default every 12 hours). The interval is configurable from 1 to 12 hours.
- Skips or defers a check while offline and retries when connectivity returns.
- Left click opens the panel (default). The panel can change the interval, check now, or open the default terminal and start pacman.
- Right click checks now.

The terminal action runs `open-pacman.sh`, which starts `sudo pacman -Syu` in the default terminal. Pacman shows the pending packages and asks you to confirm. The plugin does not pass `--noconfirm` and does not upgrade unless you accept that prompt. After pacman exits, the script leaves an interactive shell so the window stays open.

## Requirements

On the machine that runs Noctalia:

```sh
sudo pacman -S pacman-contrib
```

`checkupdates` must be on `PATH`. A terminal emulator is needed for the pacman action (`$TERMINAL`, otherwise Noctalia’s usual discovery). `sudo` is needed when you start that upgrade.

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

Enable the plugin and add the bar widget. Either use Settings → Plugins and the bar’s Add Widget picker, or put this in `~/.config/noctalia/config.toml`:

```toml
[plugins]
enabled = ["caleb/pacman-updates"]

[widget.pacman-updates]
type = "caleb/pacman-updates:widget"

[bar.default]
# Keep your existing widgets; add the plugin widget where you want it.
end = ["pacman-updates"]
```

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

Left-click the bar widget (unless you changed the click action) to open the panel:

- **Check every** — 1, 2, 3, 4, 6, 8, or 12 hours. Default is 12 hours. Connectivity checks still run when the machine comes online.
- **Check now** — run `checkupdates` immediately if online.
- **Start pacman** — open the default terminal and run `sudo pacman -Syu`. Review the list, then confirm or cancel.
- **Plugin settings** — open Noctalia’s settings page for this plugin (same interval key, plus notifications).

The same interval can be set under Settings → Plugins, gear on Pacman Updates.

IPC:

```sh
noctalia msg plugin caleb/pacman-updates:checker all check
noctalia msg panel-toggle caleb/pacman-updates:panel
```

## How checks are scheduled

A headless `checker` service ticks every 15 seconds:

1. Treat the machine as offline if `[shell] offline_mode` is true, if `/proc/net/route` has no default route, or if an HTTP probe to `https://archlinux.org` fails at the transport layer.
2. When connectivity returns, run `checkupdates` once.
3. While online, run `checkupdates` again when the configured interval has elapsed since the last successful check (default 12 hours).
4. If a check is due while offline, mark it deferred and run it when connectivity returns.

`checkupdates` uses a temporary sync database. Background checks do not call `pacman -Sy` and do not need root. Only the user-started terminal action runs `sudo pacman -Syu`, and only after you confirm.

## Files

```
README.md
pacman-updates/
  plugin.toml
  service.luau
  widget.luau
  panel.luau
  open-pacman.sh
  translations/en.json
  lib/parse.luau
  lib/route.luau
  lib/schedule.luau
  lib/quote.luau
tests/
  run.sh
  test_parse.luau
  test_schedule.luau
  test_route.luau
  fixtures/route-offline.txt
  fixtures/route-online.txt
  fixtures/updates.txt
```

## Tests

From the repository root:

```sh
sh tests/run.sh
```

The runner expects `luau-compile` (default `/tmp/luau-bin/luau-compile`) and `lua5.4`. Override with `LUAU_COMPILE` and `LUA` if those tools live elsewhere.

## What was not verified here

This plugin was written against the official Noctalia plugin docs and example/community patterns. The build environment had neither pacman nor a running Noctalia session, so the bar widget, panel, hover tooltip, terminal launch, live `checkupdates`, and a real `sudo pacman -Syu` were not exercised on a real shell. Parser, scheduler, route detection, the terminal script with a mocked `sudo`, and Luau syntax were tested with mocks.
