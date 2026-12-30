#!/bin/sh
. /lib/functions.sh
config_load audiomix
config_get RATE main rate 48000
config_get FORMAT main format S16_LE
config_get RESAMPLE main resample auto

B='<span style="color:#0070c0;font-weight:bold;">'
E='</span>'

case "$RESAMPLE" in
	none|off|0)
		printf '不是 %s%s Hz / %s / 2ch%s 的数据流 不会经plug重采样（格式不一致将无法播放）。\n' "$B" "$RATE" "$FORMAT" "$E"
		;;
	*)
		printf '不是 %s%s Hz / %s / 2ch%s 的数据流 会经plug重采样。\n' "$B" "$RATE" "$FORMAT" "$E"
		;;
esac
