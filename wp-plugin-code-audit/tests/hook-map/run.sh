#!/usr/bin/env bash
# Runs hook-map.php under plain php against a fabricated site.
# bootstrap.php loads stub core APIs (fixtures/site/wp-includes/core-stubs.php)
# and two fabricated plugins, then evals the script the way `wp eval-file -`
# does. assert.php checks the JSON shape and the plugin-path filtering.
# This is not a run on a real WordPress site.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../../skills/wp-plugin-code-audit/scripts/hook-map.php"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cp -R "$HERE/fixtures/site" "$TMP/site"
SITE="$TMP/site"
PLUGINS="$SITE/wp-content/plugins"
FAILED=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; FAILED=1; }

if php -l "$SCRIPT" >/dev/null; then pass "php -l"; else fail "php -l"; fi

# Same inventory for a bare dir name, a relative main file and an absolute path.
for arg in acme-plugin acme-plugin/acme-plugin.php "$PLUGINS/acme-plugin" "$PLUGINS/acme-plugin/acme-plugin.php"; do
  label="inventory for ${arg#"$TMP"/}"
  rm -f "$SITE/stub-writes.json"
  if ! php "$HERE/bootstrap.php" "$SITE" "$arg" < "$SCRIPT" > "$TMP/out.json" 2> "$TMP/err.txt"; then
    fail "$label: non-zero exit"; sed 's/^/    /' "$TMP/err.txt"; continue
  fi
  out="$(php "$HERE/assert.php" "$TMP/out.json" "$SITE/stub-writes.json")"
  if [ $? -eq 0 ]; then pass "$label"; else fail "$label"; echo "$out" | sed 's/^/    /'; fi
done

# Usage errors exit 2 with a message on STDERR and nothing on STDOUT.
expect_exit2() {
  local label="$1" msg="$2"; shift 2
  local code
  "$@" > "$TMP/out.txt" 2> "$TMP/err.txt"; code=$?
  if [ "$code" -eq 2 ] && [ ! -s "$TMP/out.txt" ] && grep -qF -- "$msg" "$TMP/err.txt"; then
    pass "$label"
  else
    fail "$label (exit $code)"; sed 's/^/    /' "$TMP/err.txt" "$TMP/out.txt"
  fi
}

expect_exit2 "missing argument" "Missing plugin argument" \
  bash -c 'php "$1" "$2" < "$3"' _ "$HERE/bootstrap.php" "$SITE" "$SCRIPT"
expect_exit2 "unknown plugin" "Plugin path not found" \
  bash -c 'php "$1" "$2" no-such-plugin < "$3"' _ "$HERE/bootstrap.php" "$SITE" "$SCRIPT"
expect_exit2 "plugins directory itself" "Path is not one plugin" \
  bash -c 'php "$1" "$2" . < "$3"' _ "$HERE/bootstrap.php" "$SITE" "$SCRIPT"
expect_exit2 "WordPress not loaded" "WordPress is not loaded" \
  php "$SCRIPT"

# A copy inside the audited plugin refuses to run.
cp "$SCRIPT" "$PLUGINS/acme-plugin/hook-map.php"
expect_exit2 "script inside the plugin" "inside the audited plugin" \
  php "$HERE/bootstrap.php" "$SITE" --file "$PLUGINS/acme-plugin/hook-map.php" acme-plugin
rm -f "$PLUGINS/acme-plugin/hook-map.php"

exit "$FAILED"
