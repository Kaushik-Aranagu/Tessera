#!/bin/bash
# How well Apple's two transcribers hear exercise and food names, with and without the hints. Made-up voices, this Mac
# only, no network but Apple's speech models. Usage: scripts/ops/mac_lanes.sh run core "voice names" -- scripts/ai/voice-names.sh OUT_DIR
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:?a folder for the sound and results}"
mkdir -p "$out"
cp scripts/ai/voice-names.json "$out/lines.json"
for pair in Samantha:US Daniel:GB Rishi:IN; do
    voice="${pair%%:*}"
    folder="$out/$voice-${pair##*:}"
    say -v '?' | grep -q "^$voice " || { echo "no voice $voice here, skipped"; continue; }
    mkdir -p "$folder"
    python3 - "$out/lines.json" "$voice" "$folder" <<'PY'
import json, os, subprocess, sys
lines, voice, folder = sys.argv[1:]
for i, line in enumerate(json.load(open(lines))):
    path = f"{folder}/{i}.wav"
    if not os.path.exists(path):
        subprocess.run(["say", "-v", voice, "-o", path, "--data-format=LEI16@16000", line["say"]], check=True)
PY
done
cd TesseraCore
TESSERA_VOICE_AUDIO="$out" swift test --filter VoiceNamesEvalTests
python3 - "$out/results.json" <<'PY'
import collections, json, statistics, sys
rows = json.load(open(sys.argv[1]))
for voice in ["all"] + sorted({r["voice"] for r in rows}):
    for way in ["speech", "speech+hints", "dictation", "dictation+hints"]:
        mine = [r for r in rows if r["way"] == way and voice in ("all", r["voice"])]
        names = sum(r["names"] for r in mine)
        print(f'{voice:12} {way:16} names {sum(r["namesRight"] for r in mine)}/{names}'
              f' put right {sum(r["namesFixed"] for r in mine)}/{names}'
              f' numbers {sum(r["numbersRight"] for r in mine)}/{len(mine)}'
              f' wrongly changed {sum(r["changedOther"] for r in mine)}'
              f' median {statistics.median(r["seconds"] for r in mine):.2f}s')
PY
