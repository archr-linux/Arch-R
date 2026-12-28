#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
"""Set the XF35H stick LED mode: one byte on UART2, 9600 8N1.

The MCU is powered by GPIO2_A1, which rgb.sh drives.
"""
import os
import sys
import termios

MODES = {
    "OFF": 0, "Green": 1, "Blue": 2, "Red": 3, "Cyan": 4, "Orange": 5,
    "Purple": 6, "White": 7, "Flow": 8, "Breathing_Green": 17,
    "Breathing_Blue": 18, "Breathing_Red": 19, "Breathing_Cyan": 20,
    "Breathing_Orange": 21, "Breathing_Purple": 22, "Breathing_White": 23,
    "Breathing": 24,
}


def send(code, port="/dev/ttyS1"):
    fd = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    try:
        attr = termios.tcgetattr(fd)
        attr[1] &= ~termios.OPOST
        attr[2] &= ~(termios.CSIZE | termios.CSTOPB | termios.PARENB)
        attr[2] |= termios.CS8 | termios.CREAD | termios.CLOCAL
        attr[4] = attr[5] = termios.B9600
        termios.tcsetattr(fd, termios.TCSANOW, attr)
        os.write(fd, bytes([code]))
        termios.tcdrain(fd)
    finally:
        os.close(fd)


if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in MODES:
        sys.exit("usage: mcu_led.py " + "|".join(MODES))
    send(MODES[sys.argv[1]])
