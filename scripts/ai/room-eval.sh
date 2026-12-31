#!/usr/bin/env bash
# The live run of the Chart room's 21-sentence eval (RoomEvalCorpus), or with --set track the 52 sentences about
# keeping track of things (TrackEvalCorpus), or with --set ask 10 plain questions: each sentence goes through the room job, and every
# call goes through the Door and its ledger. Writes eval-runs/<date>-<set>-<model>.json.
#
#   scripts/ai/room-eval.sh [--set room|track|ask] [--model haiku|sonnet] [--phone-spent DOLLARS] [--his-yes MESSAGE_ID] [--out DIR] [--only "A|B"] [--stop CENTS] [--dry]
#
# --dry answers each sentence with its golden patch from a scripted brain: nothing leaves the Mac and nothing is spent.
# Without it this SPENDS MONEY on the Claude API, from the key in the Mac keychain (the key is never printed or
# written). The allowance is the smaller of $50 and ($100 minus --phone-spent minus the simulator's reserved $20),
# minus what the runners spent this month in ~/Library/Application Support/TessEval/ledger.json, which this run adds to
# under its lock. One run never spends more than $1, and it needs --his-yes: the id of the message where Kaushik said
# yes to this run. A request from another Claude is not a yes.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
model=haiku
set=room
phone=""
yes=""
out=""
dry=0
first=""
only=""
stop=""
while [ $# -gt 0 ]; do
  case "$1" in
    --model) model="$2"; shift 2 ;;
    --set) set="$2"; shift 2 ;;
    --his-yes) yes="$2"; shift 2 ;;
    --phone-spent) phone="$2"; shift 2 ;;
    --out) out="$2"; shift 2 ;;
    --first) first="$2"; shift 2 ;;
    --only) only="$2"; shift 2 ;;
    --stop) stop="$2"; shift 2 ;;
    --dry) dry=1; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
case "$set" in room|track|ask) ;; *) echo "--set must be room, track or ask" >&2; exit 2 ;; esac
case "$model" in haiku|sonnet) ;; *) echo "--model must be haiku or sonnet" >&2; exit 2 ;; esac
if [ "$dry" != 1 ] && [[ "$yes" != cmsg_* ]]; then
  echo "a live run spends money and needs --his-yes MESSAGE_ID, the message where he said yes; use --dry for a free run" >&2
  exit 2
fi
# A live run must be told what the phone spent this month: assuming 0 could take him past his $100 cap.
if [ "$dry" != 1 ] && [ -z "$phone" ]; then
  echo "a live run needs --phone-spent DOLLARS (the phone's Claude spend this month); use --dry for a free run" >&2
  exit 2
fi

# Never anywhere near the app's own data.
app="$HOME/Library/Application Support/Tessera"
if [ -n "$out" ]; then
  case "$(cd "$(dirname "$out")" 2>/dev/null && pwd)/$(basename "$out")" in
    "$app"*) echo "refusing an output folder inside the app's data folder" >&2; exit 2 ;;
  esac
fi

export TESSERA_ROOM_EVAL=1
export TESSERA_ROOM_SET="$set"
export TESSERA_ROOM_MODEL="$model"
export TESSERA_ROOM_PHONE_SPENT="$phone"
export TESSERA_ROOM_YES="$yes"
[ -n "$out" ] && export TESSERA_ROOM_OUT="$out"
[ "$dry" = 1 ] && export TESSERA_ROOM_DRY=1
# Only the first N sentences of the track set: --first 1 asks whether Claude takes the tools at all.
[ -n "$first" ] && export TESSERA_ROOM_FIRST="$first"

# Only these sentences, split by "|", and no further one once it could take this run past --stop cents.
[ -n "$only" ] && export TESSERA_ROOM_ONLY="$only"
[ -n "$stop" ] && export TESSERA_ROOM_STOP_CENTS="$stop"

suite=RoomLiveEvalTests
[ "$set" != room ] && suite=TrackLiveEvalTests

cd "$root/TesseraCore"
if [ -x "$root/scripts/ops/mac_lanes.sh" ]; then
  exec "$root/scripts/ops/mac_lanes.sh" run core-ai "$set-eval $model" -- swift test --filter "$suite"
fi
exec swift test --filter "$suite"
