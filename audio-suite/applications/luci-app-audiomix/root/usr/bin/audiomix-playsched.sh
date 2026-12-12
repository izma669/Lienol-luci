#!/bin/sh
# Scheduled playlist runner. Runs in the audiomix service.
API=http://127.0.0.1:3689
cfg() { uci -q get "audiomix.@audiomix[0].$1"; }
state=/var/run/audiomix-playstate

stop_play() { curl -s -m 5 -X PUT "$API/api/player/stop" >/dev/null 2>&1; }
clear_queue() { curl -s -m 5 -X PUT "$API/api/queue/clear" >/dev/null 2>&1; }
play_file() {
	local list="$1"
	[ -n "$list" ] || return 1
	curl -s -m 8 -X POST "$API/api/queue/items/add" \
		--data-urlencode "uris=file:$list" \
		--data-urlencode "play=true" >/dev/null 2>&1
}

while :; do
	now=$(date +%H:%M)
	dow=$(date +%u)
	dom=$(date +%d | sed 's/^0//')
	for i in 1 2 3 4; do
		en=$(cfg "ps${i}_en")
		[ "$en" = "1" ] || continue
		t=$(cfg "ps${i}_time")
		[ "$t" = "$now" ] || continue
		days=$(cfg "ps${i}_days")
		case "$days" in
			'') ;;
			*) case ",$days," in *",$dow,"*) ;; *) continue ;; esac ;;
		esac
		mdays=$(cfg "ps${i}_mdays")
		case "$mdays" in
			'') ;;
			*) case ",$mdays," in *",$dom,"*) ;; *) continue ;; esac ;;
		esac
		marker="$state.$i"
		last=$(cat "$marker" 2>/dev/null)
		[ "$last" = "$(date +%F) $now" ] && continue
		echo "$(date +%F) $now" > "$marker"
		list=$(cfg "ps${i}_list")
		logger -t audiomix "scheduled playlist $i: $list"
		noauto=$(cfg "ps${i}_noautoplay")
		oldauto=""
		if [ "$noauto" = "1" ]; then
			oldauto=$(uci -q get owntone.@owntone[0].autoplay)
			uci set owntone.@owntone[0].autoplay=0 2>/dev/null
			uci commit owntone 2>/dev/null
		fi
		stop_play
		clear_queue
		play_file "$list"
		if [ "$noauto" = "1" ]; then
			sleep 2
			[ -n "$oldauto" ] && uci set owntone.@owntone[0].autoplay="$oldauto" 2>/dev/null
			uci commit owntone 2>/dev/null
		fi
	done
	sleep 20
done
