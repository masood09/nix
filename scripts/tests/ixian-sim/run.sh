#!/usr/bin/env bash
# Fake-input tests for ixian's sim mode: the wheel listener (_sim-wake.py) and
# the controller gesture's sim guard (_controller-wake.py). Both read evdev
# devices; here the "device" is a FIFO under a temp directory that the test
# writes input_event structs into, and removing it is a USB disconnect. Times
# are shortened through the listeners' environment overrides.
#
# Usage: scripts/tests/ixian-sim/run.sh   (needs python3, or nix to fetch it)
set -euo pipefail

root="$(cd "$(dirname "$0")/../../.." && pwd)"
if command -v python3 >/dev/null; then
  py="$(command -v python3)"
else
  py="$(nix shell nixpkgs#python3 -c sh -c 'command -v python3')"
fi
tmp="$(mktemp -d)"
pids=()
cleanup() {
  for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
  rm -rf "$tmp"
}
trap cleanup EXIT

fails=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; fails=$((fails + 1)); }
check() { # description, command...
  local what="$1"
  shift
  if "$@"; then pass "$what"; else fail "$what"; fi
}

# ev CODE VALUE: one EV_KEY input_event (24 bytes, little endian) on stdout,
# written in a single write() as the kernel does: a FIFO, unlike evdev, would
# otherwise hand the reader half an event.
ev() {
  # shellcheck disable=SC2059
  printf "\\0\\0\\0\\0\\0\\0\\0\\0\\0\\0\\0\\0\\0\\0\\0\\0\\x01\\0\\x$(printf %02x $(($1 & 255)))\\x$(printf %02x $(($1 >> 8)))\\x$(printf %02x "$2")\\0\\0\\0"
}

# waitfor SECONDS COMMAND...: poll until the command succeeds.
waitfor() {
  local end=$((SECONDS + $1))
  shift
  while ! "$@"; do
    [ "$SECONDS" -lt "$end" ] || return 1
    sleep 0.1
  done
}
gone() { [ ! -e "$1" ]; }
exists() { [ -e "$1" ]; }
logged() { grep -q -- "$2" "$1"; }

# ---------------------------------------------------------------- wheel ----
wheel="$tmp/by-id/usb-Gudsen_MOZA_R5_Base_TEST-if02-event-joystick"
active="$tmp/run/sim-wake/active"
console="$tmp/console"
mkdir -p "$tmp/by-id" "$console"

plug() { mkfifo "$wheel" && exec 3<>"$wheel"; }
unplug() { rm -f "$wheel"; exec 3>&-; }

# tap CODE: one press and release on the wheel. gesture: the real sequence.
tap() { ev "$1" 1 >&3; ev "$1" 0 >&3; sleep "${2:-0.15}"; }
gesture() { tap 301; tap 300; tap 643 0.3; }

simwake() { # LOG
  SIM_WAKE_PATTERN="$tmp/by-id/*MOZA_R5_Base*event-joystick" \
    SIM_WAKE_ACTIVE="$active" SIM_WAKE_CONSOLE_DIR="$console" \
    SIM_WAKE_STEP=0.6 SIM_WAKE_GRACE=2 SIM_WAKE_TICK=0.05 \
    "$py" -u "$root/machines/ixian/_sim-wake.py" >"$1" 2>&1 &
  pids+=("$!")
  sleep 0.5
}

plug
simwake "$tmp/sim.log"

# Anything short of the whole sequence, in order and in time, is not the gesture.
tap 301
sleep 0.8
check "one button of the sequence: no sim mode" gone "$active"

tap 300
tap 301
tap 643 0.3
check "wrong order: no sim mode" gone "$active"

tap 301 1.0
tap 300
tap 643 0.3
check "taps too far apart: no sim mode" gone "$active"

tap 301
tap 999
tap 300
tap 643 0.3
check "another button in between: no sim mode" gone "$active"

# The sequence starts sim mode, also after a stray first tap.
tap 301
gesture
check "sequence: sim mode starts" waitfor 3 exists "$active"

# A dropout shorter than the grace period does not end it.
unplug
sleep 1
plug
sleep 1
check "short dropout: sim mode continues" exists "$active"
check "short dropout: logged" logged "$tmp/sim.log" "sim mode continues"

# The base staying gone for longer than the grace period ends it.
unplug
check "long disconnect: sim mode ends" waitfor 5 gone "$active"
plug
sleep 0.5

# Console mode running: the gesture is ignored and logged, ACTIVE is never written.
mkdir -p "$console"
touch "$console/gaming"
echo console >"$console/mode"
gesture
sleep 0.5
check "console mode running: no sim mode" gone "$active"
check "console mode running: logged" logged "$tmp/sim.log" "gesture ignored: console mode is running"

# A marker with no mode file is treated as console too.
rm "$console/mode"
gesture
sleep 0.5
check "marker without a mode: no sim mode" gone "$active"

# Once console mode is over the gesture works again.
rm "$console/gaming"
gesture
check "console mode over: sim mode starts" waitfor 3 exists "$active"

# A restart of the listener with sim mode on keeps it, and a base that never
# comes back still ends it after the grace period.
kill "${pids[0]}"
wait "${pids[0]}" 2>/dev/null || true
unplug
simwake "$tmp/sim2.log"
check "restart without the base: sim mode kept at first" exists "$active"
check "restart without the base: ends after the grace period" waitfor 5 gone "$active"
kill "${pids[1]}" 2>/dev/null || true

# --------------------------------------------------- controller gesture ----
pad="$tmp/by-id-pad/usb-8BitDo_Ultimate_2_TEST-event-joystick"
mkdir -p "$tmp/by-id-pad" "$tmp/bin" "$tmp/cred"
echo "http://127.0.0.1:9/hook" >"$tmp/cred/webhook-url"
cat >"$tmp/bin/systemctl" <<STUB
#!/bin/sh
echo "\$@" >>"$tmp/systemctl.calls"
STUB
chmod +x "$tmp/bin/systemctl"

# pad_gesture: connect a controller after the listener started, then Start, Home.
pad_gesture() {
  rm -f "$pad" "$tmp/systemctl.calls"
  : >"$tmp/cw.log"
  PATH="$tmp/bin:$PATH" CONTROLLER_WAKE_PATTERN="$tmp/by-id-pad/*8BitDo*event-joystick" \
    CREDENTIALS_DIRECTORY="$tmp/cred" SIM_ACTIVE="$active" \
    "$py" -u "$root/machines/ixian/_controller-wake.py" >"$tmp/cw.log" 2>&1 &
  cwpid=$!
  pids+=("$cwpid")
  sleep 0.8
  mkfifo "$pad"
  exec 4<>"$pad"
  sleep 1
  ev 315 1 >&4
  sleep 0.3
  ev 316 1 >&4
  sleep 1.5
  kill "$cwpid" 2>/dev/null || true
  exec 4>&-
}

rm -f "$active" "$console/gaming" "$console/mode"
pad_gesture
check "controller gesture: asks for the HDMI output" logged "$tmp/systemctl.calls" "display-output@console-early.service"
check "controller gesture: goes on to Home Assistant" logged "$tmp/cw.log" "webhook attempt 1 failed"

mkdir -p "$(dirname "$active")"
echo sim >"$active"
pad_gesture
check "controller gesture in sim mode: ignored" logged "$tmp/cw.log" "gesture ignored: sim mode is running"
check "controller gesture in sim mode: outputs untouched" gone "$tmp/systemctl.calls"
check "controller gesture in sim mode: no webhook" bash -c "! grep -q webhook '$tmp/cw.log'"

echo
if [ "$fails" -eq 0 ]; then
  echo "all passed"
else
  echo "$fails failed"
  echo "--- sim-wake log"
  cat "$tmp/sim.log" "$tmp/sim2.log" 2>/dev/null || true
  echo "--- controller-wake log"
  cat "$tmp/cw.log" 2>/dev/null || true
  exit 1
fi
