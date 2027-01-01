#!/bin/sh
# Opened from the panel. Starts an interactive pacman upgrade of the selected
# packages so the user can review the list and confirm or decline. Pacman keeps
# its default confirmation prompt; nothing is upgraded unless the user accepts.
# Never passes --noconfirm.

if ! command -v pacman >/dev/null 2>&1; then
	printf '%s\n' "pacman is not available on PATH."
	exec "${SHELL:-/bin/bash}" -l
fi

if ! command -v sudo >/dev/null 2>&1; then
	printf '%s\n' "sudo is not available on PATH; cannot start a system upgrade."
	exec "${SHELL:-/bin/bash}" -l
fi

if [ "$#" -eq 0 ]; then
	printf '%s\n' "No packages selected. Nothing to upgrade."
	exec "${SHELL:-/bin/bash}" -l
fi

for name in "$@"; do
	case "$name" in
		""|-*|*[!A-Za-z0-9@._+:-]*)
			printf '%s\n' "Refusing unsafe package name: $name"
			exec "${SHELL:-/bin/bash}" -l
			;;
	esac
done

printf '%s\n' "Starting interactive pacman for the selected packages."
printf '%s\n' "Review the list, then confirm or cancel."
printf '%s\n' "Nothing is upgraded unless you accept pacman's prompt."
printf '%s\n' ""

sudo pacman -Sy -- "$@"
status=$?

printf '%s\n' ""
printf '%s\n' "pacman exited with status ${status}."
printf '%s\n' "You can keep using this shell, or close the window when you are done."
printf '%s\n' ""

exec "${SHELL:-/bin/bash}" -l
