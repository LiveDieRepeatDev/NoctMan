#!/bin/sh
# Opened from the bar/panel terminal action. Starts an interactive full upgrade
# so the user can review the package list and confirm or decline. Pacman keeps
# its default confirmation prompt; the upgrade runs only if the user accepts it.

if ! command -v pacman >/dev/null 2>&1; then
	printf '%s\n' "pacman is not available on PATH."
	exec "${SHELL:-/bin/bash}" -l
fi

if ! command -v sudo >/dev/null 2>&1; then
	printf '%s\n' "sudo is not available on PATH; cannot start a system upgrade."
	exec "${SHELL:-/bin/bash}" -l
fi

printf '%s\n' "Starting interactive pacman. Review the package list, then confirm or cancel."
printf '%s\n' "Nothing is upgraded unless you accept pacman's prompt."
printf '%s\n' ""

sudo pacman -Syu
status=$?

printf '%s\n' ""
printf '%s\n' "pacman exited with status ${status}."
printf '%s\n' "You can keep using this shell, or close the window when you are done."
printf '%s\n' ""

exec "${SHELL:-/bin/bash}" -l
