<?php
/**
 * Checks one hook-map JSON document for the fabricated acme-plugin.
 *
 * Usage: php assert.php <inventory.json> <stub-writes.json>
 * Prints one "FAIL ..." line per failed check. Exit status: 0 = all checks
 * passed, 1 = at least one check failed.
 */

$doc    = json_decode( (string) file_get_contents( $argv[1] ), true );
$writes = json_decode( (string) file_get_contents( $argv[2] ), true );
$failed = 0;

$check = static function ( $ok, $label ) use ( &$failed ) {
	if ( ! $ok ) {
		echo "FAIL $label\n";
		++$failed;
	}
};

if ( ! is_array( $doc ) ) {
	echo "FAIL output is not a JSON object\n";
	exit( 1 );
}

$sections = array( 'admin_post', 'ajax', 'cron', 'meta', 'rest', 'settings', 'shortcodes', 'xmlrpc' );
foreach ( array_merge( $sections, array( 'tool', 'plugin_path', 'totals', 'blind_spots' ) ) as $key ) {
	$check( array_key_exists( $key, $doc ), "top-level key $key" );
}
$check( 'totals' === array_key_first( $doc ), 'totals is the first key' );
$check( array_keys( $doc['totals'] ) === $sections, 'totals lists the sections in alphabetical order' );
$positions = array_map( static function ( $section ) use ( $doc ) { return array_search( $section, array_keys( $doc ), true ); }, $sections );
$sorted    = $positions;
sort( $sorted );
$check( $positions === $sorted, 'sections are emitted in alphabetical order' );
foreach ( $sections as $section ) {
	$check( isset( $doc[ $section ], $doc['totals'][ $section ] ) && count( $doc[ $section ] ) === $doc['totals'][ $section ], "totals.$section matches the section length" );
}
$check( '/acme-plugin' === substr( (string) $doc['plugin_path'], -12 ), 'plugin_path ends in /acme-plugin' );
$check( is_array( $doc['blind_spots'] ) && false !== strpos( implode( ' ', $doc['blind_spots'] ), 'is_admin()' ), 'blind_spots names is_admin()' );
$check( array() === $writes, 'no write API was called' );

// Every location is plugin-relative, a core path, "internal" or "unknown".
$location_ok = static function ( $location ) {
	return is_string( $location ) && 1 === preg_match( '#^((includes/)?[a-z-]+\.php|wp-includes/[a-z-]+\.php):\d+$|^(internal|unknown)$#', $location );
};

$json = json_encode( $doc );
foreach ( array( 'other_', 'other-plugin', '/wp/v2', 'blogname', 'acme_isbn' ) as $needle ) {
	$check( false === strpos( $json, $needle ), "output holds nothing that matches $needle" );
}

// REST.
$by_route = array();
foreach ( $doc['rest'] as $endpoint ) {
	$by_route[ $endpoint['route'] . ' ' . implode( ',', $endpoint['methods'] ) ] = $endpoint;
	$check( $location_ok( $endpoint['callback']['location'] ?? null ), 'rest callback location format for ' . $endpoint['route'] );
}
$expected_routes = array(
	'/acme/v1/items GET',
	'/acme/v1/items/(?P<id>\d+) POST,PUT',
	'/acme/v1/items/(?P<id>\d+) DELETE',
	'/acme/v1/ping GET',
	'/acme/v1/acme-posts GET',
);
$actual_routes   = array_keys( $by_route );
sort( $expected_routes );
sort( $actual_routes );
$check( $expected_routes === $actual_routes, 'rest endpoints are exactly the five acme endpoints' );

$items = $by_route['/acme/v1/items GET'] ?? array();
$check( 'open' === ( $items['permission_callback'] ?? null ), 'items permission is open' );
$weak = array_column( $items['args_missing_callbacks'] ?? array(), 'name' );
$check( array( 'page', 'search' ) === $weak, 'items args missing callbacks are page and search' );

$update = $by_route['/acme/v1/items/(?P<id>\d+) POST,PUT'] ?? array();
$check( 'none' === ( $update['permission_callback'] ?? null ), 'update permission is none' );
$check( 'Acme_Rest::update_item' === ( $update['callback']['callable'] ?? null ), 'Class::method string resolves' );

$delete = $by_route['/acme/v1/items/(?P<id>\d+) DELETE'] ?? array();
$check( 'Acme_Rest->can_delete' === ( $delete['permission_callback']['callable'] ?? null ), 'delete permission is the plugin method' );
$check( 1 === preg_match( '#^includes/class-acme-rest\.php:\d+$#', $delete['permission_callback']['location'] ?? '' ), 'delete permission location is file:line in the plugin' );
$check( 0 === strpos( $delete['callback']['callable'] ?? '', '{closure}' ), 'closure callback resolves' );

$ping = $by_route['/acme/v1/ping GET'] ?? array();
$check( 'Acme_Ping->__invoke' === ( $ping['callback']['callable'] ?? null ), 'invokable object resolves' );
$check( 1 === preg_match( '#^acme-plugin\.php:\d+$#', $ping['permission_callback']['location'] ?? '' ), 'function permission callback location' );

$posts = $by_route['/acme/v1/acme-posts GET'] ?? array();
$check( 0 === strpos( $posts['callback']['location'] ?? '', 'wp-includes/' ), 'inherited core method keeps its core location' );

// AJAX and admin-post.
$ajax = array();
foreach ( $doc['ajax'] as $row ) {
	$ajax[] = $row['hook'] . '|' . ( $row['nopriv'] ? 'nopriv' : 'priv' ) . '|' . $row['priority'];
	$check( $location_ok( $row['location'] ), 'ajax location format for ' . $row['hook'] );
}
sort( $ajax );
$check( array( 'wp_ajax_acme_mixed|priv|10', 'wp_ajax_acme_save|priv|10', 'wp_ajax_nopriv_acme_lookup|nopriv|20' ) === $ajax, 'ajax rows, nopriv flags and priorities' );
$check( 1 === count( $doc['admin_post'] ) && 'acme_export' === $doc['admin_post'][0]['action'], 'admin_post row for acme_export' );

// Shortcodes, settings, meta, cron, XML-RPC.
$check( array( 'acme_box' ) === array_column( $doc['shortcodes'], 'tag' ), 'shortcodes are acme_box only' );

$settings = array_column( $doc['settings'], 'attribution', 'option' );
ksort( $settings );
$check(
	array(
		'acme_options'      => 'callback',
		'acme_rest_setting' => 'registration',
	) === $settings,
	'settings and their attribution'
);
$check( array( 'acme_plain' ) === ( $doc['untraced_names_matching_slug']['settings'] ?? null ), 'untraced acme_plain listed by name only' );
$options = array_column( $doc['settings'], null, 'option' );
$check( true === ( $options['acme_options']['show_in_rest'] ?? null ) && 'acme' === ( $options['acme_options']['group'] ?? null ), 'acme_options group and show_in_rest' );
$check( true === ( $options['acme_options']['name_matches_slug'] ?? null ), 'acme_options name matches the slug head' );

$meta = array();
foreach ( $doc['meta'] as $row ) {
	$meta[ $row['object_type'] . ':' . $row['meta_key'] ] = $row;
}
ksort( $meta );
$check( array( 'post:_acme_secret', 'post:acme_flag' ) === array_keys( $meta ), 'traced meta keys for subtype "" only' );
$check( array( 'acme_pref' ) === ( $doc['untraced_names_matching_slug']['meta'] ?? null ), 'untraced acme_pref listed by name only' );
$check( true === ( $meta['post:_acme_secret']['protected'] ?? null ), '_acme_secret is protected' );
$check( 'registration' === ( $meta['post:_acme_secret']['attribution'] ?? null ), 'register_post_meta() wrapper traced to the plugin' );
$check( '__return_false' === ( $meta['post:_acme_secret']['auth_callback']['callable'] ?? null ), 'default auth_callback for a protected key' );
$check( 'Acme_Rest->can_edit' === ( $meta['post:acme_flag']['auth_callback']['callable'] ?? null ), 'acme_flag auth_callback resolves' );

$check( 1 === count( $doc['cron'] ) && 'acme_daily' === $doc['cron'][0]['hook'], 'cron lists acme_daily only' );
$check( 2 === ( $doc['cron'][0]['events'] ?? null ) && '2026-01-01T00:00:00Z' === ( $doc['cron'][0]['next_run'] ?? null ), 'cron event count and next run' );
$check( array( 'acme_xmlrpc_methods' ) === array_column( $doc['xmlrpc'], 'callable' ), 'xmlrpc callback from the plugin only' );

exit( $failed > 0 ? 1 : 0 );
