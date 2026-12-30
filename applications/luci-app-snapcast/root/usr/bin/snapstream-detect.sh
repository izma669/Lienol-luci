#!/bin/sh
# Detect OWNTONE current track sample rate via its official API.
# When it changes, rewrite the single Snapserver stream PCM format and
# restart Snapserver (~2s); Snapclient reconnects automatically.
API=http://127.0.0.1:3689/api
CONF=/etc/snapserver.conf
LAST=/tmp/snapstream.last_rate

wget -T 2 -t 1 -qO /tmp/ss-player.json "$API/player" 2>/dev/null
item=$(/usr/bin/jsonfilter -i /tmp/ss-player.json -e '@.item_id' 2>/dev/null)
rate=""
if [ -n "$item" ] && [ "$item" != "0" ]; then
	wget -T 2 -t 1 -qO /tmp/ss-queue.json "$API/queue" 2>/dev/null
	track=$(/usr/bin/jsonfilter -i /tmp/ss-queue.json -e "@.items[@.id=$item].track_id" 2>/dev/null)
	if [ -n "$track" ]; then
		wget -T 2 -t 1 -qO /tmp/ss-track.json "$API/library/tracks/$track" 2>/dev/null
		rate=$(/usr/bin/jsonfilter -i /tmp/ss-track.json -e '@.samplerate' 2>/dev/null)
	fi
fi

case "$rate" in
	''|*[!0-9]*) exit 0 ;;
esac

old=$(cat "$LAST" 2>/dev/null)
if [ "$rate" != "$old" ]; then
	cfg_rate=$(sed -n "s/^sampleformat = \([0-9][0-9]*\):.*/\1/p" "$CONF" | head -n 1)
	if [ "$rate" = "$cfg_rate" ]; then
		printf '%s\n' "$rate" > "$LAST"
	else
		sed -i "s/sampleformat=[0-9][0-9]*:[0-9][0-9]*:[0-9][0-9]*/sampleformat=${rate}:16:2/" "$CONF"
		sed -i "s/^sampleformat = .*/sampleformat = ${rate}:16:2/" "$CONF"
		printf '%s\n' "$rate" > "$LAST"
		logger -t snapstream "OWNTONE samplerate changed ${old:-?} -> ${rate}; resetting Snapserver stream"
		/etc/init.d/snapserver restart >/dev/null 2>&1
		sleep 2
		[ -x /usr/bin/owntone-select-fifo.sh ] && /usr/bin/owntone-select-fifo.sh >/dev/null 2>&1
	fi
fi
exit 0
