#!/bin/sh
# Enumerate selectable volume targets for each schedule slot.
printf 'auto|硬件音量自动\n'

for card in $(sed -n 's/^ *[0-9][0-9]* \[\([^]]*\)\].*/\1/p' /proc/asound/cards 2>/dev/null); do
	card=$(echo "$card" | sed 's/ *$//')
	[ "$card" = "Loopback" ] && continue
	[ -n "$card" ] || continue
	printf 'hw:%s|硬件 %s\n' "$card" "$card"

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

if amixer -c Loopback scontrols 2>/dev/null | grep -q "'owntone_vol'"; then
	printf 'sw:owntone_vol|软件 Loopback/owntone_vol (OwnTone 独立音量)\n'
fi
