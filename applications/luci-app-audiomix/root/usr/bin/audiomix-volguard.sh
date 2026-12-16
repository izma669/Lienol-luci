#!/bin/sh
# Hardware/software volume guard for audiomix. The target is chosen per slot;
# "auto" is resolved dynamically from /proc/asound/cards, never hard-coded hw:1.
MODE="${1:-once}"
cfg() { uci -q get "audiomix.@audiomix[0].$1"; }
nz() { v=${1#0}; [ -n "$v" ] || v=0; echo "$v"; }
to_min() { echo $(( $(nz "${1%%:*}") * 60 + $(nz "${1##*:}") )); }

set_vol() {
	local v="$1" target="$2"
	case "$v" in ''|*[!0-9]*) return 0 ;; esac
	[ "$v" -le 100 ] || v=100
	/usr/bin/audiomix-volume.sh set "$v" "${target:-auto}"
}

safe_volume() {
	[ "$(cfg safevol_enabled)" = "0" ] && return 0
	local v i
	v=$(cfg safevol_volume); case "$v" in ''|*[!0-9]*) v=10 ;; esac
	[ "$v" -le 100 ] || v=10
	i=0
	while [ $i -lt 30 ]; do
		[ -s /proc/asound/cards ] && ! grep -q "no soundcards" /proc/asound/cards && break
		sleep 1; i=$((i + 1))
	done
	set_vol "$v" auto
	sleep 1
	set_vol "$v" auto
}

guard_once() {
	[ "$(cfg volguard_enabled)" = "1" ] || return 0
	local now dow i s e v d t sm em
	now=$(( $(nz "$(date +%H)") * 60 + $(nz "$(date +%M)") ))
	dow=$(date +%u)
	for i in 1 2 3 4; do
		s=$(cfg "vg${i}_start"); e=$(cfg "vg${i}_end")
		[ -n "$s" ] && [ -n "$e" ] || continue
		[ "$(cfg "vg${i}_en")" = "0" ] && continue
		d=$(cfg "vg${i}_days")
		case "$d" in
			all) ;;
			workday) [ "$dow" -le 5 ] || continue ;;
			weekend) [ "$dow" -ge 6 ] || continue ;;
			"") continue ;;
			*) case ",$d," in *",${dow},"*) ;; *) continue ;; esac ;;
		esac
		v=$(cfg "vg${i}_volume"); case "$v" in ''|*[!0-9]*) v=20 ;; esac
		t=$(cfg "vg${i}_target"); [ -n "$t" ] || t=auto
		sm=$(to_min "$s"); em=$(to_min "$e")
		if [ "$sm" -le "$em" ]; then
			[ "$now" -ge "$sm" ] && [ "$now" -lt "$em" ] || continue
		else
			{ [ "$now" -ge "$sm" ] || [ "$now" -lt "$em" ]; } || continue
		fi
		set_vol "$v" "$t"
		return 0
	done
	return 0
}

daemon() {
	safe_volume
	while :; do
		guard_once
		sleep 5
	done
}

case "$MODE" in
	safe) safe_volume ;;
	daemon) daemon ;;
	*) guard_once ;;
esac
