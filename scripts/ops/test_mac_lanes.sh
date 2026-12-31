#!/bin/sh
# Self-test for mac_lanes.sh: slot limit, queue order, env, stale takeover, disk refusal, device lock. No xcodebuild, no simulator.
set -eu
H="$(cd "$(dirname "$0")" && pwd)/mac_lanes.sh"
T=$(mktemp -d); export MAC_LANES_DIR="$T/slots" MAC_LANES_LOG="$T/log" MAC_LANES_ROOT="$T/lanes" MAC_LANES_DEVICE_LOCK="$T/dev.d" MAC_LANES_SLOTS=2 MAC_LANES_POLL=1 MAC_LANES_BEAT=1 MAC_LANES_MIN_GB=0
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
# Two jobs run at once, the third waits for a slot.
"$H" run a "one" -- sh -c 'echo "$LANE_SLOT $LANE_DERIVED" > "$0/a.out"; sleep 5' "$T" & p1=$!
"$H" run b "two" -- sh -c 'echo "$LANE_SLOT $LANE_DERIVED" > "$0/b.out"; sleep 5' "$T" & p2=$!
sleep 3
"$H" run c "three" -- sh -c 'date +%s > "$0/c.out"' "$T" & p3=$!
sleep 1
[ -f "$T/a.out" ] && [ -f "$T/b.out" ] && ok "two jobs started together" || bad "two jobs started together"
[ ! -f "$T/c.out" ] && ok "third waits while both slots are busy" || bad "third waits"
[ "$(cut -d' ' -f1 "$T/a.out")" != "$(cut -d' ' -f1 "$T/b.out")" ] && ok "different slots" || bad "different slots"
[ "$(cut -d' ' -f2 "$T/a.out")" != "$(cut -d' ' -f2 "$T/b.out")" ] && ok "private DerivedData per slot" || bad "private DerivedData"
"$H" status | grep -q "busy 2 of 2" && ok "status shows both busy" || bad "status"
wait $p1 $p2 $p3 || true
[ -f "$T/c.out" ] && ok "third ran after a slot freed" || bad "third ran"
"$H" status | grep -q "busy 0 of 2" && ok "all slots released" || bad "slots released"
# A dead holder is freed.
mkdir -p "$T/slots/slot-1"; printf 'lane=ghost\npid=999999\nstart=%s\npurpose=dead\n' "$(date +%s)" > "$T/slots/slot-1/info"; date +%s > "$T/slots/slot-1/beat"
"$H" run d "after ghost" -- true && grep -q "freed stale slot 1" "$T/log" && ok "dead holder freed" || bad "dead holder freed"
# A live, beating holder older than 2 h keeps its slot (it is only logged as overdue).
"$H" run live "long job" -- sleep 6 & pl=$!
sleep 2
old=$(( $(date +%s) - 7300 )); sed -i.bak "s/^start=.*/start=$old/" "$T/slots/slot-1/info" "$T/slots/slot-2/info" 2>/dev/null || true
"$H" run sweeper "looks" -- true
"$H" status | grep -q "busy 1 of 2" && ok "a live holder past 2 h keeps its slot" || bad "live holder freed by age"
grep -q "overdue" "$T/log" && ok "an old live holder is logged as overdue" || bad "overdue not logged"
wait $pl || true
# A beat read while it is being written (Dec 31: a live job lost its slot). Holders are this test's own live pid.
hold() { rm -rf "$T/slots/slot-1"; mkdir -p "$T/slots/slot-1"; printf 'lane=held\npid=%s\nstart=%s\npurpose=long\n' "$1" "$(( $(date +%s) - 1200 ))" > "$T/slots/slot-1/info"; }
held() { grep -q "^lane=held" "$T/slots/slot-1/info" 2>/dev/null; }
hold $$; : > "$T/slots/slot-1/beat"; "$H" run g "sweeps" -- true
held && ok "an empty beat does not free a live 20-minute job" || bad "an empty beat freed a live job"
hold $$; "$H" run g "sweeps" -- true
held && ok "a missing beat does not free a live job" || bad "a missing beat freed a live job"
hold $$; ( while [ ! -f "$T/stop" ]; do : > "$T/slots/slot-1/beat"; sleep 0.02; date +%s > "$T/slots/slot-1/beat"; done ) & w=$!
for n in 1 2 3 4 5 6; do "$H" run g "sweeps" -- true; done
held && ok "a beat rewritten in place all the while never frees it" || bad "a half-written beat freed a live job"
: > "$T/stop"; wait $w || true
hold $$; : > "$T/slots/slot-1/beat"; touch -t 202601010000 "$T/slots/slot-1/beat"; "$H" run g "sweeps" -- true
held && bad "an old empty beat keeps a dead hold" || ok "an empty beat older than 10 minutes is freed"
grep -q "Why: no beat for .* Freed by g (pid" "$T/log" && ok "the log says why and who" || bad "log of a freed slot"
# The real heartbeat is never empty, however often it is read.
MAC_LANES_BEAT=0.01 "$H" run h "beats" -- sleep 3 & ph=$!; sleep 1; n=0; empty=0
while [ $n -lt 300 ]; do [ -s "$T/slots/slot-1/beat" ] || empty=$((empty + 1)); n=$((n + 1)); done
[ $empty = 0 ] && ok "300 reads, never an empty beat" || bad "$empty of 300 reads found an empty beat"
wait $ph || true
# Looking frees nothing.
hold 999999; "$H" status | grep -q "its process is gone" && held && ok "status only looks" || bad "status freed a slot"
# A job that lost its slot leaves the next holder alone.
rm -rf "$T/slots/slot-1"; "$H" run lost "loses its slot" -- sleep 4 & pl=$!; sleep 2; hold $$; echo 5 > "$T/slots/slot-1/beat"; sleep 1.5
[ "$(cat "$T/slots/slot-1/beat")" = 5 ] && ok "it stops beating for the next holder" || bad "it beats in someone else's slot"
wait $pl || true; held && ok "and does not release it" || bad "it released someone else's slot"
rm -rf "$T/slots/slot-1"
# Exit codes pass through.
rc=0; "$H" run e "rc" -- sh -c 'exit 7' || rc=$?; [ "$rc" = 7 ] && ok "exit code passes through" || bad "exit code ($rc)"
# Disk guard.
rc=0; MAC_LANES_MIN_GB=99999999 "$H" run f "disk" -- true >/dev/null 2>&1 || rc=$?; [ "$rc" = 3 ] && ok "refuses when the disk is nearly full" || bad "disk guard ($rc)"
# Device lock: one at a time.
"$H" device x -- sh -c 'sleep 3' & d1=$!; sleep 1
s=$(date +%s); "$H" device y -- true; e=$(date +%s)
[ $((e - s)) -ge 1 ] && ok "second phone install waited" || bad "device lock"
wait $d1 || true
rm -rf "$T"; [ $fail = 0 ] && echo "All green" || { echo "FAILED"; exit 1; }
