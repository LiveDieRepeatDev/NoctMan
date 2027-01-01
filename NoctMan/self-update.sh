#!/bin/sh
# Update the installed NoctMan plugin files from the public GitHub repository.
# Unauthenticated fetch. Does not use sudo and does not upgrade system packages.
# Usage: self-update.sh <plugin-dir> <data-dir> <git-ref>

set -eu

PLUGIN_DIR=${1:-}
DATA_DIR=${2:-}
REF=${3:-}

if [ -z "$PLUGIN_DIR" ] || [ -z "$DATA_DIR" ] || [ -z "$REF" ]; then
	printf '%s\n' "usage: self-update.sh <plugin-dir> <data-dir> <git-ref>" >&2
	exit 1
fi

case "$REF" in
	*[!A-Za-z0-9._/-]*)
		printf '%s\n' "Refusing unsafe git ref: $REF" >&2
		exit 1
		;;
esac

if [ ! -d "$PLUGIN_DIR" ]; then
	printf '%s\n' "Plugin directory is missing: $PLUGIN_DIR" >&2
	exit 1
fi

if [ ! -w "$PLUGIN_DIR" ]; then
	printf '%s\n' "Plugin directory is not writable: $PLUGIN_DIR" >&2
	printf '%s\n' "Copy installs under ~/.local/share/noctalia/plugins/NoctMan can self-update." >&2
	printf '%s\n' "Path sources and Noctalia-managed git caches need a checkout or source update instead." >&2
	exit 1
fi

if ! command -v tar >/dev/null 2>&1; then
	printf '%s\n' "tar is required to unpack the NoctMan archive." >&2
	exit 1
fi

download() {
	url=$1
	dest=$2
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL -A "NoctMan-self-update" -o "$dest" "$url"
		return $?
	fi
	if command -v wget >/dev/null 2>&1; then
		wget -q -O "$dest" "$url"
		return $?
	fi
	printf '%s\n' "curl or wget is required to download NoctMan." >&2
	return 1
}

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

ARCHIVE="$WORKDIR/noctman.tar.gz"
URL="https://github.com/LiveDieRepeatDev/NoctMan/archive/${REF}.tar.gz"

printf '%s\n' "Downloading NoctMan ${REF} from GitHub…"
download "$URL" "$ARCHIVE"

tar -tzf "$ARCHIVE" >/dev/null
tar -xzf "$ARCHIVE" -C "$WORKDIR"

SRC=""
for candidate in "$WORKDIR"/*/NoctMan; do
	if [ -f "$candidate/plugin.toml" ]; then
		SRC=$candidate
		break
	fi
done

if [ -z "$SRC" ]; then
	printf '%s\n' "Downloaded archive does not contain the NoctMan plugin folder." >&2
	exit 1
fi

if ! grep -q '^id = "caleb/pacman-updates"' "$SRC/plugin.toml"; then
	printf '%s\n' "Downloaded plugin.toml does not match NoctMan." >&2
	exit 1
fi

if ! grep -q '^name = "NoctMan"' "$SRC/plugin.toml"; then
	printf '%s\n' "Downloaded plugin.toml is not named NoctMan." >&2
	exit 1
fi

BACKUP="$DATA_DIR/self-update-backup"
rm -rf "$BACKUP"
mkdir -p "$BACKUP" "$DATA_DIR"
cp -a "$PLUGIN_DIR"/. "$BACKUP"/

# Replace plugin files from the verified archive folder.
cp -a "$SRC"/. "$PLUGIN_DIR"/

# Drop files this release no longer ships.
for obsolete in aur-widget.luau aur-panel.luau; do
	if [ -f "$PLUGIN_DIR/$obsolete" ] && [ ! -f "$SRC/$obsolete" ]; then
		rm -f "$PLUGIN_DIR/$obsolete"
	fi
done

printf '%s\n' "$REF" > "$DATA_DIR/installed-commit"
printf '%s\n' "NoctMan plugin files updated to ${REF}."
printf '%s\n' "Reload Noctalia if the bar does not pick up the new files."
