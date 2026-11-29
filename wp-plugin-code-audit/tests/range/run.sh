#!/usr/bin/env bash
# Runs range.sh against throwaway git repositories built in a temp folder.
# Every repository, tag and file is fabricated. Exit status: 0 = all cases
# pass, 1 = at least one case failed.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RANGE="$HERE/../../skills/wp-plugin-code-audit/scripts/range.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/range-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
FAILED=0
CASE=""

export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_DATE="2026-05-29T10:00:00Z"
export GIT_COMMITTER_DATE="2026-05-29T10:00:00Z"

gt() { git -c user.name=Test -c user.email=test@example.com -c init.defaultBranch=main "$@"; }

commit() {
  gt -C "$1" add -A
  gt -C "$1" commit -q -m "$2"
}

fail() {
  echo "FAIL $CASE: $*"
  FAILED=1
  CASE_OK=0
}

start() {
  CASE="$1"
  CASE_OK=1
}

finish() {
  [ "$CASE_OK" -eq 1 ] && echo "ok   $CASE"
  return 0
}

expect_line() {
  grep -qF -- "$2" <<<"$1" || fail "missing line: $2"
}

reject_line() {
  if grep -qF -- "$2" <<<"$1"; then fail "unexpected line: $2"; fi
}

# Succeeds when changed.json in $1 holds an entry for path $2 with status $3
# and the line spans $4 (a JSON list).
has_row() {
  python3 - "$1/changed.json" "$2" "$3" "$4" <<'PYEOF'
import json, sys
rows = json.load(open(sys.argv[1]))
want = {"path": sys.argv[2], "status": sys.argv[3], "lines": json.loads(sys.argv[4])}
sys.exit(0 if want in rows and list(want) == list(next(r for r in rows if r["path"] == want["path"])) else 1)
PYEOF
}

plugin_file() {
  cat > "$1/acme-events.php" <<EOF
<?php
/**
 * Plugin Name: Acme Events
 * Plugin URI: https://example.com/
 * Version: $2
 */
EOF
}

# Builds a plugin repository with a tagged release and one later commit.
# $1 = repo path, $2 = Version header after the release.
make_repo() {
  mkdir -p "$1/includes"
  gt -C "$1" init -q
  plugin_file "$1" 1.4.0
  printf '<?php\n// One.\n// Two.\n// Three.\n' > "$1/includes/class-events.php"
  printf '<?php\n// Helper one.\n// Helper two.\n// Helper three.\n// Helper four.\n// Helper five.\n' > "$1/includes/helpers.php"
  commit "$1" "Initial release"
  gt -C "$1" tag 1.3.0
  printf '<?php\n// One.\n// Two.\n// Three.\n// Four.\n' > "$1/includes/class-events.php"
  commit "$1" "Release 1.4.0"
  gt -C "$1" tag v1.4.0
  plugin_file "$1" "$2"
  printf '<?php\n// One.\n// Changed.\n// Three.\n// Four.\n// Five.\n' > "$1/includes/class-events.php"
  printf '<?php\n// New file.\n// Second line.\n' > "$1/includes/class-tickets.php"
  commit "$1" "Add tickets"
}

# --- base ref ------------------------------------------------------------------
start "--base resolves the range"
R="$TMP/agree/acme-events"; O="$TMP/agree-out"
make_repo "$R" 1.4.0
out="$(bash "$RANGE" "$R" "$O" --base v1.4.0)"; code=$?
[ "$code" -eq 0 ] || fail "exit $code"
expect_line "$out" "Range: v1.4.0 ("
expect_line "$out" "Commits: 1 · Files changed: 2 (PHP 2)"
expect_line "$out" "Audit this range? Answer yes, or give another base and head."
reject_line "$out" "WARN"
[ -f "$O/scope.json" ] || fail "scope.json missing"
python3 - "$O/scope.json" "$(git -C "$R" rev-parse v1.4.0)" "$(git -C "$R" rev-parse HEAD)" <<'PYEOF' || fail "scope.json values are wrong"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["base_ref"] == "v1.4.0" and d["head_ref"] == "HEAD"
assert d["commits"] == 1 and d["files"] == 2
assert d["base_sha"] == sys.argv[2] and d["fork_point"] == d["base_sha"]
assert d["head_sha"] == sys.argv[3]
assert "release_sources" not in d
assert d["warnings"] == []
PYEOF
# Added file: every new line. Modified file: line 3 changed, line 6 added.
has_row "$O" includes/class-tickets.php A '[[1,3]]' || fail "added-file entry wrong"
has_row "$O" includes/class-events.php M '[[3,3],[6,6]]' || fail "modified-file entry wrong"
finish

# --- base not an ancestor of head ---------------------------------------------
start "base not an ancestor of head"
R="$TMP/branch/acme-events"; O="$TMP/branch-out"
make_repo "$R" 1.4.0
gt -C "$R" checkout -q -b release 1.3.0
printf '<?php\n// Hotfix.\n' > "$R/includes/hotfix.php"
commit "$R" "Hotfix"
gt -C "$R" tag 2.0.0
gt -C "$R" checkout -q main
out="$(bash "$RANGE" "$R" "$O" --base 2.0.0)"; code=$?
[ "$code" -eq 0 ] || fail "exit $code"
expect_line "$out" "WARN: 2.0.0 is not in the history of HEAD; the diff starts at their merge base"
finish

# --- missing base ---------------------------------------------------------------
start "missing --base refused"
err="$(bash "$RANGE" "$R" "$TMP/no-base-out" 2>&1 >/dev/null)"; code=$?
[ "$code" -eq 2 ] || fail "expected exit 2, got $code"
expect_line "$err" "give --base <ref>"
finish

# --- explicit base and head ---------------------------------------------------
start "explicit --base and --head"
R="$TMP/explicit/acme-events"; O="$TMP/explicit-out"
make_repo "$R" 1.4.0
out="$(bash "$RANGE" "$R" "$O" --base 1.3.0 --head v1.4.0)"; code=$?
[ "$code" -eq 0 ] || fail "exit $code"
expect_line "$out" "Range: 1.3.0 ($(git -C "$R" rev-parse --short=7 1.3.0)) .. v1.4.0 ($(git -C "$R" rev-parse --short=7 v1.4.0))"
expect_line "$out" "Commits: 1 · Files changed: 1 (PHP 1)"
has_row "$O" includes/class-events.php M '[[5,5]]' || fail "explicit-range entry wrong"
finish

start "base ref that does not resolve refused"
err="$(bash "$RANGE" "$R" "$TMP/bad-ref-out" --base 9.9.9 2>&1 >/dev/null)"; code=$?
[ "$code" -eq 2 ] || fail "expected exit 2, got $code"
expect_line "$err" "base ref does not resolve to a commit: 9.9.9"
finish

# --- refusals -----------------------------------------------------------------
start "out-dir inside the plugin refused"
R="$TMP/explicit/acme-events"
err="$(bash "$RANGE" "$R" "$R/audit-out" --base 1.3.0 2>&1 >/dev/null)"; code=$?
[ "$code" -eq 2 ] || fail "expected exit 2, got $code"
expect_line "$err" "out-dir is inside the plugin directory"
[ -e "$R/audit-out" ] && fail "out-dir was created inside the plugin"
[ -z "$(git -C "$R" status --porcelain)" ] || fail "repository changed"
finish

start "plugin-dir that is not a git work tree refused"
mkdir -p "$TMP/plain/acme-events"
err="$(bash "$RANGE" "$TMP/plain/acme-events" "$TMP/plain-out" --base HEAD 2>&1 >/dev/null)"; code=$?
[ "$code" -eq 2 ] || fail "expected exit 2, got $code"
expect_line "$err" "not a git work tree"
finish

# --- dirty working tree -------------------------------------------------------
start "dirty working tree warning"
R="$TMP/dirty/acme-events"; O="$TMP/dirty-out"
make_repo "$R" 1.4.0
printf '<?php\n// Uncommitted.\n' >> "$R/includes/helpers.php"
before="$(git -C "$R" status --porcelain)"
out="$(bash "$RANGE" "$R" "$O" --base v1.4.0)"; code=$?
[ "$code" -eq 0 ] || fail "exit $code"
expect_line "$out" "WARN: Uncommitted edits exist in the working tree and are outside this range"
[ "$before" = "$(git -C "$R" status --porcelain)" ] || fail "repository changed"
out="$(bash "$RANGE" "$R" "$O" --base 1.3.0 --head v1.4.0)"
reject_line "$out" "uncommitted changes"
finish

# --- rename -------------------------------------------------------------------
start "rename recorded with the new path"
R="$TMP/rename/acme-events"; O="$TMP/rename-out"
make_repo "$R" 1.4.0
gt -C "$R" tag 1.5.0
gt -C "$R" mv includes/helpers.php includes/functions.php
printf '// Added after rename.\n' >> "$R/includes/functions.php"
commit "$R" "Rename helpers"
out="$(bash "$RANGE" "$R" "$O" --base 1.5.0)"; code=$?
[ "$code" -eq 0 ] || fail "exit $code"
has_row "$O" includes/functions.php R '[[7,7]]' || fail "rename entry wrong: $(cat "$O/changed.json")"
grep -qF 'helpers.php' "$O/changed.json" && fail "old path present"
finish

# --- deleted file -------------------------------------------------------------
start "deleted file has no line ranges"
R="$TMP/delete/acme-events"; O="$TMP/delete-out"
make_repo "$R" 1.4.0
gt -C "$R" tag 1.5.0
gt -C "$R" rm -q includes/helpers.php
commit "$R" "Remove helpers"
bash "$RANGE" "$R" "$O" --base 1.5.0 >/dev/null || fail "exit $?"
has_row "$O" includes/helpers.php D '[]' || fail "deleted-file entry wrong"
finish

# --- plugin in a subdirectory of a site repository -----------------------------
start "plugin in a subdirectory"
S="$TMP/site"; R="$S/wp-content/plugins/acme-events"; O="$TMP/site-out"
mkdir -p "$R"; gt -C "$S" init -q
plugin_file "$R" 1.0.0; printf 'Example.\n' > "$S/example.txt"
commit "$S" "Start"; gt -C "$S" tag 1.0.0
printf '// More.\n' >> "$R/acme-events.php"; printf 'Other.\n' >> "$S/example.txt"
commit "$S" "Change"
out="$(bash "$RANGE" "$R" "$O" --base 1.0.0)"; code=$?
[ "$code" -eq 0 ] || fail "exit $code"
expect_line "$out" "Files changed: 1 (PHP 1)"
has_row "$O" acme-events.php M '[[7,7]]' || fail "subdirectory entry wrong: $(cat "$O/changed.json")"
err="$(bash "$RANGE" "$R" "$S/audit-out" --base 1.0.0 2>&1 >/dev/null)"; code=$?
[ "$code" -eq 2 ] || fail "out-dir in the work tree: expected exit 2, got $code"
finish

exit "$FAILED"
