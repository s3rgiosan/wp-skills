<?php
/**
 * Runs hook-map.php against the fabricated site in a temp copy.
 *
 * Usage:
 *   php bootstrap.php <site-dir> [<arg>...] < hook-map.php
 *   php bootstrap.php <site-dir> --file <script> [<arg>...]
 *
 * The site directory holds wp-includes/core-stubs.php and the plugins. The
 * script runs through eval() inside a static method with $args in scope, the
 * way `wp eval-file` runs it. After the run, the number of write API calls
 * goes to <site-dir>/stub-writes.json.
 */

$site = rtrim( $argv[1] ?? '', '/' );
if ( '' === $site || ! is_dir( $site ) ) {
	fwrite( STDERR, "Usage: php bootstrap.php <site-dir> [--file <script>] [<arg>...]\n" );
	exit( 64 );
}

$rest   = array_slice( $argv, 2 );
$script = null;
if ( isset( $rest[0] ) && '--file' === $rest[0] ) {
	$script = $rest[1] ?? '';
	$rest   = array_slice( $rest, 2 );
}

define( 'ABSPATH', $site . '/' );
define( 'WPINC', 'wp-includes' );
define( 'WP_CONTENT_DIR', $site . '/wp-content' );
define( 'WP_PLUGIN_DIR', WP_CONTENT_DIR . '/plugins' );

require ABSPATH . WPINC . '/core-stubs.php';

// Two cron events for acme_daily and one for other_cron, in the version 2 format.
$GLOBALS['stub_options']['cron'] = array(
	1767225600 => array(
		'acme_daily' => array(
			md5( serialize( array() ) ) => array(
				'schedule' => 'daily',
				'args'     => array(),
				'interval' => 86400,
			),
		),
		'other_cron' => array(
			md5( serialize( array() ) ) => array(
				'schedule' => false,
				'args'     => array(),
			),
		),
	),
	1767312000 => array(
		'acme_daily' => array(
			md5( serialize( array( 1 ) ) ) => array(
				'schedule' => 'daily',
				'args'     => array( 1 ),
				'interval' => 86400,
			),
		),
	),
	'version'  => 2,
);

require WP_PLUGIN_DIR . '/acme-plugin/acme-plugin.php';
require WP_PLUGIN_DIR . '/other-plugin/other-plugin.php';

do_action( 'plugins_loaded' );
do_action( 'init' );
do_action( 'wp_loaded' );

final class Stub_Eval_File {
	public static function run( $args, $file ) {
		if ( null === $file ) {
			eval( '?>' . file_get_contents( 'php://stdin' ) );
			return;
		}
		$code = file_get_contents( $file );
		$code = str_replace( '__FILE__', var_export( realpath( $file ), true ), $code );
		eval( '?>' . $code );
	}
}

register_shutdown_function(
	static function () use ( $site ) {
		file_put_contents( $site . '/stub-writes.json', json_encode( $GLOBALS['stub_writes'] ) );
	}
);

Stub_Eval_File::run( $rest, $script );
