#!/bin/sh
# Follow Owntone raw FIFO source rate and reset Snapserver when it changes.
CONF=/etc/snapserver.conf
LOG=/tmp/snaprate.log
last=""
pending=""
LOCKDIR=/var/run/snaprate-watch.lock
if ! mkdir "$LOCKDIR" 2>/dev/null; then
  old=$(cat "$LOCKDIR/pid" 2>/dev/null)
  if [ -n "$old" ] && kill -0 "$old" 2>/dev/null; then exit 0; fi
  rm -rf "$LOCKDIR"
  mkdir "$LOCKDIR" 2>/dev/null || exit 0
fi
echo $$ > "$LOCKDIR/pid"
trap 'rm -rf "$LOCKDIR"' EXIT INT TERM

log() { echo "$(date '+%F %T') $*" >>"$LOG"; logger -t snaprate "$*"; }

while :; do
	item=""
	track=""
	rate=""
	wget -qO /tmp/snaprate-player.json http://127.0.0.1:3689/api/player 2>/dev/null
	item=$(/usr/bin/jsonfilter -i /tmp/snaprate-player.json -e '@.item_id' 2>/dev/null)
	if [ -n "$item" ] && [ "$item" != "0" ]; then
		wget -qO /tmp/snaprate-queue.json http://127.0.0.1:3689/api/queue 2>/dev/null
		track=$(/usr/bin/jsonfilter -i /tmp/snaprate-queue.json -e "@.items[@.id=$item].track_id" 2>/dev/null)
		if [ -n "$track" ]; then
			wget -qO /tmp/snaprate-track.json "http://127.0.0.1:3689/api/library/tracks/$track" 2>/dev/null
			rate=$(/usr/bin/jsonfilter -i /tmp/snaprate-track.json -e '@.samplerate' 2>/dev/null)
		fi
	fi
	case "$rate" in
		''|*[!0-9]*) rate="" ;;
		*) [ "$rate" -ge 8000 ] 2>/dev/null && [ "$rate" -le 384000 ] 2>/dev/null || rate="" ;;
	esac
	current=""
	[ -f "$CONF" ] && current=$(sed -n 's/.*sampleformat=\([0-9][0-9]*\):16:2.*/\1/p' "$CONF" | head -n 1)
	if [ -n "$rate" ] && { [ "$rate" != "$last" ] || [ "$rate" != "$current" ]; }; then
		if [ "$rate" != "$pending" ]; then
			pending="$rate"
			sleep 1
			continue
		fi
		echo "$rate" > /etc/owntone_source_rate
		log "source rate $last -> $rate (snapserver $current), reset Snapserver"
		sed -i "s/sampleformat=[0-9][0-9]*:16:2/sampleformat=${rate}:16:2/" "$CONF"
		/etc/init.d/snapserver restart >/dev/null 2>&1
		last="$rate"
		pending=""
	fi
	sleep 2
done
