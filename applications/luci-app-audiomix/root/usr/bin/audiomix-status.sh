#!/bin/sh
# Show detected USB sound card and the processes currently holding its PCM.
cardnum=""
cardname=""
while read -r num name; do
	[ "$name" = "Loopback" ] && continue
	cardnum="$num"
	cardname="$name"
	break
done <<EOF
$(sed -n 's/^ *\([0-9][0-9]*\) \[\([^]]*\)\].*/\1 \2/p' /proc/asound/cards)
EOF

if [ -z "$cardnum" ]; then
	printf '未检测到 USB 声卡'
	exit 0
fi

stream="/proc/asound/card${cardnum}/stream0"
status="/proc/asound/card${cardnum}/pcm0p/sub0/status"
rates=$(sed -n 's/^ *Rates: *//p' "$stream" 2>/dev/null | head -n 1)
formats=$(sed -n 's/^ *Format: *//p' "$stream" 2>/dev/null | head -n 1)
channels=$(sed -n 's/^ *Channels: *//p' "$stream" 2>/dev/null | head -n 1)
state=$(sed -n 's/^state: *//p' "$status" 2>/dev/null | head -n 1)

procs=""
for p in /proc/[0-9]*; do
	pid=${p##*/}
	comm=$(cat "$p/comm" 2>/dev/null)
	[ -n "$comm" ] || continue
	for f in "$p"/fd/*; do
		target=$(readlink "$f" 2>/dev/null)
		case "$target" in
			*pcmC${cardnum}D0p*)
				case " $procs " in *" $comm "*) ;; *) procs="$procs $comm" ;; esac
				break
				;;
		esac
	done
done
[ -n "$procs" ] || procs="无"

printf '声卡：card%s [%s]\n支持采样率：%s\n支持位深：%s\n声道数：%s\nPCM 状态：%s\n占用进程：%s' \
	"$cardnum" "$cardname" "${rates:-未知}" "${formats:-未知}" "${channels:-未知}" "${state:-未知}" "$procs"
