#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
LUAU=${LUAU:-/tmp/luau-bin/luau}
LUAU_COMPILE=${LUAU_COMPILE:-/tmp/luau-bin/luau-compile}
LUA=${LUA:-lua5.4}

if [ ! -x "$LUAU_COMPILE" ]; then
	echo "luau-compile not found at $LUAU_COMPILE" >&2
	exit 1
fi
if ! command -v "$LUA" >/dev/null 2>&1; then
	echo "lua interpreter not found: $LUA" >&2
	exit 1
fi

echo "== compile plugin scripts =="
for f in \
	"$ROOT/pacman-updates/service.luau" \
	"$ROOT/pacman-updates/widget.luau" \
	"$ROOT/pacman-updates/panel.luau" \
	"$ROOT/pacman-updates/lib/parse.luau" \
	"$ROOT/pacman-updates/lib/route.luau" \
	"$ROOT/pacman-updates/lib/schedule.luau" \
	"$ROOT/pacman-updates/lib/quote.luau"
do
	"$LUAU_COMPILE" "$f" >/dev/null
	echo "compiled $f"
done

echo "== unit tests =="
cd "$ROOT/tests"
"$LUA" test_parse.luau
"$LUA" test_schedule.luau
"$LUA" test_route.luau

echo "== mock terminal pacman action =="
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/pacman" <<'EOF'
#!/bin/sh
echo "MOCK_PACMAN $*"
exit 0
EOF
cat > "$TMP/sudo" <<'EOF'
#!/bin/sh
echo "MOCK_SUDO $*"
# Record args and refuse a silent upgrade.
case " $* " in
	*" --noconfirm "*|*" --noconfirm") echo "refusing --noconfirm" >&2; exit 2 ;;
esac
exec "$@"
EOF
chmod +x "$TMP/pacman" "$TMP/sudo"

# Drive the terminal script without dropping into an interactive shell.
cat > "$TMP/open-pacman-test.sh" <<EOF
#!/bin/sh
PATH="$TMP:\$PATH"
export PATH
# Same body as open-pacman.sh, but exit instead of exec'ing a login shell.
$(sed '/^exec /d' "$ROOT/pacman-updates/open-pacman.sh")
EOF
chmod +x "$TMP/open-pacman-test.sh"
OUT=$("$TMP/open-pacman-test.sh")
echo "$OUT"
echo "$OUT" | grep -q "MOCK_SUDO pacman -Syu"
echo "$OUT" | grep -q "MOCK_PACMAN -Syu"
if grep -E '^[[:space:]]*sudo pacman .*--noconfirm' "$ROOT/pacman-updates/open-pacman.sh"; then
	echo "open-pacman.sh must not pass --noconfirm" >&2
	exit 1
fi
grep -q '^sudo pacman -Syu$' "$ROOT/pacman-updates/open-pacman.sh"

echo "== manifest =="
python3 - <<PY
import tomllib, pathlib, json
root = pathlib.Path("$ROOT/pacman-updates")
manifest = tomllib.loads((root / "plugin.toml").read_text())
assert manifest["id"] == "caleb/pacman-updates"
assert manifest["plugin_api"] == 48
assert manifest["version"] == "1.0.0"
assert any(w["id"] == "widget" for w in manifest["widget"])
assert any(s["id"] == "checker" for s in manifest["service"])
assert any(p["id"] == "panel" for p in manifest["panel"])
interval = next(s for s in manifest["setting"] if s["key"] == "check_interval_hours")
assert interval["default"] == 12
assert interval["min"] == 1
assert interval["max"] == 12
json.loads((root / "translations/en.json").read_text())
print("manifest and translations ok")
PY

echo "all tests passed"
