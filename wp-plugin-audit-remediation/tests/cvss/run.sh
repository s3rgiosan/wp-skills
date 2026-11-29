#!/usr/bin/env bash
# Runs cvss.py against reference vectors and invalid input.
# Each score was checked by hand against the CVSS v3.1 base formulas
# (specification section 7.1, weights in section 7.4, Roundup in Appendix A).

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CVSS="$HERE/../../skills/wp-plugin-audit-remediation/scripts/cvss.py"
FAILED=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; FAILED=1; }

# vector|expected stdout
# Worked example, S:C/PR:H/C:L/I:L/A:N: ISS = 1 - 0.78 * 0.78 = 0.3916,
# Impact = 7.52 * 0.3626 - 3.25 * 0.3716^15 = 2.72675, Exploitability =
# 8.22 * 0.85 * 0.77 * 0.5 * 0.85 = 2.28650, 1.08 * 5.01325 = 5.41431, Roundup = 5.5.
CASES=(
  "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H|9.8 Critical"
  "CVSS:3.1/AV:N/AC:L/PR:N/UI:R/S:C/C:L/I:L/A:N|6.1 Medium"
  "CVSS:3.1/AV:N/AC:L/PR:L/UI:R/S:C/C:L/I:L/A:N|5.4 Medium"
  "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:C/C:H/I:H/A:H|10.0 Critical"
  "CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:C/C:H/I:H/A:H|9.9 Critical"
  "CVSS:3.1/AV:A/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H|8.8 High"
  "CVSS:3.1/AV:L/AC:L/PR:L/UI:N/S:U/C:H/I:H/A:H|7.8 High"
  "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:H|7.5 High"
  "CVSS:3.1/AV:N/AC:L/PR:H/UI:N/S:U/C:H/I:H/A:H|7.2 High"
  "CVSS:3.1/AV:N/AC:H/PR:N/UI:N/S:U/C:H/I:N/A:N|5.9 Medium"
  "CVSS:3.1/AV:N/AC:L/PR:H/UI:N/S:C/C:L/I:L/A:N|5.5 Medium"
  "CVSS:3.1/AV:L/AC:H/PR:N/UI:N/S:C/C:N/I:L/A:N|3.2 Low"
  "CVSS:3.1/AV:P/AC:H/PR:H/UI:R/S:U/C:L/I:N/A:N|1.6 Low"
  "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:N|0.0 None"
  "CVSS:3.1/A:N/I:L/C:L/S:C/UI:R/PR:L/AC:L/AV:N|5.4 Medium"
  "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H/E:P/RL:O/RC:C/CR:H/MAV:X|9.8 Critical"
)

for case in "${CASES[@]}"; do
  vector="${case%%|*}"
  want="${case#*|}"
  got="$(python3 "$CVSS" "$vector")"; code=$?
  if [ "$code" -eq 0 ] && [ "$got" = "$want" ]; then
    pass "$vector = $want"
  else
    fail "$vector: want '$want' exit 0, got '$got' exit $code"
  fi
done

# Each invalid vector must exit 2 and print nothing on STDOUT.
INVALID=(
  "AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H"
  "CVSS:3.0/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H"
  "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H"
  "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H/A:H"
  "CVSS:3.1/AV:X/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H"
  "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H/ZZ:N"
  "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H/"
  "CVSS:3.1/av:n/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H"
)

for vector in "${INVALID[@]}"; do
  got="$(python3 "$CVSS" "$vector" 2>/dev/null)"; code=$?
  if [ "$code" -eq 2 ] && [ -z "$got" ]; then
    pass "invalid: $vector"
  else
    fail "invalid: $vector: want exit 2, got exit $code '$got'"
  fi
done

expect_exit() {
  local label="$1" want="$2"; shift 2
  python3 "$CVSS" "$@" >/dev/null 2>&1; local code=$?
  if [ "$code" -eq "$want" ]; then pass "$label"; else fail "$label: want exit $want, got $code"; fi
}

V54="CVSS:3.1/AV:N/AC:L/PR:L/UI:R/S:C/C:L/I:L/A:N"
expect_exit "--score 5.4 matches" 0 "$V54" --score 5.4
expect_exit "--score 5.40 matches" 0 "$V54" --score 5.40
expect_exit "--score 5.5 mismatch" 1 "$V54" --score 5.5
expect_exit "--score 6.1 mismatch" 1 "$V54" --score 6.1
expect_exit "--score not a number" 2 "$V54" --score abc
expect_exit "no vector" 2

mismatch="$(python3 "$CVSS" "$V54" --score 5.5 2>&1 >/dev/null)"
if [ "$mismatch" = "score mismatch: computed 5.4, given 5.5" ]; then
  pass "mismatch message"
else
  fail "mismatch message: got '$mismatch'"
fi

exit "$FAILED"
