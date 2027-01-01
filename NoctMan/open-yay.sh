#!/bin/sh
# Opened from the panel. Starts an interactive yay upgrade of the selected AUR
# packages so the user can review the list and confirm or decline.
# Never passes --noconfirm and never starts this upgrade on its own.

if ! command -v yay >/dev/null 2>&1; then
	printf '%s\n' "yay is not available on PATH."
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

printf '%s\n' "Starting interactive yay for the selected AUR packages."
printf '%s\n' "Review the list, then confirm or cancel."
printf '%s\n' "Nothing is upgraded unless you accept yay's prompt."
printf '%s\n' ""

yay -S -- "$@"
status=$?

printf '%s\n' ""
printf '%s\n' "yay exited with status ${status}."
printf '%s\n' "You can keep using this shell, or close the window when you are done."
printf '%s\n' ""

exec "${SHELL:-/bin/bash}" -l
