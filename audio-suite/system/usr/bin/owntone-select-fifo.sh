#!/bin/sh
# Select the Snapcast FIFO output and deselect all other outputs.
API=http://127.0.0.1:3689/api
OUT=$(curl -s --max-time 3 "$API/outputs") || exit 1
FID=$(printf '%s' "$OUT" | tr '}' '\n' | grep '"name": "snapcast"' | grep -o '"id": "[0-9]*"' | head -n1 | grep -o '[0-9]*')
LID=$(printf '%s' "$OUT" | tr '}' '\n' | grep '"name": "Local Audio Output"' | grep -o '"id": "[0-9]*"' | head -n1 | grep -o '[0-9]*')
[ -z "$FID" ] && exit 1
for ID in $(printf '%s' "$OUT" | tr '}' '\n' | grep -o '"id": "[0-9]*"' | grep -o '[0-9]*'); do
	[ "$ID" = "$FID" ] && continue
	[ "$ID" = "$LID" ] && continue
	curl -s --max-time 3 -X PUT -H 'Content-Type: application/json' -d '{"selected":false}' "$API/outputs/$ID" >/dev/null 2>&1
done
curl -s --max-time 3 -X PUT -H 'Content-Type: application/json' -d '{"selected":true}' "$API/outputs/$FID" >/dev/null 2>&1
[ -n "$LID" ] && curl -s --max-time 3 -X PUT -H 'Content-Type: application/json' -d '{"selected":true}' "$API/outputs/$LID" >/dev/null 2>&1
exit 0
