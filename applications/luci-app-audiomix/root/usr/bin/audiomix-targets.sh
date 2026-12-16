#!/bin/sh
# Enumerate selectable volume targets for each schedule slot.
# Values are resolved again at run time; never persist hw:0/hw:1.
printf 'auto|硬件音量自动\n'

for card in $(sed -n 's/^ *[0-9][0-9]* \[\([^]]*\)\].*/\1/p' /proc/asound/cards 2>/dev/null); do
	card=$(echo "$card" | sed 's/ *$//')
	[ "$card" = "Loopback" ] && continue
	[ -n "$card" ] || continue
	printf 'hw:%s|硬件 %s\n' "$card" "$card"

	# Enumerate every ALSA playback control (hardware or softvol) on this card.
	amixer -c "$card" scontrols 2>/dev/null | sed -n "s/.*'\([^']*\)'.*/\1/p" | while read -r ctl; do
		[ -n "$ctl" ] || continue
		amixer -c "$card" sget "$ctl" 2>/dev/null | grep -q 'Playback' || continue
		case "$ctl" in
			owntone_vol)
				printf 'sw:owntone_vol|软件 %s/owntone_vol\n' "$card"
				;;
			*)
				printf 'ctrl:%s:%s|ALSA %s/%s\n' "$card" "$ctl" "$card" "$ctl"
				;;
		esac
	done
done
