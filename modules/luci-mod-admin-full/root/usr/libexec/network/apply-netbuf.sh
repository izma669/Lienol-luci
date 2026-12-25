#!/bin/sh
CONF="/etc/sysctl.d/99-netbuf.conf"
rmem="$(uci -q get network.globals.net_rmem_max)"
wmem="$(uci -q get network.globals.net_wmem_max)"
backlog="$(uci -q get network.globals.net_backlog)"

is_uint() {
	case "$1" in
		''|*[!0-9]*) return 1 ;;
		*) return 0 ;;
	esac
}

: > "$CONF"
echo "# Managed by LuCI (Network -> Interfaces -> Global network options)" >> "$CONF"

if is_uint "$rmem" && [ "$rmem" -ge 163840 ] && [ "$rmem" -le 16777216 ]; then
	echo "net.core.rmem_max=$rmem" >> "$CONF"
	sysctl -w "net.core.rmem_max=$rmem" >/dev/null 2>&1
else
	sysctl -w "net.core.rmem_max=163840" >/dev/null 2>&1
fi

if is_uint "$wmem" && [ "$wmem" -ge 163840 ] && [ "$wmem" -le 16777216 ]; then
	echo "net.core.wmem_max=$wmem" >> "$CONF"
	sysctl -w "net.core.wmem_max=$wmem" >/dev/null 2>&1
else
	sysctl -w "net.core.wmem_max=163840" >/dev/null 2>&1
fi

if is_uint "$backlog" && [ "$backlog" -ge 500 ] && [ "$backlog" -le 16384 ]; then
	echo "net.core.netdev_max_backlog=$backlog" >> "$CONF"
	sysctl -w "net.core.netdev_max_backlog=$backlog" >/dev/null 2>&1
else
	sysctl -w "net.core.netdev_max_backlog=1000" >/dev/null 2>&1
fi
