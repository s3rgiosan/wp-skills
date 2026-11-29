#!/usr/bin/env bash
# Runs lint-report.sh against the fabricated reports in this folder.
# A *-pass.md report must exit 0 with no ERROR line. A *-fail.md report must
# exit 1 and print every message listed in its .expect file.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="$HERE/../../skills/wp-plugin-code-audit/scripts/lint-report.sh"
FAILED=0

for report in "$HERE"/*-pass.md; do
  out="$(bash "$CHECK" "$report")"; code=$?
  if [ "$code" -ne 0 ] || grep -q '^ERROR' <<<"$out"; then
    echo "FAIL $(basename "$report"): expected a clean pass"
    echo "$out" | sed 's/^/    /'
    FAILED=1
  else
    echo "ok   $(basename "$report")"
  fi
done

for report in "$HERE"/*-fail.md; do
  expect="${report%.md}.expect"
  out="$(bash "$CHECK" "$report")"; code=$?
  missing=0
  while IFS= read -r msg; do
    [ -z "$msg" ] && continue
    if ! grep -qF -- "$msg" <<<"$out"; then
      echo "FAIL $(basename "$report"): missing message: $msg"
      missing=1
    fi
  done < "$expect"
  if [ "$code" -ne 1 ]; then
    echo "FAIL $(basename "$report"): expected exit 1, got $code"
    missing=1
  fi
  if [ "$missing" -eq 0 ]; then
    echo "ok   $(basename "$report")"
  else
    FAILED=1
  fi
done

exit "$FAILED"
