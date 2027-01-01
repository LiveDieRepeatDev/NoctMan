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
	printf '%s\n' "Copy installs under ~/.local/share/noctalia/plugins/pacman-updates can self-update." >&2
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

parse_version() {
	file=$1
	sed -n 's/^version = "\([^"]*\)".*/\1/p' "$file" | head -n 1
}

# Prints -1, 0, or 1 for left compared with right.
compare_version() {
	left=$1
	right=$2
	oldifs=$IFS
	IFS=.
	set -- $left
	l1=${1:-0}
	l2=${2:-0}
	l3=${3:-0}
	set -- $right
	r1=${1:-0}
	r2=${2:-0}
	r3=${3:-0}
	IFS=$oldifs
	if [ "$l1" -gt "$r1" ]; then echo 1; return; fi
	if [ "$l1" -lt "$r1" ]; then echo -1; return; fi
	if [ "$l2" -gt "$r2" ]; then echo 1; return; fi
	if [ "$l2" -lt "$r2" ]; then echo -1; return; fi
	if [ "$l3" -gt "$r3" ]; then echo 1; return; fi
	if [ "$l3" -lt "$r3" ]; then echo -1; return; fi
	echo 0
}

WORKDIR=$(mktemp -d)
BACKUP="$DATA_DIR/self-update-backup"
BACKUP_READY=0

cleanup() {
	status=$?
	trap - EXIT
	if [ "$status" -ne 0 ] && [ "$BACKUP_READY" = 1 ] && [ -d "$BACKUP" ]; then
		# Copy the backup over the install. Do not delete the plugin directory
		# first: the backup is the only known-good copy.
		if cp -a "$BACKUP"/. "$PLUGIN_DIR"/; then
			printf '%s\n' "Restored the previous NoctMan files after a failed update." >&2
		else
			printf '%s\n' "Could not restore the previous NoctMan files. The backup is still at ${BACKUP}." >&2
		fi
	fi
	rm -rf "$WORKDIR"
	exit "$status"
}
trap cleanup EXIT

ARCHIVE="$WORKDIR/noctman.tar.gz"
URL="https://github.com/LiveDieRepeatDev/NoctMan/archive/${REF}.tar.gz"

if [ -n "${NOCTMAN_SELF_UPDATE_ARCHIVE:-}" ]; then
	cp "$NOCTMAN_SELF_UPDATE_ARCHIVE" "$ARCHIVE"
else
	printf '%s\n' "Downloading NoctMan ${REF} from GitHub…"
	download "$URL" "$ARCHIVE"
fi

tar -tzf "$ARCHIVE" >/dev/null
tar -xzf "$ARCHIVE" -C "$WORKDIR"

SRC=""
for candidate in "$WORKDIR"/*/pacman-updates "$WORKDIR"/*/NoctMan; do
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

INSTALLED_VERSION=$(parse_version "$PLUGIN_DIR/plugin.toml")
REMOTE_VERSION=$(parse_version "$SRC/plugin.toml")
if [ -n "$INSTALLED_VERSION" ] && [ -n "$REMOTE_VERSION" ]; then
	CMP=$(compare_version "$REMOTE_VERSION" "$INSTALLED_VERSION")
	if [ "$CMP" -lt 0 ]; then
		printf '%s\n' "Refusing to downgrade NoctMan from ${INSTALLED_VERSION} to ${REMOTE_VERSION}." >&2
		exit 1
	fi
	if [ "$CMP" -eq 0 ]; then
		INSTALLED_COMMIT=""
		if [ -f "$DATA_DIR/installed-commit" ]; then
			INSTALLED_COMMIT=$(tr -d '[:space:]' < "$DATA_DIR/installed-commit")
		fi
		if [ -z "$INSTALLED_COMMIT" ]; then
			printf '%s\n' "Refusing same-version update: installed commit is unknown, so ancestry cannot be proven." >&2
			exit 1
		fi
		COMPARE_JSON="$WORKDIR/compare.json"
		COMPARE_URL="https://api.github.com/repos/LiveDieRepeatDev/NoctMan/compare/${INSTALLED_COMMIT}...${REF}"
		if [ -n "${NOCTMAN_SELF_UPDATE_COMPARE:-}" ]; then
			cp "$NOCTMAN_SELF_UPDATE_COMPARE" "$COMPARE_JSON"
		elif ! download "$COMPARE_URL" "$COMPARE_JSON"; then
			printf '%s\n' "Refusing same-version update: could not prove the remote commit is a descendant." >&2
			exit 1
		fi
		# Drop the files array first so a per-file status cannot win on one compact line.
		STATUS=$(tr -d '\n' < "$COMPARE_JSON" | sed 's/"files"[[:space:]]*:.*//' | sed -n 's/.*"status"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
		if [ "$STATUS" != "ahead" ]; then
			printf '%s\n' "Refusing same-version update: remote commit is not a descendant of ${INSTALLED_COMMIT}." >&2
			exit 1
		fi
	fi
fi

rm -rf "$BACKUP"
mkdir -p "$BACKUP" "$DATA_DIR"
cp -a "$PLUGIN_DIR"/. "$BACKUP"/
BACKUP_READY=1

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
