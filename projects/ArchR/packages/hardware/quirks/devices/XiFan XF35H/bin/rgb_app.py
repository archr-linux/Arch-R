#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
"""Stick RGB LED menu for the XiFan XF35H. Needs only SDL2."""
import ctypes as C
import glob, os, select, struct, subprocess, sys, time

DIR = os.path.dirname(os.path.abspath(__file__))

MODES = [
    # column 1: solid colors
    ("RED", "Red", (255, 40, 40)), ("GREEN", "Green", (40, 220, 70)),
    ("BLUE", "Blue", (60, 110, 255)), ("WHITE", "White", (240, 240, 240)),
    ("ORANGE", "Orange", (255, 150, 30)), ("PURPLE", "Purple", (170, 70, 230)),
    ("CYAN", "Cyan", (40, 220, 230)), ("RAINBOW", "Flow", None),
    ("OFF", "OFF", (70, 70, 80)),
    # column 2: breathing
    ("PULSE RED", "Breathing_Red", (255, 40, 40)),
    ("PULSE GREEN", "Breathing_Green", (40, 220, 70)),
    ("PULSE BLUE", "Breathing_Blue", (60, 110, 255)),
    ("PULSE WHITE", "Breathing_White", (240, 240, 240)),
    ("PULSE ORANGE", "Breathing_Orange", (255, 150, 30)),
    ("PULSE PURPLE", "Breathing_Purple", (170, 70, 230)),
    ("PULSE CYAN", "Breathing_Cyan", (40, 220, 230)),
    ("PULSE ALL", "Breathing", None),
]
ROWS = 9

# 5x7 font
FONT = {k: v.split() for k, v in {
 "A":"01110 10001 10001 11111 10001 10001 10001","B":"11110 10001 10001 11110 10001 10001 11110",
 "C":"01110 10001 10000 10000 10000 10001 01110","D":"11110 10001 10001 10001 10001 10001 11110",
 "E":"11111 10000 10000 11110 10000 10000 11111","F":"11111 10000 10000 11110 10000 10000 10000",
 "G":"01110 10001 10000 10111 10001 10001 01110","H":"10001 10001 10001 11111 10001 10001 10001",
 "I":"11111 00100 00100 00100 00100 00100 11111","J":"00111 00010 00010 00010 00010 10010 01100",
 "K":"10001 10010 10100 11000 10100 10010 10001","L":"10000 10000 10000 10000 10000 10000 11111",
 "M":"10001 11011 10101 10101 10001 10001 10001","N":"10001 11001 10101 10011 10001 10001 10001",
 "O":"01110 10001 10001 10001 10001 10001 01110","P":"11110 10001 10001 11110 10000 10000 10000",
 "Q":"01110 10001 10001 10001 10101 10010 01101","R":"11110 10001 10001 11110 10100 10010 10001",
 "S":"01111 10000 10000 01110 00001 00001 11110","T":"11111 00100 00100 00100 00100 00100 00100",
 "U":"10001 10001 10001 10001 10001 10001 01110","V":"10001 10001 10001 10001 10001 01010 00100",
 "W":"10001 10001 10001 10101 10101 10101 01010","X":"10001 10001 01010 00100 01010 10001 10001",
 "Y":"10001 10001 01010 00100 00100 00100 00100","Z":"11111 00001 00010 00100 01000 10000 11111",
 "-":"00000 00000 00000 11111 00000 00000 00000",":":"00000 00100 00000 00000 00000 00100 00000",
}.items()}

# joypad codes (evdev), as in the device tree
UP, DOWN, LEFT, RIGHT = 0x220, 0x221, 0x222, 0x223
BTN_A, BTN_B = 0x131, 0x130


class Rect(C.Structure):
    _fields_ = [(n, C.c_int) for n in "xywh"]


class Surface(C.Structure):
    _fields_ = [("flags", C.c_uint32), ("format", C.c_void_p),
                ("w", C.c_int), ("h", C.c_int)]


sdl = C.CDLL("libSDL2-2.0.so.0")
sdl.SDL_CreateWindow.restype = C.c_void_p
sdl.SDL_CreateWindow.argtypes = [C.c_char_p] + [C.c_int] * 4 + [C.c_uint32]
sdl.SDL_GetWindowSurface.restype = C.POINTER(Surface)
sdl.SDL_GetWindowSurface.argtypes = [C.c_void_p]
sdl.SDL_MapRGB.restype = C.c_uint32
sdl.SDL_MapRGB.argtypes = [C.c_void_p] + [C.c_uint8] * 3
sdl.SDL_FillRect.argtypes = [C.POINTER(Surface), C.POINTER(Rect), C.c_uint32]
sdl.SDL_UpdateWindowSurface.argtypes = [C.c_void_p]
sdl.SDL_GetError.restype = C.c_char_p


def fill(s, x, y, w, h, color):
    sx, sy = s.contents.w / 640, s.contents.h / 480
    r = Rect(int(x * sx), int(y * sy), max(1, int((x + w) * sx) - int(x * sx)),
             max(1, int((y + h) * sy) - int(y * sy)))
    sdl.SDL_FillRect(s, C.byref(r), sdl.SDL_MapRGB(s.contents.format, *color))


def text(s, x, y, msg, size, color):
    for ch in msg:
        for row, bits in enumerate(FONT.get(ch, [])):
            for col, bit in enumerate(bits):
                if bit == "1":
                    fill(s, x + col * size, y + row * size, size, size, color)
        x += 6 * size


def draw(win, sel, active, status):
    s = sdl.SDL_GetWindowSurface(win)
    fill(s, 0, 0, 640, 480, (18, 18, 26))
    text(s, 24, 18, "STICK RGB LEDS", 4, (255, 255, 255))
    for i, (label, mode, color) in enumerate(MODES):
        x, y = 20 + (i // ROWS) * 310, 70 + (i % ROWS) * 40
        if i == sel:
            fill(s, x, y, 290, 36, (60, 60, 90))
            fill(s, x, y, 4, 36, (255, 255, 255))
        if color:
            fill(s, x + 14, y + 8, 20, 20, color)
        else:
            for n, c in enumerate([(255, 40, 40), (255, 210, 30), (40, 220, 70), (60, 110, 255)]):
                fill(s, x + 14 + n * 5, y + 8, 5, 20, c)
        text(s, x + 46, y + 11, label, 2, (255, 255, 255) if i == sel else (170, 170, 185))
        if mode == active:
            fill(s, x + 270, y + 14, 8, 8, (255, 255, 255))
    text(s, 24, 446, status, 2, (150, 200, 255))
    sdl.SDL_UpdateWindowSurface(win)


def current():
    try:
        with open("/storage/.config/rgb-modo") as f:
            return f.read().strip()
    except OSError:
        return "Flow"


def apply(mode):
    r = subprocess.run(["sh", os.path.join(DIR, "rgb.sh"), mode],
                       capture_output=True, text=True, timeout=10)
    if r.returncode:
        print(r.stdout, r.stderr, file=sys.stderr, flush=True)
    return r.returncode == 0


def move(sel, code):
    n = len(MODES)
    if code == UP:
        return (sel - 1) % n
    if code == DOWN:
        return (sel + 1) % n
    other = sel + ROWS if sel < ROWS else sel - ROWS
    return min(other, n - 1)


def main():
    if sdl.SDL_Init(0x20):  # video
        sys.exit("SDL: %s" % sdl.SDL_GetError())
    win = sdl.SDL_CreateWindow(b"RGB", 0, 0, 640, 480, 0x1001)  # fullscreen
    if not win:
        sys.exit("SDL: %s" % sdl.SDL_GetError())
    sdl.SDL_ShowCursor(0)

    pads = []
    for p in glob.glob("/dev/input/event*"):
        try:
            pads.append(os.open(p, os.O_RDONLY | os.O_NONBLOCK))
        except OSError:
            pass

    active = current()
    sel = next((i for i, m in enumerate(MODES) if m[1] == active), 0)
    hint = "A: APPLY    B: EXIT"
    status, last = hint, (0, 0.0)
    event = C.create_string_buffer(64)
    while True:
        while sdl.SDL_PollEvent(event):
            if struct.unpack_from("I", event.raw)[0] == 0x100:  # SDL_QUIT
                return
        draw(win, sel, active, status)
        ready = select.select(pads, [], [], 0.1)[0] if pads else time.sleep(0.1) or []
        for fd in ready:
            try:
                data = os.read(fd, 24 * 64)
            except OSError:
                pads.remove(fd)
                continue
            for off in range(0, len(data) - 23, 24):
                _, _, etype, code, value = struct.unpack_from("llHHi", data, off)
                if etype != 1 or value != 1:
                    continue
                if (code, True) == (last[0], time.monotonic() - last[1] < 0.05):
                    continue  # same button from two devices
                last = (code, time.monotonic())
                if code == BTN_B:
                    return
                if code in (UP, DOWN, LEFT, RIGHT):
                    sel, status = move(sel, code), hint
                elif code == BTN_A:
                    draw(win, sel, active, "APPLYING")
                    if apply(MODES[sel][1]):
                        active, status = MODES[sel][1], "APPLIED    B: EXIT"
                    else:
                        status = "ERROR: SEE RGB-APP.LOG"


if __name__ == "__main__":
    try:
        main()
    finally:
        sdl.SDL_Quit()
