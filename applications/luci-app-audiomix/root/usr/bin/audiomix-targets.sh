#!/bin/sh
# Enumerate selectable volume targets for each schedule slot.
# Output: value|label (one per line). Values are resolved again at run time;
# never persist hw:0/hw:1 as a numeric index.
printf 'auto|自动（当前物理声卡）\n'

first=""
sed -n 's/^ *[0-9][0-9]* \[\([^]]*\)\].*/\1/p' /proc/asound/cards 2>/dev/null | while read -r n; do
	n=$(echo "$n" | sed 's/ *$//')
	[ "$n" = "Loopback" ] && continue
	[ -n "$first" ] || first="$n"
	printf 'hw:%s|硬件 %s\n' "$n" "$n"
done

# The software target is the Owntone softvol control, if present.
first=$(sed -n 's/^ *[0-9][0-9]* \[\([^]]*\)\].*/\1/p' /proc/asound/cards 2>/dev/null | while read -r n; do
	n=$(echo "$n" | sed 's/ *$//')
	[ "$n" = "Loopback" ] && continue
	echo "$n"
	break
done | head -n 1)
if [ -n "$first" ] && amixer -c "$first" scontrols 2>/dev/null | grep -q "'owntone_vol'"; then
	printf 'sw:owntone_vol|软件 owntone_vol\n'
fi
