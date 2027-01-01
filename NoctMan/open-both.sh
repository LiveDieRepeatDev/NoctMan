#!/bin/sh
# Sequential interactive updates: selected pacman packages first, then selected
# AUR packages. Each step keeps its confirmation prompt. yay starts only after
# pacman exits successfully. Never passes --noconfirm.

PACMAN_COUNT=$1
shift

if [ -z "$PACMAN_COUNT" ] || [ "$PACMAN_COUNT" -lt 1 ] 2>/dev/null; then
	printf '%s\n' "No pacman packages selected for the combined update."
	exec "${SHELL:-/bin/bash}" -l
fi

pacman_args=""
i=0
while [ "$i" -lt "$PACMAN_COUNT" ]; do
	if [ "$#" -eq 0 ]; then
		printf '%s\n' "Combined update is missing pacman package names."
		exec "${SHELL:-/bin/bash}" -l
	fi
	name=$1
	shift
	case "$name" in
		""|-*|*[!A-Za-z0-9@._+:-]*)
			printf '%s\n' "Refusing unsafe package name: $name"
			exec "${SHELL:-/bin/bash}" -l
			;;
	esac
	pacman_args="$pacman_args $name"
	i=$((i + 1))
done

if [ "$#" -eq 0 ]; then
	printf '%s\n' "No AUR packages selected for the combined update."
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

printf '%s\n' "Step 1 of 2: interactive pacman for the selected repository packages."
printf '%s\n' "Review the list, then confirm or cancel."
printf '%s\n' "Nothing is upgraded unless you accept pacman's prompt."
printf '%s\n' ""

# Word-splitting is intentional: names were validated above.
# shellcheck disable=SC2086
sudo pacman -Sy -- $pacman_args
pacman_status=$?

printf '%s\n' ""
printf '%s\n' "pacman exited with status ${pacman_status}."

if [ "$pacman_status" -ne 0 ]; then
	printf '%s\n' "Skipping the AUR step because pacman did not finish successfully."
	printf '%s\n' ""
	exec "${SHELL:-/bin/bash}" -l
fi

printf '%s\n' "Step 2 of 2: interactive yay for the selected AUR packages."
printf '%s\n' "Review the list, then confirm or cancel."
printf '%s\n' "Nothing is upgraded unless you accept yay's prompt."
printf '%s\n' ""

yay -S -- "$@"
yay_status=$?

printf '%s\n' ""
printf '%s\n' "yay exited with status ${yay_status}."
printf '%s\n' "You can keep using this shell, or close the window when you are done."
printf '%s\n' ""

exec "${SHELL:-/bin/bash}" -l
