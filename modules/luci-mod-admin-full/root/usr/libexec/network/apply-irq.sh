#!/bin/sh
# Apply manual CPU IRQ affinity settings from UCI network.globals

set_irq_mask() {
	local irq="$1"
	local mask="$2"
	[ -n "$irq" ] && [ -w "/proc/irq/$irq/smp_affinity" ] || return 0
	case "$mask" in
		1|2|4|8|f)
			echo "$mask" > "/proc/irq/$irq/smp_affinity" 2>/dev/null
			;;
		*)
			echo "f" > "/proc/irq/$irq/smp_affinity" 2>/dev/null
			;;
	esac
}

irq_2g="$(awk '/ath10k_ahb/ && / 200 /{sub(/:.*/, "", $1); print $1; exit}' /proc/interrupts)"
irq_5g="$(awk '/ath10k_ahb/ && / 201 /{sub(/:.*/, "", $1); print $1; exit}' /proc/interrupts)"
[ -z "$irq_2g" ] && irq_2g="$(awk '/ath10k_ahb/{sub(/:.*/, "", $1); print $1; exit}' /proc/interrupts)"
[ -z "$irq_5g" ] && irq_5g="$(awk '/ath10k_ahb/{n++; if(n==2){sub(/:.*/, "", $1); print $1; exit}}' /proc/interrupts)"
irqs_eth="$(awk '/edma_eth_/{sub(/:.*/, "", $1); print $1}' /proc/interrupts)"

cpu_2g="$(uci -q get network.globals.irq_cpu_wifi2g)"
cpu_5g="$(uci -q get network.globals.irq_cpu_wifi5g)"
cpu_eth="$(uci -q get network.globals.irq_cpu_eth)"

set_irq_mask "$irq_2g" "$cpu_2g"
set_irq_mask "$irq_5g" "$cpu_5g"

if [ "$cpu_eth" = "roundrobin" ]; then
	idx=0
	for q in $irqs_eth; do
		case $((idx % 4)) in
			0) m="1" ;;
			1) m="2" ;;
			2) m="4" ;;
			3) m="8" ;;
		esac
		set_irq_mask "$q" "$m"
		idx=$((idx + 1))
	done
else
	for q in $irqs_eth; do
		set_irq_mask "$q" "$cpu_eth"
	done
fi
