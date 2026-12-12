#!/bin/sh
OUT=$(aplay -D hw:0,0 --dump-hw-params -d 1 /dev/zero 2>&1)
RATE=$(printf '%s\n' "$OUT" | sed -n 's/^RATE: \[\([0-9]*\) \([0-9]*\)\]/\1-\2/p' | head -n1)
BITS=$(printf '%s\n' "$OUT" | sed -n 's/^SAMPLE_BITS: \[\([0-9]*\) \([0-9]*\)\]/\1\/\2/p' | head -n1)
CH=$(printf '%s\n' "$OUT" | sed -n 's/^CHANNELS: \([0-9]*\)/\1/p' | head -n1)
[ -n "$RATE" ] && [ -n "$BITS" ] && [ -n "$CH" ] && {
	printf '%s Hz | %s bit | %s ch\n' "$RATE" "$BITS" "$CH" > /tmp/soundcard_caps
	exit 0
}
exit 1
