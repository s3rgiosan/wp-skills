<?php
/**
 * Minimal stand-ins for the WordPress core APIs that hook-map.php
 * reads. They keep the data shapes of core: WP_Hook::$callbacks, the
 * register_setting() and register_meta() argument defaults, and the
 * normalized handler arrays from WP_REST_Server::get_routes().
 *
 * Every write API records the call in $GLOBALS['stub_writes'] so the test
 * can assert that the inventory made no writes.
 */

$GLOBALS['wp_version']             = '0.0.0-stub';
$GLOBALS['wp_filter']              = array();
$GLOBALS['wp_actions']             = array();
$GLOBALS['shortcode_tags']         = array();
$GLOBALS['wp_registered_settings'] = array();
$GLOBALS['wp_meta_keys']           = array();
$GLOBALS['stub_options']           = array();
$GLOBALS['stub_writes']            = array();

final class WP_Hook {
	public $callbacks = array();
}

function wp_normalize_path( $path ) {
	$path = str_replace( '\\', '/', (string) $path );
	return (string) preg_replace( '|(?<=.)/+|', '/', $path );
}

function __return_true() {
	return true;
}

function __return_false() {
	return false;
}

function absint( $value ) {
	return abs( (int) $value );
}

function sanitize_key( $key ) {
	return (string) preg_replace( '/[^a-z0-9_\-]/', '', strtolower( (string) $key ) );
}

function sanitize_text_field( $str ) {
	return trim( strip_tags( (string) $str ) );
}

function add_filter( $hook_name, $callback, $priority = 10, $accepted_args = 1 ) {
	if ( ! isset( $GLOBALS['wp_filter'][ $hook_name ] ) ) {
		$GLOBALS['wp_filter'][ $hook_name ] = new WP_Hook();
	}
	$hook                               = $GLOBALS['wp_filter'][ $hook_name ];
	$index                              = 'cb' . count( $hook->callbacks[ $priority ] ?? array() ) . '_' . mt_rand();
	$hook->callbacks[ $priority ][ $index ] = array(
		'function'      => $callback,
		'accepted_args' => (int) $accepted_args,
	);
	ksort( $hook->callbacks, SORT_NUMERIC );
	return true;
}

function add_action( $hook_name, $callback, $priority = 10, $accepted_args = 1 ) {
	return add_filter( $hook_name, $callback, $priority, $accepted_args );
}

function remove_filter( $hook_name, $callback, $priority = 10 ) {
	if ( ! isset( $GLOBALS['wp_filter'][ $hook_name ]->callbacks[ $priority ] ) ) {
		return false;
	}
	foreach ( $GLOBALS['wp_filter'][ $hook_name ]->callbacks[ $priority ] as $index => $item ) {
		if ( $item['function'] === $callback ) {
			unset( $GLOBALS['wp_filter'][ $hook_name ]->callbacks[ $priority ][ $index ] );
			return true;
		}
	}
	return false;
}

function remove_action( $hook_name, $callback, $priority = 10 ) {
	return remove_filter( $hook_name, $callback, $priority );
}

function apply_filters( $hook_name, $value, ...$args ) {
	if ( ! isset( $GLOBALS['wp_filter'][ $hook_name ] ) ) {
		return $value;
	}
	foreach ( $GLOBALS['wp_filter'][ $hook_name ]->callbacks as $items ) {
		foreach ( $items as $item ) {
			$params = array_slice( array_merge( array( $value ), $args ), 0, $item['accepted_args'] );
			$value  = call_user_func_array( $item['function'], $params );
		}
	}
	return $value;
}

function do_action( $hook_name, ...$args ) {
	$GLOBALS['wp_actions'][ $hook_name ] = ( $GLOBALS['wp_actions'][ $hook_name ] ?? 0 ) + 1;
	if ( ! isset( $GLOBALS['wp_filter'][ $hook_name ] ) ) {
		return;
	}
	foreach ( $GLOBALS['wp_filter'][ $hook_name ]->callbacks as $items ) {
		foreach ( $items as $item ) {
			call_user_func_array( $item['function'], array_slice( $args, 0, $item['accepted_args'] ) );
		}
	}
}

function did_action( $hook_name ) {
	return $GLOBALS['wp_actions'][ $hook_name ] ?? 0;
}

function add_shortcode( $tag, $callback ) {
	$GLOBALS['shortcode_tags'][ $tag ] = $callback;
}

function register_setting( $option_group, $option_name, $args = array() ) {
	$defaults = array(
		'type'              => 'string',
		'group'             => $option_group,
		'description'       => '',
		'sanitize_callback' => null,
		'show_in_rest'      => false,
	);
	$args     = array_merge( $defaults, $args );
	do_action( 'register_setting', $option_group, $option_name, $args );
	$GLOBALS['wp_registered_settings'][ $option_name ] = $args;
}

function get_registered_settings() {
	return $GLOBALS['wp_registered_settings'];
}

function is_protected_meta( $meta_key, $meta_type = '' ) {
	$protected = strlen( $meta_key ) > 0 && '_' === $meta_key[0];
	return apply_filters( 'is_protected_meta', $protected, $meta_key, $meta_type );
}

function register_meta( $object_type, $meta_key, $args ) {
	$defaults = array(
		'object_subtype'    => '',
		'type'              => 'string',
		'sanitize_callback' => null,
		'auth_callback'     => null,
		'show_in_rest'      => false,
	);
	$args     = apply_filters( 'register_meta_args', $args, $defaults, $object_type, $meta_key );
	$args     = array_merge( $defaults, $args );
	if ( empty( $args['auth_callback'] ) ) {
		$args['auth_callback'] = is_protected_meta( $meta_key, $object_type ) ? '__return_false' : '__return_true';
	}
	$subtype = $args['object_subtype'];
	unset( $args['object_subtype'] );
	$GLOBALS['wp_meta_keys'][ $object_type ][ $subtype ][ $meta_key ] = $args;
	return true;
}

function register_post_meta( $post_type, $meta_key, array $args ) {
	$args['object_subtype'] = $post_type;
	return register_meta( 'post', $meta_key, $args );
}

function get_registered_meta_keys( $object_type, $object_subtype = '' ) {
	return $GLOBALS['wp_meta_keys'][ $object_type ][ $object_subtype ] ?? array();
}

function get_option( $option, $default_value = false ) {
	return $GLOBALS['stub_options'][ $option ] ?? $default_value;
}

// Write APIs: record the call only.
foreach ( array( 'update_option', 'add_option', 'delete_option', 'set_transient', 'delete_transient', 'wp_schedule_event', 'wp_schedule_single_event', 'update_post_meta', 'add_post_meta', 'wp_insert_post' ) as $stub_write_fn ) {
	eval( 'function ' . $stub_write_fn . '( ...$a ) { $GLOBALS["stub_writes"][] = "' . $stub_write_fn . '"; return true; }' );
}

class WP_REST_Controller {
	public function get_items( $request ) {
		return array();
	}
}

class WP_REST_Server {
	protected $endpoints     = array();
	protected $route_options = array();

	public function register_route( $route_namespace, $route, $route_args ) {
		$this->route_options[ $route ] = array( 'namespace' => $route_namespace );
		$existing                      = $this->endpoints[ $route ] ?? array();
		$this->endpoints[ $route ]     = array_merge( $existing, $route_args );
	}

	public function get_routes() {
		$endpoints = $this->endpoints;
		foreach ( $endpoints as $route => &$handlers ) {
			foreach ( $handlers as $key => &$handler ) {
				$methods            = is_string( $handler['methods'] ) ? explode( ',', $handler['methods'] ) : (array) $handler['methods'];
				$handler['methods'] = array();
				foreach ( $methods as $method ) {
					$handler['methods'][ strtoupper( trim( $method ) ) ] = true;
				}
				$handler += array( 'args' => array() );
			}
		}
		return $endpoints;
	}

	public function get_route_options( $route ) {
		return $this->route_options[ $route ] ?? null;
	}
}

function rest_get_server() {
	if ( empty( $GLOBALS['wp_rest_server'] ) ) {
		$GLOBALS['wp_rest_server'] = new WP_REST_Server();
		do_action( 'rest_api_init', $GLOBALS['wp_rest_server'] );
	}
	return $GLOBALS['wp_rest_server'];
}

function register_rest_route( $route_namespace, $route, $args = array() ) {
	if ( isset( $args['callback'] ) ) {
		$args = array( $args );
	}
	foreach ( $args as &$group ) {
		$group += array(
			'methods' => 'GET',
			'args'    => array(),
		);
	}
	rest_get_server()->register_route( $route_namespace, '/' . trim( $route_namespace, '/' ) . '/' . ltrim( $route, '/' ), $args );
	return true;
}

// Core registrations made on rest_api_init. The inventory must drop them.
function stub_register_initial_settings() {
	register_setting( 'general', 'blogname', array( 'show_in_rest' => true ) );
}

function stub_create_initial_rest_routes() {
	register_rest_route(
		'wp/v2',
		'/stub-items',
		array(
			'callback'            => '__return_true',
			'permission_callback' => '__return_true',
		)
	);
}

add_action( 'rest_api_init', 'stub_register_initial_settings', 10 );
add_action( 'rest_api_init', 'stub_create_initial_rest_routes', 99 );
