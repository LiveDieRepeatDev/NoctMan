#!/bin/sh
# Opened from the panel. Starts an interactive full system upgrade.
# Unchecked packages are passed with --ignore. Pacman keeps its confirmation
# prompt. Never passes --noconfirm.

if ! command -v pacman >/dev/null 2>&1; then
	printf '%s\n' "pacman is not available on PATH."
	exec "${SHELL:-/bin/bash}" -l
fi

if ! command -v sudo >/dev/null 2>&1; then
	printf '%s\n' "sudo is not available on PATH; cannot start a system upgrade."
	exec "${SHELL:-/bin/bash}" -l
fi

ignore=""
if [ "$#" -gt 0 ]; then
	if [ "$1" != "--ignore" ] || [ "$#" -ne 2 ]; then
		printf '%s\n' "Usage: open-pacman.sh [--ignore pkg1,pkg2]"
		exec "${SHELL:-/bin/bash}" -l
	fi
	ignore=$2
	oldifs=$IFS
	IFS=,
	for name in $ignore; do
		case "$name" in
			""|-*|*[!A-Za-z0-9@._+:-]*)
				IFS=$oldifs
				printf '%s\n' "Refusing unsafe package name: $name"
				exec "${SHELL:-/bin/bash}" -l
				;;
		esac
	done
	IFS=$oldifs
fi

printf '%s\n' "Starting interactive pacman. Review the package list, then confirm or cancel."
printf '%s\n' "Nothing is upgraded unless you accept pacman's prompt."
if [ -n "$ignore" ]; then
	printf '%s\n' "Ignoring unchecked packages: $ignore"
fi
printf '%s\n' ""

if [ -n "$ignore" ]; then
	sudo pacman -Syu --ignore "$ignore"
else
	sudo pacman -Syu
fi
status=$?

printf '%s\n' ""
printf '%s\n' "pacman exited with status ${status}."
printf '%s\n' "You can keep using this shell, or close the window when you are done."
printf '%s\n' ""

exec "${SHELL:-/bin/bash}" -l
