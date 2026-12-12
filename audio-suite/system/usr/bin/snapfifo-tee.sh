#!/bin/sh
while true; do
  cat /tmp/snapfifo | tee /tmp/snapfifo_a > /tmp/snapfifo_b
  sleep 0.2
done
