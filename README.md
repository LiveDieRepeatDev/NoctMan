<p align="center">
  <img src="noctman-logo.png" alt="NoctMan" width="180">
</p>

# NoctMan

NoctMan is a Noctalia plugin that shows pending Arch updates on the bar. It never installs or upgrades packages on its own.

Requires Noctalia plugin API 48 or newer (Noctalia v5.5.0+).

The product name is **NoctMan**. The plugin folder in this repository is `NoctMan`. Noctalia still identifies the plugin by the internal id `caleb/pacman-updates`. Config keys and widget types below must stay exact.

## What it does

NoctMan adds two bar icons:

- The pacman icon counts official-repository updates with `checkupdates`.
- The AUR icon counts AUR updates with `yay`, then drops every package that pacman already lists.

Each icon shows the update count, a hover tooltip, and a panel. When the count is 0, the icon becomes `square-check` (a box with a check) and does not show a 0.

Checks run when the machine comes online, at least twice a day while Noctalia is running, and again after pacman or yay finishes an update. Offline checks wait until connectivity returns.

If `yay` is missing, the AUR icon shows an error. The pacman icon keeps working.

## Requirements

```sh
sudo pacman -S pacman-contrib yay
```

- `checkupdates` on `PATH` for the pacman icon
- `yay` on `PATH` for the AUR icon
- A terminal emulator for the upgrade actions (`$TERMINAL`, or Noctalia’s usual discovery)
- `sudo` when you start a pacman upgrade

## Install

Clone this repository and copy the plugin folder into Noctalia’s local plugin directory:

```sh
git clone https://github.com/calebwarta-dev/NoctMan.git
cd NoctMan
mkdir -p ~/.local/share/noctalia/plugins
cp -a NoctMan ~/.local/share/noctalia/plugins/NoctMan
```

If you already have a checkout, run the `mkdir` and `cp` commands from the repository root, which contains the `NoctMan/` plugin folder.

If `XDG_DATA_HOME` is set, use `$XDG_DATA_HOME/noctalia/plugins/` instead.

Enable NoctMan and add both bar icons. In Settings → Plugins the plugin appears as NoctMan. To configure it by hand, put this in `~/.config/noctalia/config.toml`. The values `caleb/pacman-updates`, `caleb/pacman-updates:widget`, and `caleb/pacman-updates:aur` are internal ids and must stay exact. The widget instance names `noctman` and `noctman-aur` are yours to choose:

```toml
[plugins]
enabled = ["caleb/pacman-updates"]

[widget.noctman]
type = "caleb/pacman-updates:widget"

[widget.noctman-aur]
type = "caleb/pacman-updates:aur"

[bar.default]
# Keep your existing widgets; add these where you want them.
end = ["noctman", "noctman-aur"]
```

You can also point Noctalia at this checkout. The path must be the repository root, which contains the `NoctMan` plugin folder:

```sh
noctalia msg plugins source add noctman path /absolute/path/to/NoctMan
noctalia msg plugins enable caleb/pacman-updates
```

Reload Noctalia, or run `noctalia msg config reload` if your build uses that command. Confirm with `noctalia msg plugins list`.

Install with the copy or path-source steps above. A Noctalia git source looks up a plugin folder from the internal id, so it would look for `pacman-updates/` rather than `NoctMan/`.

## The two bar icons

**Pacman icon** — type `caleb/pacman-updates:widget`

- Shows the repository update count from `checkupdates`.
- Left click opens the pacman panel. Right click checks now.
- The panel can change the interval, check now, or start `sudo pacman -Syu` in a terminal. Pacman asks you to confirm. Nothing is upgraded unless you accept that prompt.

**AUR icon** — type `caleb/pacman-updates:aur`

- Runs `yay -Qu`, then removes any package whose name is already in the pacman update list. What remains is AUR-only packages, or packages installed with yay that pacman is not already listing.
- Left click opens the AUR panel. Right click checks now.
- The panel can change the interval, check now, or start `yay -Sua` in a terminal. Nothing is upgraded unless you accept yay’s prompt.

## Settings

These keys live under the internal plugin id:

```toml
[plugin_settings."caleb/pacman-updates"]
check_interval_hours = 12
notify_on_updates = false
```

- `check_interval_hours` — 1 to 12. Default 12 (twice a day). Shared by both icons.
- `notify_on_updates` — notify when a check finds more pending packages than the previous check.

You can also change the interval from either panel, or under Settings → Plugins, gear on NoctMan.

Each bar icon can set its own glyph, whether to show the count, and what a left click does.

## How to update

NoctMan only reports updates. To apply them, open the matching panel and start the upgrade, or run the same commands yourself:

- Repository packages: `sudo pacman -Syu`
- AUR packages: `yay -Sua`

Review the list and confirm. After pacman or yay finishes, NoctMan rechecks both icons.
