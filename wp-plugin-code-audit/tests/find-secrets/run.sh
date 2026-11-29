#!/usr/bin/env bash
# Tests find-secrets.sh against throwaway git repositories built in a temp dir.
# Every key and password is fabricated. Key strings are split in this file so
# the file itself does not hold a complete key pattern.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCAN="$HERE/../../skills/wp-plugin-code-audit/scripts/find-secrets.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Use a clean git configuration: no global hooks, signing or templates.
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=/dev/null
G() { git -C "$REPO" -c user.name=Acme -c user.email=dev@example.com -c commit.gpgsign=false "$@"; }

FAILED=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; FAILED=1; }
check() { if eval "$2"; then pass "$1"; else fail "$1"; fi; }

# --- Fabricated values -------------------------------------------------------
AWS_KEY="AKIA""EXAMPLEEXAMPLE12"
GH_TOKEN="ghp_""EXAMPLEexampleEXAMPLEexample0000001"
STRIPE_SECRET="sk_live_""EXAMPLEexample0001"
STRIPE_PUBLIC="pk_live_""EXAMPLEexample0002"
SLACK_TOKEN="xoxb-""1000-2000-EXAMPLEexample"
DB_PASS_VALUE="acmeDbPass""-fabricated-01"
SMTP_PASS_VALUE="acmeSmtp""Pass-fabricated-02"
NONCE_SALT_VALUE="acme-nonce""-salt-fabricated-value-03"
LICENCE_VALUE="ACME-LIC""-0000-1111-2222"
GENERIC_VALUE="acmeApiToken""Fabricated04"
URL_PASS="acmeUrl""Pass05"
MYSQL_PASS="acmeMysql""Pass06"
VENDOR_VALUE="acmeVendor""Secret07"
CANARY="zqCanary""NeverWrite""Value99"

ALL_VALUES="$AWS_KEY $GH_TOKEN $STRIPE_SECRET $STRIPE_PUBLIC $SLACK_TOKEN $DB_PASS_VALUE $SMTP_PASS_VALUE $NONCE_SALT_VALUE $LICENCE_VALUE $GENERIC_VALUE $URL_PASS $MYSQL_PASS $VENDOR_VALUE $CANARY"

# --- Fabricated repository ---------------------------------------------------
REPO="$TMP/acme-plugin"
mkdir -p "$REPO/includes" "$REPO/assets" "$REPO/keys" "$REPO/vendor/acme/lib"
git init -q "$REPO"

# Commit 1: a .env file that a later commit removes.
printf 'SMTP_PASS=%s\nACME_CANARY_TOKEN=%s\n' "$SMTP_PASS_VALUE" "$CANARY" > "$REPO/.env"
printf '<?php\n// Acme plugin.\n' > "$REPO/acme-plugin.php"
G add -A && G commit -qm "initial"
C1="$(G rev-parse --short HEAD)"

# Commit 2: remove .env, add the code that holds the tree findings.
G rm -q .env
cat > "$REPO/acme-plugin.php" <<EOF
<?php
// Acme plugin.
define( 'ACME_AWS_KEY', '$AWS_KEY' );
define( 'ACME_LICENSE_KEY', '$LICENCE_VALUE' );
\$acme_api_token = '$GENERIC_VALUE';
\$feed = 'https://acme-user:$URL_PASS@example.com/feed/';
\$label = __( 'Password', 'acme' );
\$option = get_option( 'acme_api_token' );
EOF
cat > "$REPO/includes/class-acme-client.php" <<EOF
<?php
\$clients = array(
	'github' => '$GH_TOKEN',
	'stripe_secret' => '$STRIPE_SECRET',
	'slack' => '$SLACK_TOKEN',
);
\$dsn = 'mysql://acme:$MYSQL_PASS@db.example.com/acme';
EOF
cat > "$REPO/wp-config.php" <<EOF
<?php
define( 'DB_PASSWORD', '$DB_PASS_VALUE' );
define( 'DB_USER', 'username_here' );
define( 'AUTH_KEY',         'put your unique phrase here' );
define( 'SECURE_AUTH_KEY',  'put your unique phrase here' );
define( 'NONCE_SALT',       '$NONCE_SALT_VALUE' );
EOF
cat > "$REPO/wp-config-sample.php" <<'EOF'
<?php
define( 'DB_PASSWORD', 'password_here' );
define( 'AUTH_KEY',    'put your unique phrase here' );
EOF
printf 'const acmeStripe = "%s";\n' "$STRIPE_PUBLIC" > "$REPO/assets/acme.js"
printf '{\n  "name": "acme/acme-plugin",\n  "license": "GPL-2.0-or-later"\n}\n' > "$REPO/composer.json"
printf -- '-----BEGIN RSA PRIVATE KEY-----\nMIIEexampleFABRICATED\n-----END RSA PRIVATE KEY-----\n' > "$REPO/keys/acme.pem"
printf '<?php $api_key = "%s";\n' "$VENDOR_VALUE" > "$REPO/vendor/acme/lib/client.php"
printf '{}\n' > "$REPO/credentials.json"
printf 'backup\n' > "$REPO/site.bak"
printf 'vault\n' > "$REPO/vault.kdbx"
G add -A && G commit -qm "add plugin code"
C2="$(G rev-parse --short HEAD)"

BEFORE="$(cd "$REPO" && find . -path ./.git -prune -o -type f -print | sort; G status --porcelain)"

# --- Default run: tree + history ---------------------------------------------
OUT="$TMP/out-default"
SCAN_OUT="$(bash "$SCAN" "$REPO" "$OUT")"; code=$?
TSV="$OUT/secrets.tsv"
SF="$OUT/sensitive-files.txt"
has() { grep -qF -- "$(printf "$2")" "$1"; }

check "default run exits 0" '[ "$code" -eq 0 ]'
check "secrets.tsv header" '[ "$(head -1 "$TSV")" = "$(printf "mode\tclass\tlocation\tkey\tmasked")" ]'
check "cloud key in tree with key name and mask" 'has "$TSV" "tree\tcloud-token\tacme-plugin.php:3\tACME_AWS_KEY\tAKIA…"'
check "github, stripe and slack tokens in tree" '[ "$(grep -c "^tree	cloud-token	includes/class-acme-client.php:" "$TSV")" -eq 3 ]'
check "licence key in tree" 'has "$TSV" "tree\tlicence-key\tacme-plugin.php:4\tACME_LICENSE_KEY\tACME…"'
check "generic assignment in tree" 'has "$TSV" "tree\thardcoded-credential\tacme-plugin.php:5\tacme_api_token\tacme…"'
check "credentials in URL" 'has "$TSV" "tree\tlogin-in-url\tacme-plugin.php:6\t"'
check "mysql URL is a DB credential" 'has "$TSV" "tree\tdatabase-login\tincludes/class-acme-client.php:7\t"'
check "DB_PASSWORD with a real value" 'has "$TSV" "tree\tdatabase-login\twp-config.php:2\tDB_PASSWORD\t"'
check "NONCE_SALT with a real value" 'has "$TSV" "tree\twp-salt\twp-config.php:6\tNONCE_SALT\t"'
check "placeholder salts not reported" '! grep -qE "	(AUTH_KEY|SECURE_AUTH_KEY)	" "$TSV"'
check "sample config not reported" '! grep -q "wp-config-sample.php" "$TSV"'
check "label and get_option lines not reported" '! grep -qE "acme-plugin.php:(7|8)	" "$TSV"'
check "composer licence field not reported" '! grep -q "composer.json" "$TSV"'
check "vendor/ excluded" '! grep -q "vendor/" "$TSV"'
check "publishable key is public, not secret" 'has "$TSV" "tree\tpublic-id\tassets/acme.js:1\tacmeStripe\tpk_l…" && ! grep -q "assets/acme.js:1	hardcoded" "$TSV"'
check "private key block" 'has "$TSV" "tree\tsigning-key\tkeys/acme.pem:1\tRSA PRIVATE KEY\t-"'
check "removed .env caught in history (add)" 'has "$TSV" "history\tdatabase-login\t$C1:.env\tSMTP_PASS\t"'
check "removed .env caught in history (removal)" 'has "$TSV" "history\tdatabase-login\t$C2:.env\tSMTP_PASS\t"'
check "history finds code added later" 'has "$TSV" "history\tcloud-token\t$C2:acme-plugin.php\tACME_AWS_KEY\tAKIA…"'
check ".env is history-only" 'has "$SF" "history-only\t.env\t$C1"'
check "wp-config.php is tracked" 'has "$SF" "tracked\twp-config.php\t-"'
check "credentials.json, .bak and .kdbx are tracked" 'has "$SF" "tracked\tcredentials.json\t-" && has "$SF" "tracked\tsite.bak\t-" && has "$SF" "tracked\tvault.kdbx\t-"'
check "pem is tracked" 'has "$SF" "tracked\tkeys/acme.pem\t-"'
check "counts printed" 'grep -q "^cloud-token  *tree=4 history=" <<<"$SCAN_OUT" && grep -q "^sensitive-files  *tracked=5 history-only=1" <<<"$SCAN_OUT"'

leak=""
for v in $ALL_VALUES; do
  if grep -rqF -- "$v" "$OUT" || grep -qF -- "$v" <<<"$SCAN_OUT"; then leak="$leak $v"; fi
done
check "no full value in any output" '[ -z "$leak" ]'
[ -n "$leak" ] && echo "    leaked values found in output (not printed)"

AFTER="$(cd "$REPO" && find . -path ./.git -prune -o -type f -print | sort; G status --porcelain)"
check "target unchanged" '[ "$BEFORE" = "$AFTER" ]'

# --- Range: only the second commit -------------------------------------------
OUT="$TMP/out-range"
bash "$SCAN" "$REPO" "$OUT" --rev-range "$C1..$C2" >/dev/null; code=$?
check "range run exits 0" '[ "$code" -eq 0 ]'
check "range keeps the removal commit" 'has "$OUT/secrets.tsv" "history\tdatabase-login\t$C2:.env"'
check "range drops the first commit" '! grep -q "	$C1:" "$OUT/secrets.tsv"'
check "range implies history only" '! grep -q "^tree	" "$OUT/secrets.tsv"'

# --- Tree only ---------------------------------------------------------------
OUT="$TMP/out-tree"
bash "$SCAN" "$REPO" "$OUT" --tree >/dev/null; code=$?
check "tree-only run has no history rows" '[ "$code" -eq 0 ] && ! grep -q "^history	" "$OUT/secrets.tsv"'

# --- Not a git repository (for example an unpacked zip) ----------------------
PLAIN="$TMP/acme-plugin-zip"
mkdir -p "$PLAIN"
cp "$REPO/acme-plugin.php" "$REPO/wp-config.php" "$PLAIN/"
mkdir -p "$PLAIN/node_modules/acme"
printf 'const token = "%s";\n' "$VENDOR_VALUE" > "$PLAIN/node_modules/acme/index.js"
OUT="$TMP/out-plain"
PLAIN_OUT="$(bash "$SCAN" "$PLAIN" "$OUT")"; code=$?
check "non-git run exits 0" '[ "$code" -eq 0 ]'
check "non-git run notes skipped history" 'grep -q "history scan skipped" <<<"$PLAIN_OUT"'
check "non-git run scans files" 'has "$OUT/secrets.tsv" "tree\tcloud-token\tacme-plugin.php:3"'
check "non-git run excludes node_modules" '! grep -q "node_modules" "$OUT/secrets.tsv"'
check "non-git wp-config.php is tracked" 'has "$OUT/sensitive-files.txt" "tracked\twp-config.php"'

# --- Refusals ----------------------------------------------------------------
bash "$SCAN" "$REPO" "$REPO/audit-out" >/dev/null 2>&1; code=$?
check "out-dir inside target is refused with exit 2" '[ "$code" -eq 2 ] && [ ! -e "$REPO/audit-out" ]'
bash "$SCAN" "$REPO" "$REPO" >/dev/null 2>&1; code=$?
check "out-dir equal to target is refused" '[ "$code" -eq 2 ]'
bash "$SCAN" "$REPO/includes" "$REPO/includes/../includes/x" >/dev/null 2>&1; code=$?
check "out-dir inside target via .. is refused" '[ "$code" -eq 2 ] && [ ! -e "$REPO/includes/x" ]'
bash "$SCAN" "$REPO" >/dev/null 2>&1; code=$?
check "missing out-dir is a usage error" '[ "$code" -eq 2 ]'

exit "$FAILED"
