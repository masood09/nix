"""Sim wake: start sim mode from the Moza wheelbase, end it when the base goes.

The gesture is a sequence of button taps, 301 then 300 then 643, each within
STEP seconds of the one before (measured on 2026-12-29: about 0.7 s apart when
tapped on purpose). Any other button, or a tap that comes too late, starts the
sequence over. A match creates ACTIVE; console-mode sees the file and runs the
Steam session on the monitor. When the wheelbase leaves USB (it was switched
off) and stays gone for GRACE seconds, the listener removes ACTIVE and the mode
ends. A shorter dropout, a USB hiccup mid-race, changes nothing.

While the Pit House VM runs (AWAY_FLAG exists) the base is away on purpose and
its absence does not end sim mode; the grace period counts from when the flag
goes.

The running mode wins: while console mode runs (its mode file says console,
or the marker exists with no mode file) a gesture is logged and ignored, so
the listener never takes the display from a running game. ACTIVE is never
written then, and console-mode ignores it too if it ever appears.

Nothing here talks to Home Assistant or the TV: sim mode is local to ixian.

Only the standard library: input events are read straight from /dev/input
(struct input_event), the device is found by its stable by-id name. Every
path, code and time can be overridden through the environment (SIM_WAKE_*),
which is how the tests drive it with a FIFO and short times.
"""

import glob
import os
import select
import struct
import sys
import time

PATTERN = os.environ.get("SIM_WAKE_PATTERN", "/dev/input/by-id/*MOZA_R5_Base*event-joystick")
ACTIVE = os.environ.get("SIM_WAKE_ACTIVE", "/run/console-mode/sim")
CONSOLE_DIR = os.environ.get("SIM_WAKE_CONSOLE_DIR", "/run/console-mode")
# While the Pit House VM runs it owns the wheel, so the base is gone from Linux
# on purpose: its disappearance must not end sim mode (see _moza-vm.nix).
AWAY_FLAG = os.environ.get("SIM_WAKE_AWAY_FLAG", "/run/moza-vm/active")
SEQUENCE = [int(code) for code in os.environ.get("SIM_WAKE_SEQUENCE", "301,300,643").split(",")]
STEP = float(os.environ.get("SIM_WAKE_STEP", "2.0"))  # seconds allowed between taps
GRACE = float(os.environ.get("SIM_WAKE_GRACE", "30.0"))  # seconds the base may be gone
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
    """The wheelbase's input device and how far through the sequence it is."""

    def __init__(self):
        self.path = None
        self.node = None
        self.fd = None
        self.progress = 0
        self.last_tap = 0.0

    def open(self):
        for path in glob.glob(PATTERN):
            try:
                node = node_id(path)
                fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
            except OSError:
                continue
            self.path, self.node, self.fd = path, node, fd
            self.progress = 0
            return True
        return False

    def close(self):
        if self.fd is not None:
            try:
                os.close(self.fd)
            except OSError:
                pass
        self.path = self.node = self.fd = None
        self.progress = 0

    def stale(self):
        """The device node is gone or was replaced (the base was switched off and on)."""
        if self.path is None:
            return False
        try:
            return node_id(self.path) != self.node
        except OSError:
            return True

    def tap(self, code, now):
        """Count one button press; True when it completes the sequence."""
        if self.progress > 0 and now - self.last_tap > STEP:
            self.progress = 0
        if code == SEQUENCE[self.progress]:
            self.progress += 1
        elif code == SEQUENCE[0]:
            self.progress = 1
        else:
            self.progress = 0
        self.last_tap = now
        if self.progress == len(SEQUENCE):
            self.progress = 0
            return True
        return False

    def feed(self, data, now):
        """Read the presses in a chunk of events; True if one completed the sequence."""
        matched = False
        for offset in range(0, len(data) - EVENT.size + 1, EVENT.size):
            _, _, kind, code, value = EVENT.unpack_from(data, offset)
            if kind == EV_KEY and value == 1 and self.tap(code, now):
                matched = True
        return matched


def main():
    wheel = Wheel()
    gone_since = None
    sequence = ", ".join(str(code) for code in SEQUENCE)
    # A restart of this unit mid-race keeps ACTIVE (the runtime directory is
    # preserved); if the base is not there afterwards, the grace starts now.
    present = wheel.open()
    if present:
        log(f"watching {wheel.path}: tap {sequence}")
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
                    log(f"{os.path.basename(wheel.path)}: connected; tap {sequence}")
                gone_since = None
            elif gone_since is not None and now - gone_since >= GRACE and os.path.exists(ACTIVE):
                if os.path.exists(AWAY_FLAG):
                    # The Pit House VM has the wheel; start counting again when it is back.
                    gone_since = now
                else:
                    log(f"wheelbase gone for {now - gone_since:.0f}s: ending sim mode")
                    set_active(False)
            time.sleep(TICK)
            continue

        ready, _, _ = select.select([wheel.fd], [], [], TICK)
        if not ready:
            continue
        try:
            data = os.read(wheel.fd, EVENT.size * 64)
        except OSError:
            data = b""
        if not data:
            log(f"{os.path.basename(wheel.path)}: disconnected")
            wheel.close()
            gone_since = time.monotonic()
            continue
        if wheel.feed(data, time.monotonic()):
            if os.path.exists(ACTIVE):
                log("gesture: sim mode is already on")
            elif console_running():
                log("gesture ignored: console mode is running")
            else:
                log("gesture: starting sim mode")
                set_active(True)


if __name__ == "__main__":
    sys.exit(main())
