#!/bin/sh
# Show actual Owntone source and FIFO output format.
wget -qO /tmp/ir-player.json http://127.0.0.1:3689/api/player 2>/dev/null
item=$(/usr/bin/jsonfilter -i /tmp/ir-player.json -e '@.item_id' 2>/dev/null)
rate=""
if [ -n "$item" ] && [ "$item" != "0" ]; then
	wget -qO /tmp/ir-queue.json http://127.0.0.1:3689/api/queue 2>/dev/null
	track=$(/usr/bin/jsonfilter -i /tmp/ir-queue.json -e "@.items[@.id=$item].track_id" 2>/dev/null)
	if [ -n "$track" ]; then
		wget -qO /tmp/ir-track.json "http://127.0.0.1:3689/api/library/tracks/$track" 2>/dev/null
		rate=$(/usr/bin/jsonfilter -i /tmp/ir-track.json -e '@.samplerate' 2>/dev/null)
	fi
fi
fifo=$(cat /etc/owntone_fifo_format 2>/dev/null)
case "$fifo" in
	''|*[!0-9]*) fifo_rate="$rate"; fifo_label="raw" ;;
	*) fifo_rate="$fifo"; fifo_label="$fifo" ;;
esac
if [ -z "$rate" ]; then
	printf '未播放'
	exit 0
fi
printf '源曲目 %s Hz ｜ FIFO 输出 %s Hz / 16 bit / 2 ch（%s）' \
	"$rate" "${fifo_rate:-?}" "$fifo_label"
snap=$(sed -n 's/.*sampleformat=\([0-9][0-9]*\):16:2.*/\1/p' /etc/snapserver.conf | head -n 1)
[ -n "$snap" ] && printf '<br>输出通道：Snapserver %s Hz' "$snap"
