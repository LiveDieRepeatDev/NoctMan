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
	"$ROOT/pacman-updates/lib/aur.luau" \
	"$ROOT/pacman-updates/lib/activity.luau" \
	"$ROOT/pacman-updates/lib/route.luau" \
	"$ROOT/pacman-updates/lib/schedule.luau" \
	"$ROOT/pacman-updates/lib/quote.luau" \
	"$ROOT/pacman-updates/lib/pipeline.luau" \
	"$ROOT/pacman-updates/lib/select.luau" \
	"$ROOT/pacman-updates/lib/launch.luau" \
	"$ROOT/pacman-updates/lib/selfupdate.luau" \
	"$ROOT/pacman-updates/lib/display.luau"
do
	"$LUAU_COMPILE" "$f" >/dev/null
	echo "compiled $f"
done

echo "== unit tests =="
cd "$ROOT/tests"
"$LUA" test_parse.luau
"$LUA" test_aur.luau
"$LUA" test_activity.luau
"$LUA" test_schedule.luau
"$LUA" test_route.luau
"$LUA" test_pipeline.luau
"$LUA" test_select.luau
"$LUA" test_selfupdate.luau
"$LUA" test_display.luau

echo "== sequential check order in the service =="
python3 - <<PY
from pathlib import Path
text = Path("$ROOT/pacman-updates/service.luau").read_text()
assert 'noctalia.runAsync({ "checkupdates" }' in text, "service must run checkupdates"
assert 'noctalia.runAsync({ "yay", "-Qu"' in text, "service must run yay -Qu"
# Yay starts only from startAurCheck, which requires pipeline.pacmanFinished.
start = text.find("local function startAurCheck()")
run_aur = text.find("runAurCheck = function()")
run_checks = text.find("local function runChecks()")
consider = text.find("local function considerChecks(")
assert start != -1 and run_aur != -1 and run_checks != -1 and consider != -1
start_body = text[start:run_aur]
run_aur_body = text[run_aur:run_checks]
run_checks_body = text[run_checks:consider]
consider_body = text[consider:text.find("local function githubHeaders")]
assert "pipeline.pacmanFinished" in start_body
assert "runAurCheck()" in start_body
assert 'noctalia.runAsync({ "yay", "-Qu"' in run_aur_body
assert 'noctalia.runAsync({ "checkupdates" }' in run_checks_body
assert "startAurCheck()" in run_checks_body
assert "runAurCheck()" not in run_checks_body
assert "runChecks()" in consider_body
assert "considerAurCheck" not in text
assert "considerBoth" not in text
# A later AUR retry may call runAurCheck, but only after startAurRetry,
# which requires the pacman check to have already finished.
retry_at = consider_body.find("runAurCheck()")
if retry_at != -1:
    assert "pipeline.startAurRetry" in consider_body
    assert consider_body.find("pipeline.startAurRetry") < retry_at
print("service sequential order ok")
PY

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
IGNORE_OUT=$("$TMP/open-pacman-test.sh" --ignore pacman)
echo "$IGNORE_OUT"
echo "$IGNORE_OUT" | grep -q "MOCK_SUDO pacman -Syu --ignore pacman"
echo "$IGNORE_OUT" | grep -q "MOCK_PACMAN -Syu --ignore pacman"
if grep -E 'pacman -Sy --' "$ROOT/pacman-updates/open-pacman.sh"; then
	echo "open-pacman.sh must not use a partial pacman -Sy install" >&2
	exit 1
fi
if grep -E '^[[:space:]]*sudo pacman .*--noconfirm' "$ROOT/pacman-updates/open-pacman.sh"; then
	echo "open-pacman.sh must not pass --noconfirm" >&2
	exit 1
fi
grep -q 'sudo pacman -Syu$' "$ROOT/pacman-updates/open-pacman.sh"
grep -q 'sudo pacman -Syu --ignore "\$ignore"' "$ROOT/pacman-updates/open-pacman.sh"

echo "== mock terminal yay action =="
cat > "$TMP/yay" <<'EOF'
#!/bin/sh
echo "MOCK_YAY $*"
case " $* " in
	*" --noconfirm "*|*" --noconfirm") echo "refusing --noconfirm" >&2; exit 2 ;;
esac
exit 0
EOF
chmod +x "$TMP/yay"
cat > "$TMP/open-yay-test.sh" <<EOF
#!/bin/sh
PATH="$TMP:\$PATH"
export PATH
$(sed '/^exec /d' "$ROOT/pacman-updates/open-yay.sh")
EOF
chmod +x "$TMP/open-yay-test.sh"
YAY_OUT=$("$TMP/open-yay-test.sh")
echo "$YAY_OUT"
echo "$YAY_OUT" | grep -q "MOCK_YAY -Sua"
YAY_IGNORE=$("$TMP/open-yay-test.sh" --ignore google-chrome)
echo "$YAY_IGNORE"
echo "$YAY_IGNORE" | grep -q "MOCK_YAY -Sua --ignore google-chrome"
if grep -E 'yay -S --' "$ROOT/pacman-updates/open-yay.sh"; then
	echo "open-yay.sh must not use yay -S with selected names" >&2
	exit 1
fi
if grep -E '^[[:space:]]*yay .*--noconfirm' "$ROOT/pacman-updates/open-yay.sh"; then
	echo "open-yay.sh must not pass --noconfirm" >&2
	exit 1
fi
grep -q 'yay -Sua$' "$ROOT/pacman-updates/open-yay.sh"
grep -q 'yay -Sua --ignore "\$ignore"' "$ROOT/pacman-updates/open-yay.sh"

echo "== mock sequential both action =="
cat > "$TMP/open-both-test.sh" <<EOF
#!/bin/sh
PATH="$TMP:\$PATH"
export PATH
$(sed '/^exec /d' "$ROOT/pacman-updates/open-both.sh")
EOF
chmod +x "$TMP/open-both-test.sh"
BOTH_OUT=$("$TMP/open-both-test.sh")
echo "$BOTH_OUT"
echo "$BOTH_OUT" | grep -q "MOCK_SUDO pacman -Syu"
echo "$BOTH_OUT" | grep -q "MOCK_YAY -Sua"
BOTH_IGNORE=$("$TMP/open-both-test.sh" pacman google-chrome)
echo "$BOTH_IGNORE"
echo "$BOTH_IGNORE" | grep -q "MOCK_SUDO pacman -Syu --ignore pacman"
echo "$BOTH_IGNORE" | grep -q "MOCK_YAY -Sua --ignore google-chrome"
python3 - <<PY
text = """$BOTH_OUT"""
assert text.find("MOCK_PACMAN") < text.find("MOCK_YAY"), "both must run pacman before yay"
print("both order ok")
PY
if grep -E '^[[:space:]]*(sudo pacman|yay) .*--noconfirm' "$ROOT/pacman-updates/open-both.sh"; then
	echo "open-both.sh must not pass --noconfirm" >&2
	exit 1
fi

echo "== background checks never run pacman -Sy as root =="
if grep -n 'pacman -Sy' "$ROOT/pacman-updates/service.luau" | grep -v 'Never runs pacman -Sy'; then
	echo "service.luau must not run pacman -Sy" >&2
	exit 1
fi

echo "== zero-count glyph =="
grep -q 'barWidget.setGlyph("square-check")' "$ROOT/pacman-updates/widget.luau"
if grep -n 'setText(showCount and "0"' "$ROOT/pacman-updates/widget.luau"; then
	echo "widget.luau must not show a 0 count" >&2
	exit 1
fi
if [ -f "$ROOT/pacman-updates/aur-widget.luau" ]; then
	echo "separate AUR widget must be removed" >&2
	exit 1
fi

echo "== self-update script stays unprivileged =="
if grep -E '^[[:space:]]*sudo[[:space:]]' "$ROOT/pacman-updates/self-update.sh"; then
	echo "self-update.sh must not use sudo" >&2
	exit 1
fi
grep -q 'https://github.com/LiveDieRepeatDev/NoctMan/archive/' "$ROOT/pacman-updates/self-update.sh"
grep -q 'LiveDieRepeatDev/NoctMan' "$ROOT/README.md"
grep -q 'https://github.com/LiveDieRepeatDev/NoctMan.git' "$ROOT/README.md"
if grep -q 'Update NoctMan' "$ROOT/pacman-updates/panel.luau" "$ROOT/pacman-updates/translations/en.json"; then
	echo "self-update must be automatic, without an Update NoctMan button" >&2
	exit 1
fi
grep -q 'applySelfUpdate()' "$ROOT/pacman-updates/service.luau"
grep -q 'shouldInstall' "$ROOT/pacman-updates/service.luau"

echo "== refuse self-update downgrade =="
DOWN=$(mktemp -d)
mkdir -p "$DOWN/plugin" "$DOWN/data" "$DOWN/src/NoctMan-old/pacman-updates"
cp -a "$ROOT/pacman-updates"/. "$DOWN/plugin/"
printf '%s\n' 'id = "caleb/pacman-updates"' 'name = "NoctMan"' 'version = "1.1.1"' > "$DOWN/src/NoctMan-old/pacman-updates/plugin.toml"
tar -czf "$DOWN/old.tar.gz" -C "$DOWN/src" NoctMan-old
if NOCTMAN_SELF_UPDATE_ARCHIVE="$DOWN/old.tar.gz" sh "$ROOT/pacman-updates/self-update.sh" "$DOWN/plugin" "$DOWN/data" "old"; then
	echo "self-update must refuse a downgrade" >&2
	rm -rf "$DOWN"
	exit 1
fi
grep -q '^version = "1.2.2"' "$DOWN/plugin/plugin.toml"
rm -rf "$DOWN"

echo "== refuse same-version older or unrelated commit =="
SAME=$(mktemp -d)
mkdir -p "$SAME/plugin" "$SAME/data" "$SAME/src/NoctMan-same/pacman-updates"
cp -a "$ROOT/pacman-updates"/. "$SAME/plugin/"
printf '%s\n' 'id = "caleb/pacman-updates"' 'name = "NoctMan"' 'version = "1.2.2"' > "$SAME/src/NoctMan-same/pacman-updates/plugin.toml"
tar -czf "$SAME/same.tar.gz" -C "$SAME/src" NoctMan-same
printf '%s\n' "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" > "$SAME/data/installed-commit"
printf '%s\n' '{"status":"behind","ahead_by":0,"behind_by":2}' > "$SAME/behind.json"
if NOCTMAN_SELF_UPDATE_ARCHIVE="$SAME/same.tar.gz" NOCTMAN_SELF_UPDATE_COMPARE="$SAME/behind.json" \
	sh "$ROOT/pacman-updates/self-update.sh" "$SAME/plugin" "$SAME/data" "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"; then
	echo "self-update must refuse a same-version older commit" >&2
	rm -rf "$SAME"
	exit 1
fi
printf '%s\n' '{"status":"diverged","ahead_by":1,"behind_by":1}' > "$SAME/diverged.json"
if NOCTMAN_SELF_UPDATE_ARCHIVE="$SAME/same.tar.gz" NOCTMAN_SELF_UPDATE_COMPARE="$SAME/diverged.json" \
	sh "$ROOT/pacman-updates/self-update.sh" "$SAME/plugin" "$SAME/data" "cccccccccccccccccccccccccccccccccccccccc"; then
	echo "self-update must refuse a same-version unrelated commit" >&2
	rm -rf "$SAME"
	exit 1
fi
grep -q '^version = "1.2.2"' "$SAME/plugin/plugin.toml"
rm -rf "$SAME"

echo "== compact compare JSON accepts a descendant =="
COMPACT=$(mktemp -d)
mkdir -p "$COMPACT/plugin" "$COMPACT/data" "$COMPACT/src/NoctMan-same/pacman-updates"
cp -a "$ROOT/pacman-updates"/. "$COMPACT/plugin/"
printf '%s\n' 'id = "caleb/pacman-updates"' 'name = "NoctMan"' 'version = "1.2.2"' > "$COMPACT/src/NoctMan-same/pacman-updates/plugin.toml"
printf '%s\n' 'marker=new' > "$COMPACT/src/NoctMan-same/pacman-updates/marker.txt"
tar -czf "$COMPACT/same.tar.gz" -C "$COMPACT/src" NoctMan-same
printf '%s\n' "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" > "$COMPACT/data/installed-commit"
printf '%s\n' '{"status":"ahead","ahead_by":1,"behind_by":0,"files":[{"filename":"pacman-updates/plugin.toml","status":"modified"}]}' > "$COMPACT/ahead.json"
NOCTMAN_SELF_UPDATE_ARCHIVE="$COMPACT/same.tar.gz" NOCTMAN_SELF_UPDATE_COMPARE="$COMPACT/ahead.json" \
	sh "$ROOT/pacman-updates/self-update.sh" "$COMPACT/plugin" "$COMPACT/data" "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
grep -q 'marker=new' "$COMPACT/plugin/marker.txt"
rm -rf "$COMPACT"

echo "== failed copy restores the backup =="
RESTORE=$(mktemp -d)
mkdir -p "$RESTORE/plugin" "$RESTORE/data" "$RESTORE/bin" "$RESTORE/src/NoctMan-new/pacman-updates"
printf '%s\n' 'old' > "$RESTORE/plugin/marker.txt"
printf '%s\n' 'id = "caleb/pacman-updates"' 'name = "NoctMan"' 'version = "1.2.0"' > "$RESTORE/plugin/plugin.toml"
printf '%s\n' 'id = "caleb/pacman-updates"' 'name = "NoctMan"' 'version = "1.3.0"' > "$RESTORE/src/NoctMan-new/pacman-updates/plugin.toml"
printf '%s\n' 'new' > "$RESTORE/src/NoctMan-new/pacman-updates/marker.txt"
tar -czf "$RESTORE/new.tar.gz" -C "$RESTORE/src" NoctMan-new
REAL_CP=$(command -v cp)
cat > "$RESTORE/bin/cp" <<EOF
#!/bin/sh
dest=
for arg in "\$@"; do
	dest=\$arg
done
case "\$dest" in
	"$RESTORE/plugin"|"$RESTORE/plugin"/)
		case " \$* " in
			*self-update-backup*) exec "$REAL_CP" "\$@" ;;
		esac
		echo "simulated copy failure" >&2
		exit 1
		;;
esac
exec "$REAL_CP" "\$@"
EOF
chmod +x "$RESTORE/bin/cp"
if PATH="$RESTORE/bin:$PATH" NOCTMAN_SELF_UPDATE_ARCHIVE="$RESTORE/new.tar.gz" \
	sh "$ROOT/pacman-updates/self-update.sh" "$RESTORE/plugin" "$RESTORE/data" "cccccccccccccccccccccccccccccccccccccccc"; then
	echo "broken copy should fail" >&2
	rm -rf "$RESTORE"
	exit 1
fi
grep -q '^old$' "$RESTORE/plugin/marker.txt"
grep -q '^version = "1.2.0"' "$RESTORE/plugin/plugin.toml"
rm -rf "$RESTORE"

echo "== failed restore does not erase the plugin =="
KEEP=$(mktemp -d)
mkdir -p "$KEEP/plugin" "$KEEP/data" "$KEEP/bin" "$KEEP/src/NoctMan-new/pacman-updates"
printf '%s\n' 'old' > "$KEEP/plugin/marker.txt"
printf '%s\n' 'id = "caleb/pacman-updates"' 'name = "NoctMan"' 'version = "1.2.0"' > "$KEEP/plugin/plugin.toml"
printf '%s\n' 'id = "caleb/pacman-updates"' 'name = "NoctMan"' 'version = "1.3.0"' > "$KEEP/src/NoctMan-new/pacman-updates/plugin.toml"
tar -czf "$KEEP/new.tar.gz" -C "$KEEP/src" NoctMan-new
REAL_CP=$(command -v cp)
cat > "$KEEP/bin/cp" <<EOF
#!/bin/sh
dest=
for arg in "\$@"; do
	dest=\$arg
done
case "\$dest" in
	"$KEEP/plugin"|"$KEEP/plugin"/)
		echo "simulated copy failure" >&2
		exit 1
		;;
esac
exec "$REAL_CP" "\$@"
EOF
chmod +x "$KEEP/bin/cp"
KEEP_OUT=$(PATH="$KEEP/bin:$PATH" NOCTMAN_SELF_UPDATE_ARCHIVE="$KEEP/new.tar.gz" \
	sh "$ROOT/pacman-updates/self-update.sh" "$KEEP/plugin" "$KEEP/data" "dddddddddddddddddddddddddddddddddddddddd" 2>&1 || true)
echo "$KEEP_OUT"
echo "$KEEP_OUT" | grep -q "Could not restore the previous NoctMan files"
if echo "$KEEP_OUT" | grep -q "Restored the previous NoctMan files"; then
	echo "failed restore must not report success" >&2
	rm -rf "$KEEP"
	exit 1
fi
test -d "$KEEP/plugin"
test -f "$KEEP/plugin/plugin.toml"
test -d "$KEEP/data/self-update-backup"
grep -q '^old$' "$KEEP/data/self-update-backup/marker.txt"
rm -rf "$KEEP"

echo "== manifest =="
python3 - <<PY
import tomllib, pathlib, json
root = pathlib.Path("$ROOT/pacman-updates")
manifest = tomllib.loads((root / "plugin.toml").read_text())
assert manifest["id"] == "caleb/pacman-updates"
assert manifest["name"] == "NoctMan"
assert manifest["plugin_api"] == 48
assert manifest["version"] == "1.2.2"
assert len(manifest["widget"]) == 1
assert manifest["widget"][0]["id"] == "widget"
assert not any(w["id"] == "aur" for w in manifest["widget"])
assert any(s["id"] == "checker" for s in manifest["service"])
assert len(manifest["panel"]) == 1
assert manifest["panel"][0]["id"] == "panel"
interval = next(s for s in manifest["setting"] if s["key"] == "check_interval_hours")
assert interval["default"] == 12
assert interval["min"] == 1
assert interval["max"] == 12
translations = json.loads((root / "translations/en.json").read_text())
assert translations["title"] == "NoctMan"
assert translations["panel.title"] == "NoctMan"
assert translations["notify.updates.title"] == "NoctMan"
assert translations["panel.select_all"] == "Select all"
catalog = tomllib.loads(pathlib.Path("$ROOT/catalog.toml").read_text())
assert catalog["plugin"][0]["id"] == "caleb/pacman-updates"
assert catalog["plugin"][0]["name"] == "NoctMan"
assert catalog["plugin"][0]["version"] == manifest["version"]
assert catalog["plugin"][0]["plugin_api"] == manifest["plugin_api"]
assert (pathlib.Path("$ROOT") / "pacman-updates" / "plugin.toml").is_file()
print("manifest and translations ok")
PY

echo "all tests passed"
