#!/bin/sh
# Opened from the panel. Starts an interactive AUR upgrade.
# Unchecked packages are passed with --ignore. yay keeps its confirmation
# prompt. Never passes --noconfirm and never starts this upgrade on its own.

if ! command -v yay >/dev/null 2>&1; then
	printf '%s\n' "yay is not available on PATH."
	exec "${SHELL:-/bin/bash}" -l
fi

ignore=""
if [ "$#" -gt 0 ]; then
	if [ "$1" != "--ignore" ] || [ "$#" -ne 2 ]; then
		printf '%s\n' "Usage: open-yay.sh [--ignore pkg1,pkg2]"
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

printf '%s\n' "Starting interactive yay for AUR packages. Review the list, then confirm or cancel."
printf '%s\n' "Nothing is upgraded unless you accept yay's prompt."
if [ -n "$ignore" ]; then
	printf '%s\n' "Ignoring unchecked packages: $ignore"
fi
printf '%s\n' ""

if [ -n "$ignore" ]; then
	yay -Sua --ignore "$ignore"
else
	yay -Sua
fi
status=$?

printf '%s\n' ""
printf '%s\n' "yay exited with status ${status}."
printf '%s\n' "You can keep using this shell, or close the window when you are done."
printf '%s\n' ""

exec "${SHELL:-/bin/bash}" -l
