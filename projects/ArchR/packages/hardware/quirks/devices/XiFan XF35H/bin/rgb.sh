#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
# Usage: rgb.sh [MODE]  (no MODE: the last one chosen, default Flow)
DIR=$(cd "$(dirname "$0")" && pwd)
CONF=/storage/.config/rgb-modo
MODE=${1:-$(cat "$CONF" 2>/dev/null)}
MODE=${MODE:-Flow}

# GPIO2_A1 powers the LED MCU
for c in /sys/class/gpio/gpiochip*; do
    [ "$(cat $c/label)" = gpio2 ] && N=$(($(cat $c/base) + 1))
done
[ -n "$N" ] || { echo "gpio2 not found"; exit 1; }
G=/sys/class/gpio/gpio$N
[ -d $G ] || echo $N > /sys/class/gpio/export || exit 1
WAS=$(cat $G/direction)$(cat $G/value)

if [ "$MODE" = OFF ]; then
    # the OFF command alone leaves the LEDs on here: cut the MCU power too
    [ "$WAS" = out1 ] && python3 "$DIR/mcu_led.py" OFF
    sleep 0.2
    echo low > $G/direction && echo OFF > "$CONF"
    exit
fi

if [ "$WAS" != out1 ]; then
    echo high > $G/direction
    sleep 1
fi
[ -c /dev/ttyS1 ] || { echo "/dev/ttyS1 is missing: check that the XF35H DTB is in use"; exit 1; }
python3 "$DIR/mcu_led.py" "$MODE" && echo "$MODE" > "$CONF"
