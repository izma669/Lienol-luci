#!/bin/sh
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
