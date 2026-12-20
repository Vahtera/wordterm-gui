#!/usr/bin/env bash
# Runs the pure-Dart tests of the core logic (no Flutter needed, only a Dart SDK).
# Usage: tool/run_core_tests.sh [path to an Examples folder]
set -u
cd "$(dirname "$0")/.."
examples="${1:-test/fixtures/Examples}"
status=0
for t in core workspace recovery webdav dav_account keymap fonts_tree fixtures names chapter_dirs; do
  out=$(dart run "tool/core_tests/${t}_test.dart" "$examples" 2>&1)
  code=$?
  printf '%-12s %s\n' "$t" "$(printf '%s' "$out" | tail -1)"
  if [ "$code" -ne 0 ]; then
    status=1
    printf '%s\n' "$out"
  fi
done
exit $status
