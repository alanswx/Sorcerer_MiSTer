#!/usr/bin/env python3
"""Type text on a MiSTer through a virtual USB keyboard (/dev/uinput), run on the MiSTer itself.

  python3 mister_type.py 'LO\\n'        \\n Return, \\b Backspace; capitals and shifted characters are typed with Shift held;
                                       punctuation as on a US PC keyboard
  python3 mister_type.py --key 88       one key by Linux keycode (88 = F12)

Unlike a remote API that sends Shift and the key within a few milliseconds, Shift is held down
around each key long enough for a machine that scans its keyboard (the Sorcerer monitor) to see
it. Standard library only (fcntl ioctls, the legacy uinput_user_dev setup); 32-bit ARM layout.
"""
import fcntl, os, struct, sys, time

UI_SET_EVBIT, UI_SET_KEYBIT = 0x40045564, 0x40045565
UI_DEV_CREATE, UI_DEV_DESTROY = 0x5501, 0x5502
EV_SYN, EV_KEY = 0, 1
SHIFT = 42

KEYS = {c: k for c, k in zip('1234567890', [2, 3, 4, 5, 6, 7, 8, 9, 10, 11])}
KEYS.update({c: k for c, k in zip('qwertyuiop', range(16, 26))})
KEYS.update({c: k for c, k in zip('asdfghjkl', range(30, 39))})
KEYS.update({c: k for c, k in zip('zxcvbnm', range(44, 51))})
KEYS.update({' ': 57, '\n': 28})
# punctuation as on a US PC keyboard (the core's default OSD Keyboard PC): (Linux keycode, shift)
PUNCT = {'-': (12, 0), '_': (12, 1), '=': (13, 0), '+': (13, 1), '[': (26, 0), '{': (26, 1),
         ']': (27, 0), '}': (27, 1), ';': (39, 0), ':': (39, 1), "'": (40, 0), '"': (40, 1),
         '`': (41, 0), '~': (41, 1), '\\': (43, 0), '|': (43, 1), ',': (51, 0), '<': (51, 1),
         '.': (52, 0), '>': (52, 1), '/': (53, 0), '?': (53, 1)}
PUNCT.update({c: (k, 1) for c, k in zip('!@#$%^&*()', [2, 3, 4, 5, 6, 7, 8, 9, 10, 11])})
EVENT = struct.Struct('llHHi')          # struct input_event on 32-bit ARM


def emit(fd, typ, code, val):
    t = time.time()
    os.write(fd, EVENT.pack(int(t), int((t % 1) * 1e6), typ, code, val))


def press(fd, code, down):
    emit(fd, EV_KEY, code, 1 if down else 0)
    emit(fd, EV_SYN, 0, 0)


def tap(fd, code, shift=False, hold=0.06):
    if shift:
        press(fd, SHIFT, True); time.sleep(hold)
    press(fd, code, True); time.sleep(hold)
    press(fd, code, False); time.sleep(hold)
    if shift:
        press(fd, SHIFT, False); time.sleep(hold)


def main():
    a = sys.argv[1:]
    fd = os.open('/dev/uinput', os.O_WRONLY | os.O_NONBLOCK)
    fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
    for k in range(1, 128):
        fcntl.ioctl(fd, UI_SET_KEYBIT, k)
    name = b'hwtest-keyboard'
    dev = name.ljust(80, b'\0') + struct.pack('HHHH', 3, 0x1234, 0x5678, 1) + struct.pack('I', 0) + b'\0' * (4 * 64 * 4)
    os.write(fd, dev)
    fcntl.ioctl(fd, UI_DEV_CREATE)
    time.sleep(1.5)                     # Main picks up the new keyboard
    try:
        if a and a[0] == '--key':
            tap(fd, int(a[1]))
        else:
            for c in ' '.join(a).replace('\\n', '\n').replace('\\b', '\b'):
                if c == '\b':
                    tap(fd, 14)                         # Backspace
                elif c.isalpha() and c.isupper():
                    tap(fd, KEYS[c.lower()], True)
                elif c in PUNCT:
                    tap(fd, PUNCT[c][0], bool(PUNCT[c][1]))
                else:
                    tap(fd, KEYS[c])
        time.sleep(0.3)
    finally:
        fcntl.ioctl(fd, UI_DEV_DESTROY)
        os.close(fd)


if __name__ == '__main__':
    main()
