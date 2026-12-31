#!/bin/sh
# Parallel build and test lanes for the shared Mac (extends lane_lock.sh; see docs/ops/mac-lanes.md).
# Usage: mac_lanes.sh run <lane> <purpose> [--sim] -- cmd...   wait for a free slot, run cmd with that slot's private build folders (and its own cloned simulator with --sim), always release
#        mac_lanes.sh device <lane> -- cmd...                  one phone install at a time (waits for the device lock)
#        mac_lanes.sh status | slots | sim <slot>              who holds what; print (and create) a slot's simulator id
# A slot is a directory /tmp/tessera-mac-slots.d/slot-N (mkdir is atomic). At most MAC_LANES_SLOTS (default 3) heavy jobs run at once.
# A hold is abandoned (freed, logged) only when its pid is dead or it has had no heartbeat for 10 min. A live, beating hold older than 2 h is only logged as overdue; it keeps its slot.
# Each slot has its own DerivedData ($LANE_DERIVED), SwiftPM clone folder ($LANE_SPM), and, with --sim, its own simulator ($LANE_SIM, a clone named "Tessera Lane N").
# Never pkill by pattern: this script stops only the process tree of the job it started.
set -eu
D=${MAC_LANES_DIR:-/tmp/tessera-mac-slots.d}; Q="$D/q"; LOG=${MAC_LANES_LOG:-/tmp/tessera-mac-slots.log}
N=${MAC_LANES_SLOTS:-3}; MAX=7200; BEAT=600; MINGB=${MAC_LANES_MIN_GB:-6}; BASE_SIM=${MAC_LANES_BASE_SIM:-iPhone 17}
ROOT=${MAC_LANES_ROOT:-/tmp/tessera-lanes}
DEV=${MAC_LANES_DEVICE_LOCK:-/tmp/tessera-device-lock.d}
now=$(date +%s)
mkdir -p "$D" "$Q"
field() { sed -n "s/^$2=//p" "$D/slot-$1/info" 2>/dev/null || true; }
changed() { stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null || true; }
# When a slot last beat. The file is renamed into place, so it is never half written; if it is empty or unreadable all the
# same, it is read again, and then the file's own change time counts (the slot folder's, with no file). Never the start time:
# that made every job older than 10 minutes look dead for the instant its beat was being written (Dec 31).
lastbeat() {
  for try in 1 2 3; do
    b=$(cat "$D/slot-$1/beat" 2>/dev/null || true); case "$b" in ''|*[!0-9]*) sleep "${MAC_LANES_REREAD:-1}";; *) echo "$b"; return;; esac; done
  b=$(changed "$D/slot-$1/beat"); [ -n "$b" ] || b=$(changed "$D/slot-$1"); echo "${b:-$(date +%s)}"
}
# Writes a slot's beat whole. Only for the slot's own holder: after losing it, a job must not keep the next one's hold alive.
beat() { [ "$(field "$1" pid)" = "$$" ] && date +%s > "$D/slot-$1/.beat-$$" 2>/dev/null && mv -f "$D/slot-$1/.beat-$$" "$D/slot-$1/beat" 2>/dev/null; }
drop() { rm -f "$D/slot-$1"/.beat-* "$D/slot-$1"/.info-* "$D/slot-$1/info" "$D/slot-$1/beat" "$D/slot-$1/overdue"; rmdir "$D/slot-$1" 2>/dev/null || true; }
# Releases a slot only if this process still holds it (a stale hold may have been taken over by another job meanwhile).
release() { [ "$(field "$1" pid)" = "$$" ] && drop "$1" || true; }
# True when the Mac screen is locked (simulator UI runs stall then). Same rules as lane_lock.sh.
screen_locked() {
  case "${LANE_LOCK_SCREEN:-}" in locked) return 0;; unlocked) return 1;; file:*) [ -e "${LANE_LOCK_SCREEN#file:}" ]; return;; esac
  [ "$(uname)" = Darwin ] || return 1
  ioreg -n Root -d1 -a 2>/dev/null | grep -A1 -E 'CGSSessionScreenIsLocked|IOConsoleLocked' | grep -q '<true/>' && return 0
  return 1
}
free_gb() { df -k "${MAC_LANES_DISK:-/System/Volumes/Data}" 2>/dev/null | awk 'NR==2 {printf "%d", $4/1048576}' || echo 999; }
# Frees a slot whose holder is gone: its pid is dead, or it has not beaten for 10 minutes. Age alone never frees a live holder.
# Only a job waiting for a slot does this, never a look (`status`), and the log says who freed it and why.
sweep() {
  i=1; while [ "$i" -le "$N" ]; do
    if [ -d "$D/slot-$i" ]; then s=$(field "$i" start); pid=$(field "$i" pid); why=""
      if [ -z "$s" ] || [ -z "$pid" ]; then
        # Being taken right now, unless it has been like that for a minute.
        c=$(changed "$D/slot-$i"); [ $(($(date +%s) - ${c:-$now})) -lt 60 ] || why="no holder written"
        [ -n "$why" ] || { i=$((i + 1)); continue; }
      elif ! kill -0 "$pid" 2>/dev/null; then why="its process is gone"
      else lb=$(lastbeat "$i"); quiet=$(($(date +%s) - lb)); [ "$quiet" -lt $BEAT ] || why="no beat for ${quiet}s"; fi
      if [ -n "$why" ]; then
        # Still the same holder? Another waiting job may have freed and taken it since it was read.
        if [ "$(field "$i" pid)" = "$pid" ]; then
          echo "$(date -u +%FT%TZ) freed stale slot $i from $(field "$i" lane) (pid $pid, held $((now - ${s:-$now}))s): $(field "$i" purpose). Why: $why. Freed by ${lane:-?} (pid $$)" >> "$LOG"; drop "$i"
        fi
      elif [ $((now - s)) -ge $MAX ] && [ ! -f "$D/slot-$i/overdue" ]; then
        : > "$D/slot-$i/overdue"; echo "$(date -u +%FT%TZ) slot $i from $(field "$i" lane) is overdue (held $((now - s))s, still alive): $(field "$i" purpose)" >> "$LOG"
      fi
    fi; i=$((i + 1)); done
}
# Takes the first free slot; prints its number. Returns 1 if all are busy.
take() {
  i=1; while [ "$i" -le "$N" ]; do
    if mkdir "$D/slot-$i" 2>/dev/null; then
      printf 'lane=%s\npid=%s\nstart=%s\nstart_iso=%s\npurpose=%s\n' "$1" "$2" "$now" "$(date -u +%FT%TZ)" "$3" > "$D/slot-$i/.info-$2"; mv -f "$D/slot-$i/.info-$2" "$D/slot-$i/info"; beat "$i"; echo "$i"; return 0; fi
    i=$((i + 1)); done
  return 1
}
# The simulator id for a slot, cloned from the base device the first time. Prints the UDID.
sim_for() {
  name="Tessera Lane $1"
  udid=$(xcrun simctl list devices available 2>/dev/null | grep -F "$name (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/' || true)
  if [ -z "$udid" ]; then
    base=$(xcrun simctl list devices available 2>/dev/null | grep -F "$BASE_SIM (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/' || true)
    [ -n "$base" ] || { echo "no simulator named $BASE_SIM to clone" >&2; return 1; }
    udid=$(xcrun simctl clone "$base" "$name" 2>&1) || {
      echo "simctl clone failed: $udid" >&2
      echo "A booted base device cannot be cloned: shut it down with  xcrun simctl shutdown $base  and run again." >&2; return 1; }
  fi
  echo "$udid"
}
kids() { for c in $(pgrep -P "$1" 2>/dev/null); do kids "$c"; echo "$c"; done; }
case "${1:-}" in
 run) [ -n "${2:-}" ] && [ -n "${3:-}" ] || { echo "usage: run <lane> <purpose> [--sim] -- cmd..." >&2; exit 2; }
  lane=$2; purpose=$3; shift 3; sim=0; [ "${1:-}" = "--sim" ] && { sim=1; shift; }
  [ "${1:-}" = "--" ] && [ -n "${2:-}" ] || { echo "usage: run <lane> <purpose> [--sim] -- cmd..." >&2; exit 2; }
  shift
  gb=$(free_gb); [ "$gb" -ge "$MINGB" ] || { echo "REFUSED: only ${gb} GB free on the data disk (need $MINGB). Free build folders first." >&2; exit 3; }
  # FIFO queue: a ticket is "<epoch>-<lane>" holding the waiter's pid; dead tickets are skipped. Polls every 15 s.
  T="$Q/$(date +%s)-$lane-$$"; echo "$$" > "$T"; end=$((now + ${MAC_LANES_WAIT:-7200})); slot=""
  while :; do
   now=$(date +%s); sweep
   head=""; for t in $(ls "$Q" 2>/dev/null); do kill -0 "$(cat "$Q/$t" 2>/dev/null)" 2>/dev/null && { head=$t; break; } || rm -f "$Q/$t"; done
   if [ "$head" = "$(basename "$T")" ]; then
     if [ "$sim" = 1 ] && screen_locked; then :; else slot=$(take "$lane" "$$" "$purpose") && break; fi
   fi
   [ "$(date +%s)" -lt "$end" ] || { rm -f "$T"; echo "TIMEOUT waiting for a slot" >&2; exit 1; }
   sleep "${MAC_LANES_POLL:-15}"; done
  rm -f "$T"
  export LANE_SLOT=$slot LANE_NAME=$lane LANE_DERIVED="$ROOT/slot-$slot/DerivedData" LANE_SPM="$ROOT/slot-$slot/SourcePackages"
  mkdir -p "$LANE_DERIVED" "$LANE_SPM"
  if [ "$sim" = 1 ]; then LANE_SIM=$(sim_for "$slot") || { release "$slot"; exit 1; }; export LANE_SIM; fi
  echo "$(date -u +%FT%TZ) slot $slot taken by $lane: $purpose" >> "$LOG"
  job=""; hb=""
  finish() { [ -n "$hb" ] && kill "$hb" 2>/dev/null || true
    # A slot that is someone else's by now keeps its simulator running.
    [ "$(field "$slot" pid)" = "$$" ] || return 0
    [ -n "${LANE_SIM:-}" ] && xcrun simctl shutdown "$LANE_SIM" >/dev/null 2>&1 || true; release "$slot"; }
  trap 'l=""; [ -n "$job" ] && l="$(kids "$job") $job"; [ -n "$l" ] && kill -TERM $l 2>/dev/null || true; finish; exit 130' INT TERM HUP
  "$@" & job=$!
  ( while sleep "${MAC_LANES_BEAT:-60}"; do
      # One missed beat on a busy Mac is not the end; someone else in the slot, or this job gone, is.
      kill -0 "$$" 2>/dev/null || break
      beat "$slot" || { p=$(field "$slot" pid); [ -z "$p" ] || [ "$p" = "$$" ] || break; }; done ) & hb=$!
  rc=0; wait "$job" || rc=$?
  finish; echo "$(date -u +%FT%TZ) slot $slot released by $lane (rc $rc)" >> "$LOG"; exit $rc;;
 device) [ -n "${2:-}" ] && [ "${3:-}" = "--" ] && [ -n "${4:-}" ] || { echo "usage: device <lane> -- cmd..." >&2; exit 2; }
  lane=$2; shift 3
  # One phone install at a time. A hold is stale only when its pid is dead; a live one past 30 min is logged as overdue and kept.
  end=$((now + ${MAC_LANES_WAIT:-3600}))
  while ! mkdir "$DEV" 2>/dev/null; do
   p=$(sed -n 's/^pid=//p' "$DEV/info" 2>/dev/null || true); s=$(sed -n 's/^start=//p' "$DEV/info" 2>/dev/null || true)
   if [ -z "$p" ] || ! kill -0 "$p" 2>/dev/null; then rm -f "$DEV/info" "$DEV/overdue"; rmdir "$DEV" 2>/dev/null || true; continue; fi
   if [ $(( $(date +%s) - ${s:-0} )) -ge 1800 ] && [ ! -f "$DEV/overdue" ]; then : > "$DEV/overdue"; echo "$(date -u +%FT%TZ) device lock held by $(sed -n 's/^lane=//p' "$DEV/info") is overdue (pid $p, still alive)" >> "$LOG"; fi
   [ "$(date +%s)" -lt "$end" ] || { echo "TIMEOUT waiting for the device lock" >&2; exit 1; }
   sleep "${MAC_LANES_POLL:-15}"; done
  printf 'lane=%s\npid=%s\nstart=%s\n' "$lane" "$$" "$(date +%s)" > "$DEV/info"
  devdrop() { [ "$(sed -n 's/^pid=//p' "$DEV/info" 2>/dev/null)" = "$$" ] && { rm -f "$DEV/info" "$DEV/overdue"; rmdir "$DEV" 2>/dev/null || true; } || true; }
  trap devdrop EXIT INT TERM HUP
  "$@";;
 sim) [ -n "${2:-}" ] || { echo "usage: sim <slot>" >&2; exit 2; }; sim_for "$2";;
 slots) echo "$N";;
 status) i=1; busy=0
  while [ "$i" -le "$N" ]; do
   if [ -d "$D/slot-$i" ]; then busy=$((busy + 1)); echo "slot $i: $(field "$i" lane) pid $(field "$i" pid) held $((now - $(field "$i" start)))s: $(field "$i" purpose)$(kill -0 "$(field "$i" pid)" 2>/dev/null || echo " (its process is gone)")"; else echo "slot $i: free"; fi
   i=$((i + 1)); done
  echo "busy $busy of $N, free disk $(free_gb) GB"
  [ -d "$DEV" ] && echo "device lock: $(sed -n 's/^lane=//p' "$DEV/info" 2>/dev/null)" || echo "device lock: free";;
 *) echo "usage: run|device|status|slots|sim" >&2; exit 2;;
esac
