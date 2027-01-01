#!/usr/bin/env bash
# Tests for the console-mode controller loop: that sim mode and console mode
# never start over each other, and that the session is stopped before the
# outputs change under it. It runs the real script, built from ixian's unit,
# with systemctl, curl, date, sleep and loginctl replaced by shell functions
# that keep a simulated clock, Home Assistant's answer and a display helper
# that refuses to switch while the session runs (as display-output does). A
# private user and mount namespace makes /run a tmpfs of its own, so nothing
# on the host is touched.
#
# Usage: scripts/tests/console-mode/run.sh
#   CONSOLE_MODE_SCRIPT=/path/to/console-mode  run another build of the script
#   (needs nix to build it, and unprivileged user namespaces; skips without)
#
# The helpers below are called through check, which shellcheck cannot follow,
# and the bash -c checks take their argument as $1 on purpose.
# shellcheck disable=SC2329,SC2016
set -euo pipefail

root="$(cd "$(dirname "$0")/../../.." && pwd)"

if [ "${1:-}" != --inner ]; then
  if ! unshare -Urm true 2>/dev/null; then
    echo "skip: unprivileged user namespaces are not available here"
    # A skip passes the recipe, so say so where a reader of a CI run sees it.
    [ -z "${GITHUB_ACTIONS:-}" ] || echo "::warning title=console-mode test skipped::unprivileged user namespaces are not available on this runner, so the controller was not exercised"
    exit 0
  fi
  script="${CONSOLE_MODE_SCRIPT:-}"
  if [ -z "$script" ]; then
    unit="$(nix build --no-link --print-out-paths \
      "$root#nixosConfigurations.ixian.config.systemd.units.\"console-mode.service\".unit" | tail -1)"
    script="$(sed -n 's/^ExecStart=//p' "$unit/console-mode.service")"
  fi
  [ -x "$script" ] || { echo "no console-mode script at '$script'"; exit 1; }

  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  fails=0
  pass() { echo "ok   $1"; }
  fail() { echo "FAIL $1"; fails=$((fails + 1)); }
  check() { # description, command...
    local what="$1"
    shift
    if "$@"; then pass "$what"; else fail "$what"; fi
  }

  run() { # scenario: runs the script in a namespace, leaves $tmp/<scenario>/*
    mkdir -p "$tmp/$1"
    T="$tmp/$1" SCRIPT="$script" unshare -Urm "$0" --inner "$1" >"$tmp/$1/out.log" 2>&1 || true
  }
  # Line numbers in a scenario's call log of the first and the last call that
  # contains TEXT (empty when there is none).
  first_at() { grep -n -F -- "$1" "$tmp/$2/calls.log" | head -1 | cut -d: -f1 || true; }
  last_at() { grep -n -F -- "$1" "$tmp/$2/calls.log" | tail -1 | cut -d: -f1 || true; }
  # last_before_first A B SCENARIO: the last call A comes before the first call B.
  last_before_first() {
    local a b
    a="$(last_at "$1" "$3")"
    b="$(first_at "$2" "$3")"
    [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]
  }
  # first_before_first A B SCENARIO
  first_before_first() {
    local a b
    a="$(first_at "$1" "$3")"
    b="$(first_at "$2" "$3")"
    [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]
  }
  # first_before_last A B SCENARIO: the first call A comes before the last call B.
  first_before_last() {
    local a b
    a="$(first_at "$1" "$3")"
    b="$(last_at "$2" "$3")"
    [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]
  }
  count() { grep -c -F -- "$1" "$tmp/$2/calls.log" || true; }
  final() { cat "$tmp/$1/final.$2" 2>/dev/null || true; }

  # 1. Sim mode ends while the TV asks for console mode: the sim session must
  #    be stopped before the output changes, then console mode starts.
  run sim-then-console
  check "sim then console: sim session started on the sim output" \
    grep -q "display-output@sim.service" "$tmp/sim-then-console/calls.log"
  check "sim then console: console asked for during sim is ignored and logged" \
    grep -q "console mode asked for while sim mode runs: ignored" "$tmp/sim-then-console/out.log"
  check "sim then console: the console output is switched once, not retried under the session" \
    test "$(count 'display-output@console.service' sim-then-console)" = 1
  check "sim then console: the session is stopped for the switch (idle apply plus this stop)" \
    test "$(count 'stop display-manager.service' sim-then-console)" = 2
  check "sim then console: the last stop comes before the console output" \
    last_before_first "stop display-manager.service" "start display-output@console.service" sim-then-console
  check "sim then console: the session starts again after the console output" \
    first_before_last "start display-output@console.service" "start display-manager.service" sim-then-console
  check "sim then console: ends on the console output, mode console" \
    test "$(final sim-then-console output | cut -d' ' -f1)" = console -a "$(final sim-then-console mode)" = console
  check "sim then console: the session is up at the end" \
    test "$(final sim-then-console dm)" = 1
  check "sim then console: no apply left incomplete" \
    bash -c '! grep -q "incomplete" "$1"' _ "$tmp/sim-then-console/out.log"

  # 2. Both at once: the sim request and Home Assistant's "on" together. Sim
  #    wins, console mode waits for sim mode to end.
  run both-at-once
  check "both at once: sim starts first" \
    test "$(grep -m1 -o 'display-output@[a-z]*' "$tmp/both-at-once/calls.log")" = "display-output@sim"
  check "both at once: the console output is switched once, after the session was stopped" \
    test "$(count 'display-output@console.service' both-at-once)" = 1
  check "both at once: the session is stopped exactly once" \
    bash -c 'test "$(grep -c -F "stop display-manager.service" "$1/calls.log")" = 1' _ "$tmp/both-at-once"
  check "both at once: the session stop comes after sim started" \
    first_before_first "start display-output@sim.service" "stop display-manager.service" both-at-once
  check "both at once: and that stop comes before the console output" \
    last_before_first "stop display-manager.service" "start display-output@console.service" both-at-once
  check "both at once: console is the final mode" \
    test "$(final both-at-once mode)" = console

  # 3. A sim request while console mode runs is dropped, not queued: it must
  #    not start sim mode when console mode ends.
  run console-then-sim-request
  check "console mode running: a sim request is ignored and logged" \
    grep -q "sim mode asked for while console mode runs: ignored" "$tmp/console-then-sim-request/out.log"
  check "console mode running: the session is never restarted for it" \
    test "$(count 'start display-manager.service' console-then-sim-request)" = 1
  check "console mode running: the ignored request file is removed" \
    bash -c '! grep -q "^sim-file-at-end" "$1/final.sim"' _ "$tmp/console-then-sim-request"
  check "console mode ended: sim mode does not start from the old request" \
    test "$(count 'display-output@sim.service' console-then-sim-request)" = 0
  check "console mode ended: back to idle, no session" \
    test "$(final console-then-sim-request dm)" = 0 -a "$(final console-then-sim-request output | cut -d' ' -f1)" = idle

  # 4. A retry must never kill a running session: a failed apply (Strata would
  #    not stop) is retried while the session already runs on the right output.
  run retry-keeps-session
  check "retry: the first apply fails and is retried" \
    grep -q "incomplete; retrying" "$tmp/retry-keeps-session/out.log"
  check "retry: the running session is never stopped" \
    test "$(count 'stop display-manager.service' retry-keeps-session)" = 0
  check "retry: sim mode is complete in the end" \
    test "$(final retry-keeps-session mode)" = sim -a "$(final retry-keeps-session dm)" = 1

  # 5. Sim mode ends while the TV asks for console mode, and stopping the
  #    session fails once: nothing is switched under the running session, the
  #    apply is retried, and then completes on the console output.
  run stop-fails-once
  check "stop fails: the failed stop is logged and the apply retried" \
    bash -c 'grep -q "stopping display-manager.service failed" "$1/out.log" && grep -q "incomplete; retrying" "$1/out.log"' _ "$tmp/stop-fails-once"
  check "stop fails: the output is not switched under the session" \
    test "$(count 'display-output@console.service' stop-fails-once)" = 1
  check "stop fails: that one switch comes after the stop that worked" \
    last_before_first "stop display-manager.service" "start display-output@console.service" stop-fails-once
  check "stop fails: idle apply, the failed stop and the good one" \
    test "$(count 'stop display-manager.service' stop-fails-once)" = 3
  check "stop fails: ends on the console output with the session up" \
    test "$(final stop-fails-once output | cut -d' ' -f1)" = console -a "$(final stop-fails-once dm)" = 1

  echo
  if [ "$fails" -eq 0 ]; then
    echo "all passed"
  else
    echo "$fails failed"
    for s in sim-then-console both-at-once console-then-sim-request retry-keeps-session stop-fails-once; do
      echo "--- $s: calls"
      cat "$tmp/$s/calls.log" 2>/dev/null || true
      echo "--- $s: output"
      cat "$tmp/$s/out.log" 2>/dev/null || true
    done
    exit 1
  fi
  exit 0
fi

# ---------------------------------------------------------------- inner ----
# Runs inside the namespace: /run is ours, the stubs stand in for systemd.
scenario="$2"
export T SCRIPT scenario
# On NixOS the tools are found through /run/current-system, which the tmpfs
# below hides: put their real directory on PATH first.
PATH="$(dirname "$(readlink -f "$(command -v cat)")"):$PATH"
export PATH
mount -t tmpfs tmpfs /run
mkdir -p /run/console-mode /run/display-output
echo 1000 >"$T/clock"
echo off >"$T/ha"
echo 0 >"$T/dm"
: >"$T/calls.log"

now() { cat "$T/clock"; }
# at SECONDS KEY COMMAND...: run COMMAND once when the clock reaches SECONDS.
at() {
  local when=$1 key=$2
  shift 2
  if [ "$(now)" -ge $((1000 + when)) ] && [ ! -e "$T/done.$key" ]; then
    touch "$T/done.$key"
    "$@"
  fi
}
sim_on() { echo sim >/run/console-mode/sim; }
sim_off() { rm -f /run/console-mode/sim; }
sim_off_and_break_stop() {
  sim_off
  echo 1 >"$T/dm-stop-fails-once"
}
ha() { echo "$1" >"$T/ha"; }
snapshot() {
  cp /run/display-output/state "$T/final.output" 2>/dev/null || true
  cat /run/console-mode/mode >"$T/final.mode" 2>/dev/null || true
  cp "$T/dm" "$T/final.dm"
  if [ -e /run/console-mode/sim ]; then echo "sim-file-at-end" >"$T/final.sim"; else : >"$T/final.sim"; fi
}

case "$scenario" in
  sim-then-console)
    # idle, sim, console asked for during sim, sim ends
    events() {
      at 20 sim-on sim_on
      at 60 ha-on ha on
      at 100 sim-off sim_off
      if [ "$(now)" -ge 1160 ]; then snapshot; exit 0; fi
    }
    ;;
  both-at-once)
    events() {
      at 0 sim-on sim_on
      at 0 ha-on ha on
      at 60 sim-off sim_off
      if [ "$(now)" -ge 1140 ]; then snapshot; exit 0; fi
    }
    ;;
  console-then-sim-request)
    events() {
      at 0 ha-on ha on
      at 60 sim-on sim_on
      at 160 ha-off ha off
      if [ "$(now)" -ge 1320 ]; then snapshot; exit 0; fi
    }
    ;;
  stop-fails-once)
    events() {
      at 20 sim-on sim_on
      at 60 ha-on ha on
      at 100 sim-off sim_off_and_break_stop
      if [ "$(now)" -ge 1200 ]; then snapshot; exit 0; fi
    }
    ;;
  retry-keeps-session)
    echo 1 >"$T/strata-fails-once"
    events() {
      at 0 sim-on sim_on
      if [ "$(now)" -ge 1100 ]; then snapshot; exit 0; fi
    }
    ;;
esac

# ---- the stand-ins for systemd, the clock and Home Assistant
date() {
  if [ "$*" = "+%s" ]; then now; else command date "$@"; fi
}
curl() { printf '{"state":"%s"}' "$(cat "$T/ha")"; }
loginctl() { return 0; }
sleep() {
  echo $(($(now) + ${1%.*})) >"$T/clock"
  events
}
systemctl() {
  echo "$(($(now) - 1000))s systemctl $*" >>"$T/calls.log"
  local unit
  case "$1" in
    start)
      shift
      [ "${1:-}" = --no-block ] && shift
      unit="$1"
      case "$unit" in
        display-output@*.service)
          local want=${unit#display-output@}
          want=${want%.service}
          if [ "$(cat "$T/dm")" = 1 ]; then
            # what display-output does: same mode is a no-op, another is refused
            [ "$(cut -d' ' -f1 /run/display-output/state 2>/dev/null)" = "$want" ] && return 0
            echo "display-output: refusing to switch to $want while the session runs" >&2
            return 1
          fi
          echo "$want $(now)" >/run/display-output/state
          ;;
        display-manager.service)
          # ConditionPathExists=/run/console-mode/gaming
          [ -e /run/console-mode/gaming ] && echo 1 >"$T/dm"
          ;;
      esac
      return 0
      ;;
    stop)
      case "$2" in
        display-manager.service)
          if [ -e "$T/dm-stop-fails-once" ]; then
            rm -f "$T/dm-stop-fails-once"
            return 1
          fi
          echo 0 >"$T/dm"
          ;;
        strata.service)
          if [ -e "$T/strata-fails-once" ]; then
            rm -f "$T/strata-fails-once"
            return 1
          fi
          ;;
        *) ;;
      esac
      return 0
      ;;
    is-active)
      [ "$(cat "$T/dm")" = 1 ]
      ;;
    show)
      echo active
      ;;
    *) return 0 ;;
  esac
}
export -f now at sim_on sim_off sim_off_and_break_stop ha snapshot events date curl loginctl sleep systemctl

# what is already true when the controller starts
events

exec "$SCRIPT"
