#!/usr/bin/env python3
"""A pretend Xbox 360 pad on Linux, for testing controller support without one.

  scripts/virtual_gamepad.py "a down*3 rb wait:2 ly=1:0.8 b"

Each word is pressed and let go: a b x y lb rb start select up down left right
(name*3 repeats), wait:SECONDS, or an axis held for a time (lx ly rx ry = -1..1,
lt rt = 0..1). Needs write access to /dev/uinput. Unplugs when done.
"""
import fcntl, os, struct, sys, time

KEYS = dict(a=0x130, b=0x131, x=0x133, y=0x134, lb=0x136, rb=0x137, select=0x13A, start=0x13B, guide=0x13C, l3=0x13D, r3=0x13E)
AXES = dict(lx=0, ly=1, lt=2, rx=3, ry=4, rt=5, hx=16, hy=17)
HAT = dict(up=("hy", -1), down=("hy", 1), left=("hx", -1), right=("hx", 1))
UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_ABSBIT, UI_DEV_CREATE, UI_DEV_DESTROY = 0x40045564, 0x40045565, 0x40045567, 0x5501, 0x5502


def span(axis):
    return (0, 255) if axis in ("lt", "rt") else (-1, 1) if axis in ("hx", "hy") else (-32768, 32767)


def main():
    fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
    for ev in (1, 3):
        fcntl.ioctl(fd, UI_SET_EVBIT, ev)
    for code in KEYS.values():
        fcntl.ioctl(fd, UI_SET_KEYBIT, code)
    top, low = [0] * 64, [0] * 64
    for name, code in AXES.items():
        fcntl.ioctl(fd, UI_SET_ABSBIT, code)
        low[code], top[code] = span(name)
    # struct uinput_user_dev: name, id (USB, Microsoft, 360 pad), ff, absmax, absmin, fuzz, flat
    os.write(fd, struct.pack("80s4HI256i", b"PARABOLA virtual pad", 3, 0x045E, 0x028E, 0x114, 0, *top, *low, *[0] * 128))
    fcntl.ioctl(fd, UI_DEV_CREATE)

    def send(kind, code, value):
        os.write(fd, struct.pack("llHHi", 0, 0, kind, code, value) + struct.pack("llHHi", 0, 0, 0, 0, 0))

    def axis(name, v):
        send(3, AXES[name], round(v * span(name)[1]))

    time.sleep(1.5)  # udev has to set the permissions first
    try:
        for word in " ".join(sys.argv[1:]).split():
            name, _, times = word.partition("*")
            if name.startswith("wait:"):
                time.sleep(float(name[5:]))
            elif "=" in name:
                which, value = name.split("=")
                value, _, secs = value.partition(":")
                axis(which, float(value))
                time.sleep(float(secs or 0.15))
                axis(which, 0)
                time.sleep(0.1)
            else:
                for _ in range(int(times or 1)):
                    press = (lambda on: axis(HAT[name][0], HAT[name][1] * on)) if name in HAT else (lambda on: send(1, KEYS[name], on))
                    press(1)
                    time.sleep(0.12)
                    press(0)
                    time.sleep(0.2)
    finally:
        fcntl.ioctl(fd, UI_DEV_DESTROY)


main()
