#!/usr/bin/env bash
# How long Tess's main chat takes to answer, over the made-up test world, and how much comes from Claude's cache.
#
#   scripts/ai/chat-speed.sh --out FILE --cents N [--dry | --phone-spent DOLLARS --his-yes cmsg_...]
#
# --dry sends nothing. Without it this SPENDS MONEY on the Claude API, stops for good at --cents, and needs the message
# in which Kaushik said yes to it.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
while [ $# -gt 0 ]; do
  case "$1" in
    --out) export TESSERA_SPEED_OUT="$2"; shift 2 ;;
    --cents) export TESSERA_SPEED_CENTS="$2"; shift 2 ;;
    --phone-spent) export TESSERA_SPEED_PHONE_SPENT="$2"; shift 2 ;;
    --his-yes) export TESSERA_SPEED_YES="$2"; shift 2 ;;
    --dry) export TESSERA_SPEED_DRY=1; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
[ -n "${TESSERA_SPEED_OUT:-}" ] && [ -n "${TESSERA_SPEED_CENTS:-}" ] || { echo "needs --out and --cents" >&2; exit 2; }
if [ -z "${TESSERA_SPEED_DRY:-}" ] && { [ -z "${TESSERA_SPEED_YES:-}" ] || [ -z "${TESSERA_SPEED_PHONE_SPENT:-}" ]; }; then
  echo "a live run needs --phone-spent and --his-yes" >&2; exit 2
fi
export TESSERA_SPEED_EVAL=1
cd "$root/TesseraCore"
exec "$root/scripts/ops/mac_lanes.sh" run core "chat speed" -- swift test --filter TessSpeedEvalTests
