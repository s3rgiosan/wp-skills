#!/usr/bin/env bash
# Runs sweep.sh against a copy of the fabricated acme-events plugin in
# fixtures/ and checks the hit files, masking and bundled-code
# table. Files that must not be tracked (vendor/, node_modules/, a key-shaped
# string, git metadata) are made in the copy.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SWEEP="$HERE/../../skills/wp-plugin-code-audit/scripts/sweep.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/sweep-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
FAILED=0

ok() { echo "ok   $1"; }
fail() { echo "FAIL $1"; FAILED=1; }
has() { if grep -qF -- "$2" "$1" 2>/dev/null; then ok "$3"; else fail "$3"; fi; }
lacks() { if grep -qF -- "$2" "$1" 2>/dev/null; then fail "$3"; else ok "$3"; fi; }

# Builds a fresh copy of the fixture at $1.
make_target() {
  local t="$1"
  mkdir -p "$(dirname "$t")"
  cp -R "$HERE/fixtures/acme-events" "$t"
  mkdir -p "$t/vendor/acme/http-client/src" "$t/node_modules/acme-date"
  printf '<?php\necho $_GET["vendor_only"];\n' > "$t/vendor/acme/http-client/src/Client.php"
  printf 'document.body.innerHTML = location.hash;\n' > "$t/node_modules/acme-date/index.js"
  printf 'vendor/acme/pdf-lib export-ignore\n' > "$t/.gitattributes"
  # The key is assembled here so no tracked file holds a key-shaped string.
  KEY="AKIA$(printf 'EXAMPLE%.0s' 1 2)00"
  cat > "$t/includes/keys.php" <<EOF
<?php
defined( 'ABSPATH' ) || exit;
\$acme_events_aws = '$KEY';
\$acme_smtp_password = 'examplepass12345678';
\$acme_feed = wp_remote_get( 'https://demo:examplepass@example.com/feed' );
EOF
}

snapshot() {
  (cd "$1" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 shasum) 2>/dev/null
}

# ------------------------------------------------------------ refusal

T0="$WORK/refuse/acme-events"
make_target "$T0"
bash "$SWEEP" "$T0" "$T0/audit-out" > /dev/null 2>&1; code=$?
if [ "$code" -eq 2 ] && [ ! -e "$T0/audit-out" ]; then ok "refuses out-dir inside the target"; else fail "refuses out-dir inside the target (exit $code)"; fi

# ------------------------------------------------------------ find mode

T="$WORK/find/acme-events"
OUT="$WORK/find-out"
make_target "$T"
BEFORE="$(snapshot "$T")"
bash "$SWEEP" "$T" "$OUT" > "$WORK/stdout.txt"; code=$?
SUM="$OUT/sweep.md"
if [ "$code" -eq 0 ] && [ -f "$SUM" ]; then ok "exits 0 and writes sweep.md"; else fail "exits 0 and writes sweep.md (exit $code)"; fi
if [ "$(wc -l < "$WORK/stdout.txt" | tr -d ' ')" = "1" ] && grep -q '^Sweep: ' "$WORK/stdout.txt"; then ok "prints a one-line summary"; else fail "prints a one-line summary"; fi
if [ "$(snapshot "$T")" = "$BEFORE" ]; then ok "target unchanged"; else fail "target unchanged"; fi

has "$SUM" "File list: find" "find used outside a git work tree"
has "$OUT/hits/1.2-ajax-nopriv.txt" "acme-events.php:12: add_action( 'wp_ajax_nopriv_acme_events_rsvp'" "nopriv handler in 1.2-ajax-nopriv.txt"
has "$OUT/hits/1.1-public-permission.txt" "'permission_callback' => '__return_true'" "__return_true route in 1.1-public-permission.txt"
has "$OUT/hits/3.1-superglobal.txt" "includes/export.php:6:" "file-scope \$_GET in 3.1-superglobal.txt"
lacks "$OUT/hits/3.1-superglobal.txt" "vendor_only" "vendor/ skipped"
lacks "$OUT/hits/16-editor-html.txt" "location.hash" "node_modules/ skipped"
has "$OUT/hits/16-editor-html.txt" "src/blocks/event-card/edit.js:2:" "JS sink in 16-editor-html.txt"
has "$OUT/hits/16-block-render.txt" "src/blocks/event-card/block.json:10:" "block.json render in 16-block-render.txt"
has "$OUT/hits/5.1-wpdb-read.txt" "acme-events.php:31:" "unprepared query in 5.1-wpdb-read.txt"
if [ -f "$OUT/hits/1.11-xmlrpc.txt" ] && [ ! -s "$OUT/hits/1.11-xmlrpc.txt" ]; then ok "zero-hit group still gets a hit file"; else fail "zero-hit group still gets a hit file"; fi
has "$SUM" "| 1.11 | xmlrpc | route | 0 | 0 | hits/1.11-xmlrpc.txt |" "zero row in the counts table"

# Masking.
if grep -rqF "$KEY" "$OUT"; then fail "key-shaped string masked everywhere"; else ok "key-shaped string masked everywhere"; fi
has "$OUT/hits/9.1-key-shape.txt" "includes/keys.php:3: \$acme_events_aws = 'AKIA…';" "key kept to its first 4 characters plus ellipsis"
has "$OUT/hits/9.1-hardcoded-secret.txt" "\$acme_smtp_password = 'exam…';" "password value masked"
has "$OUT/hits/7-remote.txt" "https://demo…@example.com/feed" "URL credentials masked"
if grep -rqF "examplepass" "$OUT"; then fail "no password text left in the output"; else ok "no password text left in the output"; fi

lacks "$SUM" "## Checks per file" "no checks-per-file section"

# Bundled code.
has "$SUM" "| acme/http-client | 1.2.0 | yes | included (vendor/acme/http-client) |" "runtime package released"
has "$SUM" "| acme/legacy-shim | 0.9.0 | no | excluded-by-distignore (vendor/acme/legacy-shim) |" "distignore exclusion"
has "$SUM" "| acme/pdf-lib | 2.0.0 | no | export-ignore (vendor/acme/pdf-lib) |" "export-ignore exclusion"
has "$SUM" "| acme/test-tools | 3.0.0 | no | dev-only |" "dev package is not released"
has "$SUM" "| acme-date | 1.0.0 | dependency |" "npm dependency listed"
has "$SUM" "| acme-build | 2.0.0 | devDependency |" "npm devDependency listed"

# ------------------------------------------------------------ git mode

G="$WORK/git/acme-events"
make_target "$G"
printf 'local-debug.php\nvendor/\nnode_modules/\n' > "$G/.gitignore"
printf '<?php\necho $_REQUEST["ignored_only"];\n' > "$G/local-debug.php"
gg() { git -C "$G" -c user.name="Test" -c user.email="test@example.com" -c commit.gpgsign=false "$@"; }
gg init -q
gg add -A
gg commit -q -m fixture
printf '<?php\necho $_COOKIE["untracked_only"];\n' > "$G/includes/untracked.php"
GIT_BEFORE="$(gg status --porcelain)"
OUT3="$WORK/git-out"
bash "$SWEEP" "$G" "$OUT3" > /dev/null; code=$?
if [ "$code" -eq 0 ]; then ok "git run exits 0"; else fail "git run exits 0 (exit $code)"; fi
has "$OUT3/sweep.md" "File list: git ls-files" "git ls-files used in a work tree"
lacks "$OUT3/hits/3.1-superglobal.txt" "ignored_only" "ignored file skipped"
has "$OUT3/hits/3.1-superglobal.txt" "untracked_only" "untracked, not ignored file scanned"
if [ "$(gg status --porcelain)" = "$GIT_BEFORE" ]; then ok "git work tree unchanged"; else fail "git work tree unchanged"; fi

# Every checklist section with a Detect block has at least one row in patterns.tsv,
# so a new section cannot ship without its sweep patterns.
SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../skills/wp-plugin-code-audit" && pwd)"
PYCHK="$(mktemp)"
cat > "$PYCHK" <<'PY'
import re, sys
fence = "`" * 3 + "bash"
sec, need = None, set()
for line in open(sys.argv[1], encoding="utf-8"):
    m = re.match(r"^#{2,3} (\d+(?:\.\d+)?)\.? ", line)
    if m:
        sec = m.group(1)
    if line.startswith(fence) and sec:
        need.add(sec)
rows = [l for l in open(sys.argv[2], encoding="utf-8") if l.strip() and not l.startswith("#")][1:]
have = {l.split("\t")[0] for l in rows}
print(" ".join(sorted(need - have)))
PY
missing="$(python3 -I "$PYCHK" "$SKILL_DIR/references/security-checklist.md" "$SKILL_DIR/scripts/patterns.tsv")"
rm -f "$PYCHK"
if [ -z "$missing" ]; then ok "every checklist Detect section has patterns.tsv rows"; else fail "checklist sections without patterns.tsv rows: $missing"; fi

exit "$FAILED"
