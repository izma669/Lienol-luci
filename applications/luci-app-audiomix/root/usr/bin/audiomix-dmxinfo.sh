#!/bin/sh
. /lib/functions.sh
config_load audiomix
config_get RATE main rate 48000
config_get FORMAT main format S16_LE
config_get CARD main card Headset
config_get RESAMPLE main resample auto

case "$RESAMPLE" in
	none|off|0) MODE="完全不转换（直通 dmix）" ;;
	*) MODE="按需转换（plug）" ;;
esac

cardnum=$(sed -n "s/^ *\([0-9][0-9]*\) \[$CARD *\].*/\1/p" /proc/asound/cards 2>/dev/null | head -n 1)
if [ -z "$cardnum" ]; then
	while read -r num name; do
		[ "$name" = "Loopback" ] && continue
		cardnum="$num"; CARD="$name"; break
	done <<EOF
$(sed -n 's/^ *\([0-9][0-9]*\) \[\([^]]*\)\].*/\1 \2/p' /proc/asound/cards 2>/dev/null)
EOF
fi

rates="未知"
formats="未知"
channels="未知"
if [ -n "$cardnum" ]; then
	stream="/proc/asound/card${cardnum}/stream0"
	rates=$(sed -n 's/^ *Rates: *//p' "$stream" 2>/dev/null | head -n 1)
	formats=$(sed -n 's/^ *Format: *//p' "$stream" 2>/dev/null | head -n 1)
	channels=$(sed -n 's/^ *Channels: *//p' "$stream" 2>/dev/null | head -n 1)
fi
[ -n "$rates" ] || rates="未知"
[ -n "$formats" ] || formats="未知"
[ -n "$channels" ] || channels="未知"

printf 'dmix 固定格式：%s Hz / %s / 2ch\n' "$RATE" "$FORMAT"
printf '直通条件：音源必须同为 %s Hz / %s / 2ch；当前模式：%s\n' "$RATE" "$FORMAT" "$MODE"
printf 'USB 声卡支持：采样率 %s ｜ 位深 %s ｜ 声道 %s\n' "$rates" "$formats" "$channels"
printf '说明：按需转换时不一致由 plug 转换；完全不转换时不一致会打不开设备\n'
