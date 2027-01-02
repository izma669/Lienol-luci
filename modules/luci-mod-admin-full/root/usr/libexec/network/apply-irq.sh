#!/bin/sh
# Apply manual CPU IRQ affinity settings from UCI network.globals (multi-core & multi-platform)

ncpu="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null)"
[ -n "$ncpu" ] && [ "$ncpu" -ge 1 ] 2>/dev/null || ncpu=1
all_mask="$(printf '%x' $(( (1 << ncpu) - 1 )))"

set_irq_mask() {
	local irq="$1"
	local mask="$2"
	[ -n "$irq" ] && [ -w "/proc/irq/$irq/smp_affinity" ] || return 0
	if [ -z "$mask" ]; then
		echo "$all_mask" > "/proc/irq/$irq/smp_affinity" 2>/dev/null
		return 0
	fi
	# Validate hex mask fits within available CPUs
	local val all_val
	val=$((0x$mask)) 2>/dev/null || val=0
	all_val=$(( (1 << ncpu) - 1 ))
	if [ "$val" -gt 0 ] && [ "$((val & all_val))" -gt 0 ]; then
		printf '%x' "$((val & all_val))" > "/proc/irq/$irq/smp_affinity" 2>/dev/null
	else
		echo "$all_mask" > "/proc/irq/$irq/smp_affinity" 2>/dev/null
	fi
}

# 1. Detect Wi-Fi 2.4G / 5G IRQs universally
irq_2g=""
irq_5g=""
for pdir in /sys/class/ieee80211/phy*; do
	[ -d "$pdir" ] || continue
	pn="$(basename "$pdir")"
	irq="$(cat "$pdir/device/irq" 2>/dev/null | tr -d ' \r\n')"
	[ -n "$irq" ] && [ "$irq" != "0" ] || continue
	info="$(iw phy "$pn" info 2>/dev/null)"
	if echo "$info" | grep -qE '5180 MHz|5200 MHz|5745 MHz|Band 2:'; then
		[ -z "$irq_5g" ] && irq_5g="$irq"
	elif echo "$info" | grep -qE '2412 MHz|2437 MHz|Band 1:'; then
		[ -z "$irq_2g" ] && irq_2g="$irq"
	fi
done

# Fallback for platform ath10k_ahb (IPQ40xx)
[ -z "$irq_2g" ] && irq_2g="$(awk '/ath10k_ahb/ && / 200 /{sub(/:.*/, "", $1); print $1; exit}' /proc/interrupts)"
[ -z "$irq_5g" ] && irq_5g="$(awk '/ath10k_ahb/ && / 201 /{sub(/:.*/, "", $1); print $1; exit}' /proc/interrupts)"
[ -z "$irq_2g" ] && irq_2g="$(awk '/ath10k_ahb/{sub(/:.*/, "", $1); print $1; exit}' /proc/interrupts)"
[ -z "$irq_5g" ] && irq_5g="$(awk '/ath10k_ahb/{n++; if(n==2){sub(/:.*/, "", $1); print $1; exit}}' /proc/interrupts)"

# 2. Detect wired Ethernet IRQs universally
irqs_eth="$(awk '/edma_eth_/{sub(/:.*/, "", $1); print $1}' /proc/interrupts)"
if [ -z "$irqs_eth" ]; then
	eth_pat=""
	for d in /sys/class/net/eth*; do
		[ -d "$d" ] || continue
		nm="$(basename "$d")"
		case "$nm" in *.*) continue ;; esac
		eth_pat="${eth_pat:+$eth_pat|}$nm"
	done
	irqs_eth="$(awk -v pat="$eth_pat" '
		/mvneta|mtk_soc_eth|fe_int|1e100000\.ethernet|igb|igc|e1000|r8169|r8125|stmmac|gmac/ {
			sub(/:.*/, "", $1); print $1; next
		}
		pat != "" {
			for (i = 2; i <= NF; i++) {
				if ($i ~ ("^(" pat ")([-_].*)?$")) {
					sub(/:.*/, "", $1); print $1; break
				}
			}
		}
	' /proc/interrupts)"
fi

cpu_2g="$(uci -q get network.globals.irq_cpu_wifi2g)"
cpu_5g="$(uci -q get network.globals.irq_cpu_wifi5g)"
cpu_eth="$(uci -q get network.globals.irq_cpu_eth)"

set_irq_mask "$irq_2g" "$cpu_2g"
set_irq_mask "$irq_5g" "$cpu_5g"

if [ "$cpu_eth" = "roundrobin" ]; then
	idx=0
	for q in $irqs_eth; do
		m="$(printf '%x' $((1 << (idx % ncpu))))"
		set_irq_mask "$q" "$m"
		idx=$((idx + 1))
	done
else
	for q in $irqs_eth; do
		set_irq_mask "$q" "$cpu_eth"
	done
fi
