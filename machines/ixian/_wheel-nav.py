"""Wheel nav: drive Steam's menus from the Moza wheel's buttons.

Steam sees the wheelbase only as a plain joystick and never uses it to move
around its own UI. This listener turns the wheel's D-pad, A, B, Home and Menu
(codes measured on the host on 2026-12-29) into keys of a virtual keyboard
(uinput), which Steam's interface already answers: arrows, Enter, Escape,
Shift+Tab for Steam's menu (Home) and F9 for the options menu (Menu). X and Y
are not mapped.

It types only while Steam's own UI is in front (Gamescope's focused app is
STEAM_UI), never inside a game: a wheel button pressed during a race must not
also send a key to the game. A key whose press was typed always gets its
release, even if the focus moved in between, so nothing sticks down.

Only the standard library. The focused app comes from xprop on Gamescope's
Xwayland display, as in _game-state.py. For the tests, WHEEL_NAV_OUT replaces
/dev/uinput with a file or FIFO that receives the input_event structs, and
WHEEL_NAV_FOCUS_FILE replaces xprop with a file holding the focused app id.
"""

import fcntl
import glob
import os
import re
import select
import struct
import subprocess
import sys
import time

PATTERN = os.environ.get("WHEEL_NAV_PATTERN", "/dev/input/by-id/*MOZA_R5_Base*event-joystick")
OUT = os.environ.get("WHEEL_NAV_OUT", "")
FOCUS_FILE = os.environ.get("WHEEL_NAV_FOCUS_FILE", "")
XPROP = sys.argv[1] if len(sys.argv) > 1 else "xprop"
DISPLAY = os.environ.get("WHEEL_NAV_DISPLAY", ":0")
STEAM_UI = 769
TICK = float(os.environ.get("WHEEL_NAV_TICK", "0.25"))

# wheel button code -> Linux key codes, pressed in order and released in reverse
KEY_ESC, KEY_TAB, KEY_ENTER, KEY_LEFTSHIFT = 1, 15, 28, 42
KEY_F9, KEY_UP, KEY_LEFT, KEY_RIGHT, KEY_DOWN = 67, 103, 105, 106, 108
DEFAULT_MAP = {
    292: [KEY_UP],  # D-pad up
    293: [KEY_RIGHT],  # D-pad right
    294: [KEY_DOWN],  # D-pad down
    295: [KEY_LEFT],  # D-pad left
    288: [KEY_ENTER],  # A
    289: [KEY_ESC],  # B
    632: [KEY_LEFTSHIFT, KEY_TAB],  # Home: Steam's menu
    645: [KEY_F9],  # Menu: the options menu
}
# WHEEL_NAV_MAP="290:103,291:42+15" adds or replaces entries (button:key[+key]).
EXTRA = os.environ.get("WHEEL_NAV_MAP", "")
KEYMAP = {button: list(keys) for button, keys in DEFAULT_MAP.items()}
for pair in filter(None, EXTRA.split(",")):
    button, keys = pair.split(":")
    KEYMAP[int(button)] = [int(key) for key in keys.split("+")]

EV_SYN, EV_KEY = 0, 1
EVENT = struct.Struct("llHHi")
# <linux/uinput.h>
UI_SET_EVBIT = 0x40045564
UI_SET_KEYBIT = 0x40045565
UI_DEV_SETUP = 0x405C5503
UI_DEV_CREATE = 0x5501
UI_DEV_DESTROY = 0x5502


def log(message):
    print(message, flush=True)


def node_id(path):
    st = os.stat(path)
    return (st.st_dev, st.st_ino, st.st_rdev)


def steam_ui_in_front():
    if FOCUS_FILE:
        try:
            with open(FOCUS_FILE) as f:
                return f.read().strip() == str(STEAM_UI)
        except OSError:
            return False
    try:
        out = subprocess.run(
            [XPROP, "-display", DISPLAY, "-root", "GAMESCOPE_FOCUSED_APP"],
            capture_output=True, text=True, timeout=2,
        ).stdout
    except (OSError, subprocess.TimeoutExpired):
        return False
    match = re.search(r"=\s*(\d+)", out)
    return bool(match) and int(match.group(1)) == STEAM_UI


class Keyboard:
    """The virtual keyboard: /dev/uinput, or the test sink in WHEEL_NAV_OUT."""

    def __init__(self):
        if OUT:
            self.fd = os.open(OUT, os.O_WRONLY)
            self.real = False
            return
        self.fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
        self.real = True
        fcntl.ioctl(self.fd, UI_SET_EVBIT, EV_KEY)
        for key in {key for keys in KEYMAP.values() for key in keys}:
            fcntl.ioctl(self.fd, UI_SET_KEYBIT, key)
        setup = struct.pack("HHHH80sI", 0x06, 0x1209, 0x0001, 1, b"ixian wheel navigation", 0)
        fcntl.ioctl(self.fd, UI_DEV_SETUP, setup)
        fcntl.ioctl(self.fd, UI_DEV_CREATE)

    def send(self, keys, value):
        """Press (1) the keys in order, or release (0) them in reverse, in one write."""
        ordered = keys if value else list(reversed(keys))
        data = b"".join(EVENT.pack(0, 0, EV_KEY, key, value) for key in ordered)
        os.write(self.fd, data + EVENT.pack(0, 0, EV_SYN, 0, 0))

    def close(self):
        if self.real:
            try:
                fcntl.ioctl(self.fd, UI_DEV_DESTROY)
            except OSError:
                pass
        os.close(self.fd)


def main():
    keyboard = Keyboard()
    log(f"virtual keyboard ready; buttons {sorted(KEYMAP)} type while Steam's UI (app {STEAM_UI}) is in front")
    fd = None
    path = node = None
    down = {}  # wheel button -> key typed down, awaiting its release
    while True:
        if fd is not None:
            try:
                gone = node_id(path) != node
            except OSError:
                gone = True
            if gone:
                log(f"{os.path.basename(path)}: disconnected")
                os.close(fd)
                fd = None
                for keys in down.values():
                    keyboard.send(keys, 0)
                down.clear()
        if fd is None:
            for candidate in glob.glob(PATTERN):
                try:
                    node = node_id(candidate)
                    fd = os.open(candidate, os.O_RDONLY | os.O_NONBLOCK)
                    path = candidate
                    log(f"{os.path.basename(path)}: connected")
                    break
                except OSError:
                    continue
            if fd is None:
                time.sleep(TICK)
                continue
        ready, _, _ = select.select([fd], [], [], TICK)
        if not ready:
            continue
        try:
            data = os.read(fd, EVENT.size * 64)
        except OSError:
            data = b""
        if not data:
            os.close(fd)
            fd = None
            continue
        for offset in range(0, len(data) - EVENT.size + 1, EVENT.size):
            _, _, kind, code, value = EVENT.unpack_from(data, offset)
            if kind != EV_KEY or code not in KEYMAP:
                continue
            if value == 1:
                if steam_ui_in_front():
                    down[code] = KEYMAP[code]
                    keyboard.send(KEYMAP[code], 1)
            elif value == 0 and code in down:
                keyboard.send(down.pop(code), 0)


if __name__ == "__main__":
    sys.exit(main())
