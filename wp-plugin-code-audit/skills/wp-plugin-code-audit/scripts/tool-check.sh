#!/usr/bin/env bash
# Probes this machine for the tools an audit can use and shows which audit
# steps each one unlocks.
#
# Usage: bash tool-check.sh [<target-dir>]
#
# Prints three blocks, FOUND, AUDIT STEPS and WOULD HELP. Every row is a list
# of key=value pairs; a value with spaces is double-quoted.
# Nothing on the machine is changed, and the script always exits 0 whatever
# it finds. Binaries inside the target (vendor/bin) are only checked for
# presence and are never run.

set -u

case "${1:-}" in -h|--help) sed -n "2,12p" "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac

TARGET="${1:-}"
if [ -n "$TARGET" ] && [ ! -d "$TARGET" ]; then
  echo "NOTE: target is not a directory: $TARGET"
  TARGET=""
fi

have() { command -v "$1" >/dev/null 2>&1; }

# First version number in the output of a command.
version_of() {
  "$@" 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1
}

# Prints key=value pairs, double-quoting any value that has other characters
# than letters, digits and . _ / + -.
kv() {
  local out="" k v
  while [ "$#" -ge 2 ]; do
    k="$1"; v="$2"; shift 2
    case "$v" in
      ''|*[!A-Za-z0-9._/+-]*) v="\"${v//\"/\\\"}\"" ;;
    esac
    out="${out:+$out }$k=$v"
  done
  printf '%s\n' "$out"
}

ROWS=""
MISSING=""
tool() {
  # name, found (0/1), version
  if [ "$2" -eq 1 ]; then
    ROWS="${ROWS}$(kv tool "$1" status found version "${3:-unknown}")"$'\n'
  else
    ROWS="${ROWS}$(kv tool "$1" status missing version -)"$'\n'
  fi
}
missing() { MISSING="${MISSING}$(kv tool "$1" adds "$2")"$'\n'; }

found() { have "$1" && echo 1 || echo 0; }

# --- Tools (probed in this order) --------------------------------------------

HAS_GIT=$(found git)
tool git "$HAS_GIT" "$(version_of git --version)"
HAS_PY=$(found python3)
tool python3 "$HAS_PY" "$(version_of python3 --version)"
HAS_PHP=$(found php)
tool php "$HAS_PHP" "$(version_of php -r 'echo PHP_VERSION;')"
HAS_COMPOSER=$(found composer)
tool composer "$HAS_COMPOSER" "$(version_of composer --version --no-ansi --no-interaction)"
HAS_NODE=$(found node)
tool node "$HAS_NODE" "$(version_of node --version)"
HAS_NPM=$(found npm)
tool npm "$HAS_NPM" "$(version_of npm --version)"
HAS_WP=$(found wp)
tool wp "$HAS_WP" "$(version_of wp --version)"

HAS_PHPCS=$(found phpcs)
tool phpcs "$HAS_PHPCS" "$(version_of phpcs --version)"
HAS_WPCS=0
if [ "$HAS_PHPCS" -eq 1 ] && phpcs -i 2>/dev/null | grep -qE '(^|[ ,])WordPress(,| |$)'; then
  HAS_WPCS=1
fi
tool phpcs-wordpress-standard "$HAS_WPCS" "listed by phpcs -i"

HAS_PHPSTAN=$(found phpstan)
tool phpstan "$HAS_PHPSTAN" "$(version_of phpstan --version --no-ansi)"
HAS_VENDOR_PHPSTAN=0
HAS_VENDOR_PHPCS=0
if [ -n "$TARGET" ]; then
  [ -x "$TARGET/vendor/bin/phpstan" ] && HAS_VENDOR_PHPSTAN=1
  [ -x "$TARGET/vendor/bin/phpcs" ] && HAS_VENDOR_PHPCS=1
  tool "target vendor/bin/phpstan" "$HAS_VENDOR_PHPSTAN" "present, not run"
  tool "target vendor/bin/phpcs" "$HAS_VENDOR_PHPCS" "present, not run"
fi

HAS_GH=$(found gh)
tool gh "$HAS_GH" "$(version_of gh --version)"
HAS_DOCKER=$(found docker)
tool docker "$HAS_DOCKER" "$(version_of docker --version)"
HAS_GITLEAKS=$(found gitleaks)
tool gitleaks "$HAS_GITLEAKS" "$(version_of gitleaks version)"

echo "FOUND"
printf '%s' "$ROWS"

# --- Audit steps ------------------------------------------------------------

phase() { kv step "$1" status "$2" detail "$3"; }
echo
echo "AUDIT STEPS"

scan_have=""
scan_lack=""
add() { if [ "$1" -eq 1 ]; then scan_have="${scan_have:+$scan_have, }$2"; else scan_lack="${scan_lack:+$scan_lack, }$2"; fi; }
cs=0; { [ "$HAS_PHPCS" -eq 1 ] && [ "$HAS_WPCS" -eq 1 ]; } && cs=1
[ "$HAS_VENDOR_PHPCS" -eq 1 ] && cs=1
add "$cs" "phpcs+WPCS"
st=0; { [ "$HAS_PHPSTAN" -eq 1 ] || [ "$HAS_VENDOR_PHPSTAN" -eq 1 ]; } && st=1
add "$st" "phpstan"
add "$HAS_COMPOSER" "composer audit"
add "$HAS_NPM" "npm audit"
if [ -z "$scan_lack" ]; then
  phase "tool scan" available "$scan_have"
elif [ -z "$scan_have" ]; then
  phase "tool scan" unavailable "missing: $scan_lack; pure-read fallback"
else
  phase "tool scan" partial "have: $scan_have; missing: $scan_lack"
fi
if [ -n "$TARGET" ]; then
  [ -f "$TARGET/composer.lock" ] || phase "tool scan" note "no composer.lock in target: composer audit has no lock file to read"
  [ -f "$TARGET/package-lock.json" ] || phase "tool scan" note "no package-lock.json in target: npm audit has no lock file to read"
fi

if [ "$HAS_GIT" -eq 0 ]; then
  phase "history secrets scan" unavailable "needs git"
elif [ -z "$TARGET" ]; then
  phase "history secrets scan" unknown "git found; no target given"
elif [ "$(git -C "$TARGET" rev-parse --is-inside-work-tree 2>/dev/null)" = "true" ]; then
  phase "history secrets scan" available "git; target is a git work tree"
else
  phase "history secrets scan" unavailable "target is not a git work tree; tree scan only"
fi

for p in "runtime inventory" "reproduce"; do
  if [ "$HAS_WP" -eq 1 ]; then
    phase "$p" needs-approval "wp found; needs an approved local site: ask the owner"
  else
    phase "$p" unavailable "needs wp (WP-CLI); needs an approved local site: ask the owner"
  fi
done

if [ "$HAS_PY" -eq 1 ]; then
  phase "report checker" available "python3"
else
  phase "report checker" unavailable "needs python3"
fi

# --- Missing -----------------------------------------------------------------

[ "$HAS_PHP" -eq 0 ] && missing php "phpcs, phpstan, composer and the runtime inventory need it"
[ "$HAS_PY" -eq 0 ] && missing python3 "report checker (lint-report.sh) before delivery"
[ "$HAS_GIT" -eq 0 ] && missing git "history secrets scan and git-based audit ranges"
[ "$HAS_COMPOSER" -eq 0 ] && missing composer "composer audit: known CVEs in PHP dependencies"
[ "$HAS_NPM" -eq 0 ] && missing npm "npm audit: known CVEs in JS dependencies"
[ "$HAS_NODE" -eq 0 ] && missing node "runtime for npm audit and JS build checks"
[ "$cs" -eq 0 ] && missing "phpcs + WordPress standard" "escaping, nonce and prepared-SQL checks from WPCS"
[ "$st" -eq 0 ] && missing phpstan "type bugs, null dereferences and undefined variables"
[ "$HAS_WP" -eq 0 ] && missing "wp (WP-CLI)" "runtime checks such as autoloaded options, and reproduction, on an approved local site"
[ "$HAS_GITLEAKS" -eq 0 ] && missing gitleaks "second secrets detector; find-secrets.sh runs it with --redact"
[ "$HAS_DOCKER" -eq 0 ] && missing docker "container runtime for a local site; the owner must approve the site before reproduction"
[ "$HAS_GH" -eq 0 ] && missing gh "clone a private GitHub source"

echo
echo "WOULD HELP"
printf '%s' "$MISSING"
exit 0
