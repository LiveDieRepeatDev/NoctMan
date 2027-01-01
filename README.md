<p align="center">
  <img src="noctman-logo.png" alt="NoctMan" width="180">
</p>

# NoctMan

NoctMan is a Noctalia plugin that shows pending Arch updates on the bar. It never installs or upgrades packages on its own.

Requires Noctalia plugin API 48 or newer (Noctalia v5.5.0+).

The product name is **NoctMan**. The plugin folder in this repository is `pacman-updates`, which matches the internal id `caleb/pacman-updates`. Config keys and widget types below must stay exact.

Repository: [https://github.com/LiveDieRepeatDev/NoctMan](https://github.com/LiveDieRepeatDev/NoctMan)

## What it does

NoctMan adds one bar icon. That widget shows both pacman and AUR update state.

- Pacman updates come from `checkupdates`.
- AUR updates come from `yay -Qu`. Any package name that pacman already lists is dropped, so the AUR list is only AUR-only packages or packages installed with yay that pacman is not already listing.

The widget shows both counts, a hover tooltip, and one panel. When both counts are 0, the icon becomes `square-check` (a box with a check) and does not show a 0. If one side is clear and the other is not, the bar shows that split, for example `3 · ✓` or `✓ · 2`.

Checks run when the machine comes online, at least twice a day while Noctalia is running, and again after pacman or yay finishes an update. Offline checks wait until connectivity returns. Each check finishes the pacman check before the yay check starts, including the startup check, the scheduled check, and the recheck after an update.

If `yay` is missing, the AUR side of the widget shows an error. Pacman counts keep working.

Background checks never run `pacman -Sy` as root.

## Requirements

```sh
sudo pacman -S pacman-contrib yay
```

- `checkupdates` on `PATH` for pacman updates
- `yay` on `PATH` for AUR updates
- A terminal emulator for the upgrade actions (`$TERMINAL`, or Noctalia’s usual discovery)
- `sudo` when you start a pacman upgrade
- `curl` or `wget`, plus `tar`, if you use NoctMan’s self-update

## Install

Add this repository as a Noctalia git source, then enable the plugin:

```sh
noctalia msg plugins source add noctman git https://github.com/LiveDieRepeatDev/NoctMan
noctalia msg plugins enable caleb/pacman-updates
```

You can also clone this repository and copy the plugin folder into Noctalia’s local plugin directory:

```sh
git clone https://github.com/LiveDieRepeatDev/NoctMan.git
cd NoctMan
mkdir -p ~/.local/share/noctalia/plugins
cp -a pacman-updates ~/.local/share/noctalia/plugins/pacman-updates
```

If you already have a checkout, run the `mkdir` and `cp` commands from the repository root, which contains the `pacman-updates/` plugin folder.

If `XDG_DATA_HOME` is set, use `$XDG_DATA_HOME/noctalia/plugins/` instead.

Enable NoctMan and add the bar icon. In Settings → Plugins the plugin appears as NoctMan. To configure it by hand, put this in `~/.config/noctalia/config.toml`. The values `caleb/pacman-updates` and `caleb/pacman-updates:widget` are internal ids and must stay exact. The widget instance name `noctman` is yours to choose:

```toml
[plugins]
enabled = ["caleb/pacman-updates"]

[widget.noctman]
type = "caleb/pacman-updates:widget"

[bar.default]
# Keep your existing widgets; add this where you want it.
end = ["noctman"]
```

If an older config still places `caleb/pacman-updates:aur`, remove that second widget. The combined widget already shows AUR state.

You can also point Noctalia at this checkout. The path must be the repository root, which contains the `pacman-updates` plugin folder and `catalog.toml`:

```sh
noctalia msg plugins source add noctman path /absolute/path/to/NoctMan
noctalia msg plugins enable caleb/pacman-updates
```

Reload Noctalia, or run `noctalia msg config reload` if your build uses that command. Confirm with `noctalia msg plugins list`.

## The bar widget

**NoctMan** — type `caleb/pacman-updates:widget`

- Shows the pacman count and the AUR count on one icon.
- Left click opens the updates panel. Right click checks now.
- The panel lists pending packages with a checkbox on each row. All updates start selected. **Select all** checks or unchecks every listed package.
- Choose **Update pacman**, **Update AUR**, or **Update both**. The plugin does not guess. If nothing is selected for the chosen action, it does not start an update.
- **Update both** runs the pacman upgrade first, then the AUR upgrade, and starts yay only if pacman exits successfully. Each step stays interactive.

## Settings

These keys live under the internal plugin id:

```toml
[plugin_settings."caleb/pacman-updates"]
check_interval_hours = 12
notify_on_updates = false
```

- `check_interval_hours` — 1 to 12. Default 12 (twice a day).
- `notify_on_updates` — notify when a check finds more pending packages than the previous check.

You can also change the interval from the panel, or under Settings → Plugins, gear on NoctMan.

The bar widget can set its own glyph, whether to show the counts, and what a left click does.

## How to update packages

NoctMan only reports updates. To apply them, open the panel, leave the packages you want selected, and start the matching action, or run the same commands yourself.

If every listed package is selected, NoctMan uses the original full upgrade commands:

- Repository packages: `sudo pacman -Syu`
- AUR packages: `yay -Sua`

If some packages are unchecked, NoctMan still runs the full upgrade and ignores only the unchecked names:

- Repository packages: `sudo pacman -Syu --ignore <unchecked names>`
- AUR packages: `yay -Sua --ignore <unchecked names>`

`--ignore` takes a comma-separated list. Pacman and yay keep their confirmation prompts. The plugin never passes `--noconfirm`. Review the list and confirm. After pacman or yay finishes, NoctMan rechecks pacman, then yay.

## How NoctMan updates itself

Self-update is automatic. It replaces the installed plugin files. It does not upgrade system packages and it does not run as root.

On the same occasions NoctMan checks for package updates — when the machine comes online, and on the scheduled check — it also asks the public GitHub API for [LiveDieRepeatDev/NoctMan](https://github.com/LiveDieRepeatDev/NoctMan). The repository is public, so the request is unauthenticated.

1. NoctMan looks up the latest release. If that repository has no release, it uses the latest commit on `main`.
2. It reads the remote `plugin.toml` version and compares it with the installed version.
3. The remote copy is newer when its version is higher, or when the versions match and the remote commit is a descendant of the installed commit. A different commit is not enough. If ancestry cannot be proven, NoctMan does not install. An older remote version is never installed.
4. If a newer copy is available and the plugin directory is writable, `self-update.sh` downloads `https://github.com/LiveDieRepeatDev/NoctMan/archive/<ref>.tar.gz`, checks that the archive is the NoctMan plugin (`caleb/pacman-updates`), copies the files into the installed plugin directory, and keeps a backup under the plugin data directory.
5. NoctMan then notifies you that Noctalia needs a reload to load the new files.

This path is meant for a copy install at `~/.local/share/noctalia/plugins/pacman-updates`. A path source is treated as read-only by Noctalia, so NoctMan leaves those files alone and reports that the install cannot update itself. Update that checkout with git instead.

Clone URL: `https://github.com/LiveDieRepeatDev/NoctMan.git`
