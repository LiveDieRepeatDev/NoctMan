#!/bin/sh
# Opened from the AUR bar/panel terminal action. Starts an interactive AUR
# upgrade so the user can review the package list and confirm or decline.
# The plugin never passes --noconfirm and never starts this upgrade on its own.

if ! command -v yay >/dev/null 2>&1; then
	printf '%s\n' "yay is not available on PATH."
	exec "${SHELL:-/bin/bash}" -l
fi

printf '%s\n' "Starting interactive yay for AUR packages. Review the list, then confirm or cancel."
printf '%s\n' "Nothing is upgraded unless you accept yay's prompt."
printf '%s\n' ""

yay -Sua
status=$?

printf '%s\n' ""
printf '%s\n' "yay exited with status ${status}."
printf '%s\n' "You can keep using this shell, or close the window when you are done."
printf '%s\n' ""

exec "${SHELL:-/bin/bash}" -l
