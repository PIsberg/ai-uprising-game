#!/usr/bin/env bash
# Headless probe suite — imports the project, then runs every probe listed in
# tools/probes.txt and checks it printed "RESULT PASS". Exits non-zero if any
# probe fails (for CI). Override the binary with GODOT_BIN=/path/to/godot.
#
# The probe list lives in tools/probes.txt (shared with run_tests.ps1 — never
# add a probe here). Each probe runs with stdout AND stderr captured, under a
# timeout, so a probe that script-errors or hangs before printing RESULT shows
# its cause instead of a truncated list of "ok" lines (issues #74, #75, #100).
# A failed probe prints its script errors, its own FAIL lines, then its tail.
#
# A probe that prints RESULT PASS but also logged a SCRIPT ERROR fails too: a
# runtime error aborts the coroutine it happens in, so the checks after it never
# ran while _ready still reached its RESULT line (#267). The census that added
# this rule found no suite probe that errors on purpose.
set -uo pipefail
GODOT="${GODOT_BIN:-godot}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANIFEST="${PROBE_MANIFEST:-$HERE/probes.txt}"   # PROBE_MANIFEST=<file> runs a subset
PROBE_TIMEOUT="${PROBE_TIMEOUT:-900}"   # seconds per probe; the slowest suite probe takes ~4 min

# SHARD=3/10 runs the third of ten parts of the list, as CI's matrix does (tools/probe_shard.py).
if [ -n "${SHARD:-}" ]; then
  PYTHON="$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null || echo python)"
  LIST="$("$PYTHON" "$HERE/probe_shard.py" "$SHARD" "$MANIFEST")" || exit 2
else
  LIST="$(cat "$MANIFEST")"
fi

PROBES=()
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%%#*}"
  line="${line//[[:space:]]/}"
  [ -n "$line" ] && PROBES+=("$line")
done <<<"$LIST"
if [ "${#PROBES[@]}" -eq 0 ]; then
  echo "== no probes to run: ${SHARD:-$MANIFEST} ==" # nothing ran is not a pass
  exit 2
fi

# The probes save, load and clear games, records and settings. Give them a user
# folder of their own, or they do it in the player's. APPDATA is where Godot looks
# on Windows (Git Bash), XDG_DATA_HOME on Linux; macOS has no such variable, and
# is left as it was.
PROBE_HOME="$(mktemp -d)"
trap 'rm -rf "$PROBE_HOME"' EXIT
PROBE_APPDATA="$PROBE_HOME"
command -v cygpath >/dev/null 2>&1 && PROBE_APPDATA="$(cygpath -m "$PROBE_HOME")"
probe() { APPDATA="$PROBE_APPDATA" XDG_DATA_HOME="$PROBE_HOME" "$@"; }

echo "== importing project =="
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true

failed=0
for p in "${PROBES[@]}"; do
  began=$SECONDS
  if command -v timeout >/dev/null 2>&1; then
    out="$(probe timeout "$PROBE_TIMEOUT" "$GODOT" --headless --path . --audio-driver Dummy "$p" 2>&1)"; rc=$?
  else
    out="$(probe "$GODOT" --headless --path . --audio-driver Dummy "$p" 2>&1)"; rc=$?
  fi
  if grep -q "RESULT PASS" <<<"$out" && ! grep -q "SCRIPT ERROR" <<<"$out"; then
    echo "PASS  $p  ($((SECONDS - began)) s)"
  else
    if grep -q "RESULT PASS" <<<"$out"; then
      echo "FAIL  $p  (printed RESULT PASS, but a SCRIPT ERROR aborted part of it)"
    elif [ "$rc" -eq 124 ]; then
      echo "FAIL  $p  (timed out after ${PROBE_TIMEOUT}s - no RESULT line)"
    else
      echo "FAIL  $p  (exit $rc)"
    fi
    # The cause first: script errors are what a dead-before-RESULT probe hides.
    # With the line under each script error, which says where: ten times "Trying to assign
    # invalid previously freed instance." did not.
    grep -E -A1 "SCRIPT ERROR|ERROR:|Parse Error" <<<"$out" | grep -v "^--$" | awk '!seen[$0]++' | head -n 14 | sed "s/^/      /"
    # Then the checks that failed. A probe prints them as it goes, so a long one
    # buries them under later output: brute_rush_levels_probe went red in CI with
    # its one failing line above the 20-line tail, and the run could not be read.
    grep -E "^ *FAIL " <<<"$out" | head -n 20 | sed "s/^/      /"
    echo "      --- last 20 lines ---"
    tail -n 20 <<<"$out" | sed "s/^/      /"
    failed=$((failed + 1))
  fi
done

if [ "$failed" -ne 0 ]; then
  echo "== $failed probe(s) failed =="
  exit 1
fi
echo "== all ${#PROBES[@]} probes passed =="
