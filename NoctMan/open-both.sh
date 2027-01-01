#!/bin/sh
# Sequential interactive full upgrades: pacman first, then yay.
# Each step keeps its confirmation prompt. yay starts only after pacman exits
# successfully. Unchecked names are passed with --ignore. Never --noconfirm.
# Usage: open-both.sh [pacman-ignore-csv] [aur-ignore-csv]
# An empty or omitted ignore list means every package on that side is selected.

pacman_ignore=${1:-}
aur_ignore=${2:-}

validate_ignore() {
	list=$1
	[ -n "$list" ] || return 0
	oldifs=$IFS
	IFS=,
	for name in $list; do
		case "$name" in
			""|-*|*[!A-Za-z0-9@._+:-]*)
				IFS=$oldifs
				printf '%s\n' "Refusing unsafe package name: $name"
				return 1
				;;
		esac
	done
	IFS=$oldifs
	return 0
}

if ! validate_ignore "$pacman_ignore" || ! validate_ignore "$aur_ignore"; then
	exec "${SHELL:-/bin/bash}" -l
fi

if ! command -v pacman >/dev/null 2>&1; then
	printf '%s\n' "pacman is not available on PATH."
	exec "${SHELL:-/bin/bash}" -l
fi

if ! command -v sudo >/dev/null 2>&1; then
	printf '%s\n' "sudo is not available on PATH; cannot start a system upgrade."
	exec "${SHELL:-/bin/bash}" -l
fi

if ! command -v yay >/dev/null 2>&1; then
	printf '%s\n' "yay is not available on PATH."
	exec "${SHELL:-/bin/bash}" -l
fi

printf '%s\n' "Step 1 of 2: interactive pacman system upgrade."
printf '%s\n' "Review the list, then confirm or cancel."
printf '%s\n' "Nothing is upgraded unless you accept pacman's prompt."
if [ -n "$pacman_ignore" ]; then
	printf '%s\n' "Ignoring unchecked packages: $pacman_ignore"
fi
printf '%s\n' ""

if [ -n "$pacman_ignore" ]; then
	sudo pacman -Syu --ignore "$pacman_ignore"
else
	sudo pacman -Syu
fi
pacman_status=$?

printf '%s\n' ""
printf '%s\n' "pacman exited with status ${pacman_status}."

if [ "$pacman_status" -ne 0 ]; then
	printf '%s\n' "Skipping the AUR step because pacman did not finish successfully."
	printf '%s\n' ""
	exec "${SHELL:-/bin/bash}" -l
fi

printf '%s\n' "Step 2 of 2: interactive yay AUR upgrade."
printf '%s\n' "Review the list, then confirm or cancel."
printf '%s\n' "Nothing is upgraded unless you accept yay's prompt."
if [ -n "$aur_ignore" ]; then
	printf '%s\n' "Ignoring unchecked packages: $aur_ignore"
fi
printf '%s\n' ""

if [ -n "$aur_ignore" ]; then
	yay -Sua --ignore "$aur_ignore"
else
	yay -Sua
fi
yay_status=$?

printf '%s\n' ""
printf '%s\n' "yay exited with status ${yay_status}."
printf '%s\n' "You can keep using this shell, or close the window when you are done."
printf '%s\n' ""

exec "${SHELL:-/bin/bash}" -l
