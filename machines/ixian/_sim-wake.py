"""Sim wake: start sim mode from the Moza wheelbase, end it when the base goes.

Hold any two wheel buttons (both paddles, say) for HOLD seconds and the
listener creates ACTIVE; console-mode sees the file and runs the Steam
session on the monitor. When the wheelbase leaves USB (it was switched off)
and stays gone for GRACE seconds, the listener removes ACTIVE and the mode
ends. A shorter dropout, a USB hiccup mid-race, changes nothing.

The running mode wins: while console mode runs (its mode file says console,
or the marker exists with no mode file) a gesture is logged and ignored, so
the listener never takes the display from a running game. ACTIVE is never
written then, and console-mode ignores it too if it ever appears.

Nothing here talks to Home Assistant or the TV: sim mode is local to ixian.

Only the standard library: input events are read straight from /dev/input
(struct input_event), the device is found by its stable by-id name. Every
path and time can be overridden through the environment (SIM_WAKE_*), which is
how the tests drive it with a FIFO and short times.
"""

import glob
import os
import select
import struct
import sys
import time

PATTERN = os.environ.get("SIM_WAKE_PATTERN", "/dev/input/by-id/*MOZA_R5_Base*event-joystick")
ACTIVE = os.environ.get("SIM_WAKE_ACTIVE", "/run/sim-wake/active")
CONSOLE_DIR = os.environ.get("SIM_WAKE_CONSOLE_DIR", "/run/console-mode")
HOLD = float(os.environ.get("SIM_WAKE_HOLD", "2.0"))  # seconds two buttons are held
GRACE = float(os.environ.get("SIM_WAKE_GRACE", "30.0"))  # seconds the base may be gone
BUTTONS = int(os.environ.get("SIM_WAKE_BUTTONS", "2"))  # buttons held together
TICK = float(os.environ.get("SIM_WAKE_TICK", "0.25"))
EV_KEY = 1
EVENT = struct.Struct("llHHi")


def log(message):
    print(message, flush=True)


def node_id(path):
    """Identity of the device node behind a by-id link; a reconnect makes a new node."""
    st = os.stat(path)
    return (st.st_dev, st.st_ino, st.st_rdev)


def console_running():
    """True while console mode runs: the marker is there and the mode isn't sim."""
    if not os.path.exists(os.path.join(CONSOLE_DIR, "gaming")):
        return False
    try:
        with open(os.path.join(CONSOLE_DIR, "mode")) as f:
            return f.read().strip() != "sim"
    except OSError:
        return True  # a marker with no mode: treat it as the one that must not be disturbed


def set_active(on):
    if on:
        os.makedirs(os.path.dirname(ACTIVE), exist_ok=True)
        with open(ACTIVE, "w") as f:
            f.write("sim\n")
    else:
        try:
            os.remove(ACTIVE)
        except FileNotFoundError:
            pass


class Wheel:
    """The wheelbase's input device and the buttons held on it."""

    def __init__(self):
        self.path = None
        self.node = None
        self.fd = None
        self.pressed = set()
        self.held_since = None
        self.fired = False

    def open(self):
        for path in glob.glob(PATTERN):
            try:
                node = node_id(path)
                fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
            except OSError:
                continue
            self.path, self.node, self.fd = path, node, fd
            self.pressed.clear()
            self.held_since = None
            self.fired = False
            return True
        return False

    def close(self):
        if self.fd is not None:
            try:
                os.close(self.fd)
            except OSError:
                pass
        self.path = self.node = self.fd = None
        self.pressed.clear()
        self.held_since = None

    def stale(self):
        """The device node is gone or was replaced (the base was switched off and on)."""
        if self.path is None:
            return False
        try:
            return node_id(self.path) != self.node
        except OSError:
            return True

    def feed(self, data):
        for offset in range(0, len(data) - EVENT.size + 1, EVENT.size):
            _, _, kind, code, value = EVENT.unpack_from(data, offset)
            if kind != EV_KEY:
                continue
            if value == 1:
                self.pressed.add(code)
            elif value == 0:
                self.pressed.discard(code)

    def gesture(self, now):
        """True once, when BUTTONS buttons have been held together for HOLD seconds."""
        if len(self.pressed) < BUTTONS:
            self.held_since = None
            self.fired = False
            return False
        if self.held_since is None:
            self.held_since = now
        if not self.fired and now - self.held_since >= HOLD:
            self.fired = True
            return True
        return False


def main():
    wheel = Wheel()
    gone_since = None
    # A restart of this unit mid-race keeps ACTIVE (the runtime directory is
    # preserved); if the base is not there afterwards, the grace starts now.
    present = wheel.open()
    if present:
        log(f"watching {wheel.path}: hold {BUTTONS} buttons for {HOLD:g}s")
    else:
        log(f"watching {PATTERN}: the wheelbase is not connected")
        gone_since = time.monotonic()
    if os.path.exists(ACTIVE):
        log("sim mode was already on at start")

    while True:
        now = time.monotonic()

        if wheel.stale():
            log(f"{os.path.basename(wheel.path)}: disconnected")
            wheel.close()
            gone_since = now
        if wheel.fd is None:
            if wheel.open():
                if gone_since is not None and os.path.exists(ACTIVE):
                    log(f"wheelbase back after {now - gone_since:.0f}s; sim mode continues")
                else:
                    log(f"{os.path.basename(wheel.path)}: connected; hold {BUTTONS} buttons for {HOLD:g}s")
                gone_since = None
            elif gone_since is not None and now - gone_since >= GRACE and os.path.exists(ACTIVE):
                log(f"wheelbase gone for {now - gone_since:.0f}s: ending sim mode")
                set_active(False)
            time.sleep(TICK)
            continue

        ready, _, _ = select.select([wheel.fd], [], [], TICK)
        if ready:
            try:
                data = os.read(wheel.fd, EVENT.size * 64)
            except OSError:
                data = b""
            if not data:
                log(f"{os.path.basename(wheel.path)}: disconnected")
                wheel.close()
                gone_since = time.monotonic()
                continue
            wheel.feed(data)
        if wheel.gesture(time.monotonic()):
            if os.path.exists(ACTIVE):
                log("gesture: sim mode is already on")
            elif console_running():
                log("gesture ignored: console mode is running")
            else:
                log("gesture: starting sim mode")
                set_active(True)


if __name__ == "__main__":
    sys.exit(main())
