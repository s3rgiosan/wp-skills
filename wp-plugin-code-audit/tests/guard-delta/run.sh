#!/usr/bin/env bash
# Builds a throwaway git repository with a fabricated plugin, commits a base
# and a head version, and checks what guard-delta.sh reports for the range.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DELTA="$HERE/../../skills/wp-plugin-code-audit/scripts/guard-delta.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/guard-delta-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
FAILED=0

ok() { echo "ok   $1"; }
fail() { echo "FAIL $1"; FAILED=1; }

# Checks that a section of the report contains (or lacks) a fixed string.
section() {
  awk -v want="$2" '
    /^## / { on = (index($0, want) > 0); next }
    on { print }' "$1"
}
expect_in() {
  if section "$1" "$2" | grep -qF -- "$3"; then ok "$4"; else fail "$4"; fi
}
expect_not_in() {
  if section "$1" "$2" | grep -qF -- "$3"; then fail "$4"; else ok "$4"; fi
}

REPO="$WORK/repo"
mkdir -p "$REPO/includes"
g() { git -C "$REPO" -c user.name="Test" -c user.email="test@example.com" -c commit.gpgsign=false "$@"; }
g init -q

cat > "$REPO/acme-events.php" <<'EOF'
<?php
/**
 * Plugin Name: Acme Events
 */

defined( 'ABSPATH' ) || exit;

add_action( 'admin_post_acme_events_save', 'acme_events_save' );
add_action( 'wp_ajax_acme_events_delete', 'acme_events_delete' );

function acme_events_save() {
	if ( ! current_user_can( 'manage_options' ) ) {
		wp_die();
	}
	check_admin_referer( 'acme_events_save' );
	update_option( 'acme_events_label', sanitize_text_field( wp_unslash( $_POST['label'] ?? '' ) ) );
}

function acme_events_delete() {
	if ( ! current_user_can( 'manage_options' ) ) {
		wp_send_json_error();
	}
	if ( ! wp_verify_nonce( $_POST['nonce'] ?? '', 'acme_events_delete' ) ) {
		wp_send_json_error();
	}
	wp_delete_post( absint( $_POST['id'] ?? 0 ) );
}

function acme_events_title( $title ) {
	return esc_html( $title );
}

add_action(
	'rest_api_init',
	function () {
		register_rest_route(
			'acme-events/v1',
			'/events',
			array(
				'methods'             => 'GET',
				'callback'            => 'acme_events_list',
				'permission_callback' => 'acme_events_can_list',
			)
		);
	}
);
EOF
cat > "$REPO/includes/format.php" <<'EOF'
<?php
defined( 'ABSPATH' ) || exit;

function acme_events_date( $date ) {
	check_admin_referer( 'acme_events_tag#1' );
	return gmdate( 'Y-m-d', strtotime( $date ) );
}
EOF
cat > "$REPO/composer.lock" <<'EOF'
{
	"packages": [
		{ "name": "acme/http-client", "version": "1.2.0" }
	],
	"packages-dev": []
}
EOF
g add -A
g commit -q -m base
BASE="$(g rev-parse HEAD)"

# Head: remove a nonce check, lower a capability, open the REST route, move
# acme_events_title() to another file, reformat the wp_verify_nonce() line,
# add a nopriv handler with a discarded nonce check, add an unguarded and a
# guarded file, bump a locked package and add a bundled library file.
cat > "$REPO/acme-events.php" <<'EOF'
<?php
/**
 * Plugin Name: Acme Events
 */

defined( 'ABSPATH' ) || exit;

add_action( 'admin_post_acme_events_save', 'acme_events_save' );
add_action( 'wp_ajax_acme_events_delete', 'acme_events_delete' );
add_action( 'wp_ajax_nopriv_acme_events_rsvp', 'acme_events_rsvp' );

function acme_events_save() {
	if ( ! current_user_can( 'manage_options' ) ) {
		wp_die();
	}
	update_option( 'acme_events_label', sanitize_text_field( wp_unslash( $_POST['label'] ?? '' ) ) );
}

function acme_events_delete() {
	if ( ! current_user_can( 'edit_posts' ) ) {
		wp_send_json_error();
	}
	if ( ! wp_verify_nonce(   $_POST['nonce'] ?? '',   'acme_events_delete' ) ) { // Reject bad nonces.
		wp_send_json_error();
	}
	wp_delete_post( absint( $_POST['id'] ?? 0 ) );
}

function acme_events_rsvp() {
	wp_verify_nonce( $_POST['nonce'] ?? '', 'acme_events_rsvp' );
	update_post_meta( absint( $_POST['event'] ?? 0 ), 'acme_rsvp', 1 );
}

add_action(
	'rest_api_init',
	function () {
		register_rest_route(
			'acme-events/v1',
			'/events',
			array(
				'methods'             => 'GET',
				'callback'            => 'acme_events_list',
				'permission_callback' => '__return_true',
			)
		);
	}
);
EOF
cat > "$REPO/includes/format.php" <<'EOF'
<?php
defined( 'ABSPATH' ) || exit;

function acme_events_date( $date ) {
	check_admin_referer( 'acme_events_tag#2' );
	return gmdate( 'Y-m-d', strtotime( $date ) );
}

function acme_events_title( $title ) {
	return esc_html( $title );
}
EOF
cat > "$REPO/includes/feed.php" <<'EOF'
<?php
echo wp_json_encode( array( 'events' => array() ) );
EOF
cat > "$REPO/includes/guarded.php" <<'EOF'
<?php
defined( 'ABSPATH' ) || exit;

function acme_events_guarded() {
	return true;
}
EOF
cat > "$REPO/includes/guarded-if.php" <<'EOF'
<?php
if ( ! defined( 'WPINC' ) ) {
	die;
}

function acme_events_guarded_if() {
	return true;
}
EOF
cat > "$REPO/composer.lock" <<'EOF'
{
	"packages": [
		{ "name": "acme/http-client", "version": "1.3.0" }
	],
	"packages-dev": []
}
EOF
mkdir -p "$REPO/vendor/acme/http-client/src"
cat > "$REPO/vendor/acme/http-client/src/Client.php" <<'EOF'
<?php
class Acme_Http_Client {}
EOF
g add -A
g commit -q -m head
HEAD="$(g rev-parse HEAD)"
STATUS_BEFORE="$(g status --porcelain)"

OUT="$WORK/out"
bash "$DELTA" "$REPO" "$BASE..$HEAD" "$OUT" > "$WORK/stdout.txt"; code=$?
REPORT="$OUT/guard-delta.md"
if [ "$code" -eq 0 ] && [ -f "$REPORT" ]; then ok "range form exits 0 and writes guard-delta.md"; else fail "range form exits 0 and writes guard-delta.md (exit $code)"; fi

expect_in "$REPORT" "Checks that disappeared" "acme-events.php:15 — check_admin_referer( 'acme_events_save' );" "removed check_admin_referer listed with its old line"
expect_in "$REPORT" "Checks that disappeared" "current_user_can( 'manage_options' )" "removed manage_options check listed"
expect_not_in "$REPORT" "Checks that disappeared" "esc_html" "moved esc_html() line ignored"
expect_not_in "$REPORT" "Checks that disappeared" "wp_verify_nonce" "reformatted and re-commented wp_verify_nonce() line ignored"
expect_in "$REPORT" "Checks that disappeared" "acme_events_tag#1" "changed string containing # is not cancelled"
expect_in "$REPORT" "Checks made weaker" "current_user_can( 'edit_posts' )" "capability lowered to edit_posts"
expect_in "$REPORT" "Checks made weaker" "was 'manage_options'" "weakened item names the old capability"
expect_in "$REPORT" "Checks made weaker" "'permission_callback' => '__return_true'" "__return_true permission_callback flagged"
expect_in "$REPORT" "Checks made weaker" "wp_verify_nonce( \$_POST['nonce'] ?? '', 'acme_events_rsvp' );" "discarded wp_verify_nonce() flagged"
expect_in "$REPORT" "New ways in" "wp_ajax_nopriv_acme_events_rsvp" "new nopriv handler listed"
expect_in "$REPORT" "New ways in" "includes/feed.php:1 — new PHP file without" "new unguarded file listed"
expect_not_in "$REPORT" "New ways in" "includes/guarded.php" "new guarded file not listed"
expect_not_in "$REPORT" "New ways in" "includes/guarded-if.php" "new file with an if-not-defined guard not listed"
expect_not_in "$REPORT" "New ways in" "vendor/" "vendor file not listed as entry point"
expect_in "$REPORT" "Dependency changes" "composer.lock — modified" "composer.lock change listed"
expect_in "$REPORT" "Dependency changes" "changed acme/http-client 1.2.0 to 1.3.0" "package version change listed"
expect_in "$REPORT" "Dependency changes" "vendor/acme/http-client — 1 files (A 1)" "bundled library change listed"
expect_in "$REPORT" "Counts" "Checks that disappeared:" "counts line present"

# Section order.
order="$(grep -n '^## ' "$REPORT" | cut -d: -f2- | tr '\n' '|')"
if [ "$order" = "## Checks that disappeared|## Checks made weaker|## New ways in|## Dependency changes|## Counts|" ]; then
  ok "sections in order"
else
  fail "sections in order: $order"
fi

# --scope form, as range.sh writes it.
SCOPE_FILE="$WORK/scope.json"
printf '{"base_ref": "main", "base_sha": "%s", "head_ref": "HEAD", "head_sha": "%s", "fork_point": "%s"}\n' "$BASE" "$HEAD" "$BASE" > "$SCOPE_FILE"
bash "$DELTA" "$REPO" --scope "$SCOPE_FILE" "$WORK/out-scope" > /dev/null; code=$?
if [ "$code" -eq 0 ] && diff <(sed 1,3d "$REPORT") <(sed 1,3d "$WORK/out-scope/guard-delta.md") > /dev/null; then
  ok "--scope gives the same items"
else
  fail "--scope gives the same items (exit $code)"
fi

# Refuses an out-dir inside the repository.
bash "$DELTA" "$REPO" "$BASE..$HEAD" "$REPO/audit" > /dev/null 2>&1; code=$?
if [ "$code" -eq 2 ] && [ ! -e "$REPO/audit" ]; then ok "refuses out-dir inside the repository"; else fail "refuses out-dir inside the repository (exit $code)"; fi

# Read-only: no change to the work tree, index or HEAD.
if [ "$(g status --porcelain)" = "$STATUS_BEFORE" ] && [ "$(g rev-parse HEAD)" = "$HEAD" ]; then
  ok "repository unchanged"
else
  fail "repository unchanged"
fi

if [ "$FAILED" -ne 0 ]; then
  echo "--- guard-delta.md"
  cat "$REPORT" 2>/dev/null
fi
exit "$FAILED"
