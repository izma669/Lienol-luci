#!/bin/sh
. /lib/functions.sh
config_load audiomix
config_get CARD main card audio
config_get CONFIG_CARD main card audio
TARGET="${2:-auto}"

first_card() {
	sed -n 's/^ *[0-9][0-9]* \[\([^]]*\)\].*/\1/p' /proc/asound/cards 2>/dev/null | while read -r n; do
		n=$(echo "$n" | sed 's/ *$//')
		[ "$n" = "Loopback" ] && continue
		echo "$n"
		break
	done | head -n 1
}

# Resolve a target selected by one schedule slot (not a global hard-coded hw:0/hw:1).
case "$TARGET" in
	ctrl:*:*)
		rest="${TARGET#ctrl:}"
		CARD="${rest%%:*}"
		control="${rest#*:}"
		if ! amixer -c "$CARD" scontrols 2>/dev/null | grep -q "'$control'"; then
			CARD=$(first_card); [ -n "$CARD" ] || CARD="$CONFIG_CARD"
			control=$(amixer -c "$CARD" scontrols 2>/dev/null | sed -n "s/.*'\([^']*\)'.*/\1/p" | head -n 1)
		fi
		;;
	sw:owntone_vol)
		CARD=$(first_card); [ -n "$CARD" ] || CARD="$CONFIG_CARD"
		control=owntone_vol
		if ! amixer -c "$CARD" scontrols 2>/dev/null | grep -q "'$control'"; then
			control=$(amixer -c "$CARD" scontrols 2>/dev/null | sed -n "s/.*'\([^']*\)'.*/\1/p" | head -n 1)
		fi
		;;
	hw:*)
		CARD="${TARGET#hw:}"
		control=$(amixer -c "$CARD" scontrols 2>/dev/null | sed -n "s/.*'\([^']*\)'.*/\1/p" | head -n 1)
		if [ -z "$control" ]; then
			CARD=$(first_card); [ -n "$CARD" ] || CARD="audio"
			control=$(amixer -c "$CARD" scontrols 2>/dev/null | sed -n "s/.*'\([^']*\)'.*/\1/p" | head -n 1)
		fi
		;;
	*)
		CARD=$(first_card); [ -n "$CARD" ] || CARD="$CONFIG_CARD"
		control=$(amixer -c "$CARD" scontrols 2>/dev/null | sed -n "s/.*'\([^']*\)'.*/\1/p" | head -n 1)
		;;
esac

[ -n "$control" ] || control=PCM

case "$1" in
	get)
		amixer -c "$CARD" sget "$control" 2>/dev/null | sed -n 's/.*\[\([0-9][0-9]*\)%\].*/\1/p' | head -n 1
		;;
	set)
		val=$2
		case "$val" in ''|*[!0-9]*) val=0 ;; esac
		[ "$val" -gt 100 ] && val=100
		amixer -c "$CARD" sset "$control" "$val%" >/dev/null 2>&1
		;;
esac
