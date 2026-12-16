#!/bin/sh
# ============================================================
# 硬件变化后的初始化入口（必须保留）
#
# 固件升级、换声卡、USB 重新枚举、VirtualHere 释放后，ALSA card
# 编号/名称都可能变化。LuCI 的“检测并初始化声卡”按钮会调用本脚本。
# ------------------------------------------------------------------
# 1. 从 /proc/asound/cards 找第一个非 Loopback 声卡
# 2. 从 /proc/asound/cardN/stream0 读取支持的采样率/格式
# 3. 写入 audiomix 配置并重新生成 /etc/asound.conf
# 4. 重启 Owntone / AirPlay / GMediaRender
#
# 以后增加格式/采样率支持时，必须同步修改这里和 audiomix.lua 的下拉项。
# ============================================================
# Detect the first non-Loopback sound card and initialize audiomix for it.
set -u

line=$(sed -n 's/^ *\([0-9][0-9]*\) \[\([^]]*\)\].*/\1 \2/p' /proc/asound/cards 2>/dev/null | while read -r idx name; do
	name=$(echo "$name" | sed 's/ *$//')
	[ "$name" = "Loopback" ] && continue
	echo "$idx $name"
	break
done | head -n 1)

if [ -z "$line" ]; then
	echo "no sound card"
	exit 1
fi

set -- $line
idx=$1
name=$2
stream="/proc/asound/card${idx}/stream0"
rates=$(sed -n 's/^ *Rates: *//p' "$stream" 2>/dev/null | head -n 1)
format=$(sed -n 's/^ *Format: *//p' "$stream" 2>/dev/null | head -n 1)

case "$rates" in
	*48000*) rate=48000 ;;
	*44100*) rate=44100 ;;
	*) rate=48000 ;;
esac

case "$format" in
	*S16_LE*) format=S16_LE ;;
	*S24_LE*) format=S24_LE ;;
	*S32_LE*) format=S32_LE ;;
	*) format=S16_LE ;;
esac

uci set audiomix.main.device="hw:${name},0"
uci set audiomix.main.card="$name"
uci set audiomix.main.rate="$rate"
uci set audiomix.main.format="$format"
uci commit audiomix
/usr/bin/audiomix-apply.sh >/tmp/audiomix-init.log 2>&1
echo "initialized card=$name device=hw:${name},0 rate=$rate format=$format"
