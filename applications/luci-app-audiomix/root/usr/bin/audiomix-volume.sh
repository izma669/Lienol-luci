#!/bin/sh
. /lib/functions.sh
config_load audiomix
config_get CARD main card audio

control=$(amixer -c "$CARD" scontrols 2>/dev/null | sed -n "s/.*'\([^']*\)'.*/\1/p" | head -n 1)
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
