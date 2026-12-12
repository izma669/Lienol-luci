#!/bin/sh
# Snapcast stream switch by source sample rate
rate="$1"
case "$rate" in
	44100) stream="camilla44" ;;
	48000) stream="camilla48" ;;
	96000) stream="camilla96" ;;
	*) exit 0 ;;
esac
status="/tmp/snap-status.json"
# Wait until the target stream is actually playing, so clients do not
# reconnect to an idle stream (race on 44.1 <-> 48 <-> 96 switches).
i=0
while [ "$i" -lt 30 ]; do
	wget -qO "$status" --post-data='{"id":1,"jsonrpc":"2.0","method":"Server.GetStatus"}' http://127.0.0.1:1780/jsonrpc 2>/dev/null || exit 1
	st=$(/usr/bin/jsonfilter -i "$status" -e "@.result.server.streams[@.id='$stream'].status" 2>/dev/null)
	[ "$st" = "playing" ] && break
	sleep 0.1
	i=$((i + 1))
done
logger -t snap-switch "rate=$rate stream=$stream state=$st"
if [ "$st" != "playing" ]; then
	logger -t snap-switch "stream $stream idle, restarting snapserver"
	/etc/init.d/snapserver restart >/dev/null 2>&1
	sleep 2
	wget -qO "$status" --post-data='{"id":1,"jsonrpc":"2.0","method":"Server.GetStatus"}' http://127.0.0.1:1780/jsonrpc 2>/dev/null
fi

for gid in $(/usr/bin/jsonfilter -i "$status" -e '@.result.server.groups[*].id' 2>/dev/null); do
	body="{\"id\":1,\"jsonrpc\":\"2.0\",\"method\":\"Group.SetStream\",\"params\":{\"id\":\"$gid\",\"stream_id\":\"$stream\"}}"
	wget -qO /dev/null --post-data="$body" http://127.0.0.1:1780/jsonrpc 2>/dev/null
done
exit 0
