#!/bin/sh
. /lib/functions.sh
config_load audiomix
config_get CARD main card audio
config_get TARGET main volume_card auto

# "auto" follows the first non-Loopback card detected in the environment.
# This keeps the volume guard valid after a firmware upgrade, USB re-enumeration
# or card replacement; do not hard-code hw:0 / hw:1 here.
if [ "$TARGET" = "auto" ] || [ -z "$TARGET" ]; then
	TARGET=$(sed -n 's/^ *[0-9][0-9]* \[\([^]]*\)\].*/\1/p' /proc/asound/cards 2>/dev/null | while read -r n; do
		n=$(echo "$n" | sed 's/ *$//')
		[ "$n" = "Loopback" ] && continue
		echo "$n"
		break
	done | head -n 1)
	[ -n "$TARGET" ] || TARGET="$CARD"
fi

# If a saved selection no longer exists, fall back to the detected physical card.
if ! grep -q "\[$TARGET" /proc/asound/cards 2>/dev/null; then
	TARGET=$(sed -n 's/^ *[0-9][0-9]* \[\([^]]*\)\].*/\1/p' /proc/asound/cards 2>/dev/null | while read -r n; do
		n=$(echo "$n" | sed 's/ *$//')
		[ "$n" = "Loopback" ] && continue
		echo "$n"
		break
	done | head -n 1)
	[ -n "$TARGET" ] || TARGET="$CARD"
fi

control=$(amixer -c "$TARGET" scontrols 2>/dev/null | sed -n "s/.*'\([^']*\)'.*/\1/p" | head -n 1)
[ -n "$control" ] || control=PCM

case "$1" in
	get)
		amixer -c "$TARGET" sget "$control" 2>/dev/null | sed -n 's/.*\[\([0-9][0-9]*\)%\].*/\1/p' | head -n 1
		;;
	set)
		val=$2
		case "$val" in ''|*[!0-9]*) val=0 ;; esac
		[ "$val" -gt 100 ] && val=100
		amixer -c "$TARGET" sset "$control" "$val%" >/dev/null 2>&1
		;;
esac
