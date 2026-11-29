<?php
/**
 * Plugin Name: Acme Plugin
 *
 * Fabricated test plugin. It registers one entry of each kind that
 * hook-map.php lists.
 */

require_once __DIR__ . '/includes/class-acme-rest.php';

function acme_lookup() {
	return 'lookup';
}

function acme_can_ping() {
	return true;
}

function acme_box_shortcode( $atts ) {
	return '<div class="acme-box"></div>';
}

function acme_sanitize_options( $value ) {
	return (array) $value;
}

function acme_run_daily() {
}

function acme_xmlrpc_methods( $methods ) {
	$methods['acme.ping'] = 'acme_can_ping';
	return $methods;
}

$acme_rest = new Acme_Rest();

add_action( 'rest_api_init', array( $acme_rest, 'register_routes' ) );

add_action( 'wp_ajax_acme_save', array( $acme_rest, 'save' ) );
add_action( 'wp_ajax_nopriv_acme_lookup', 'acme_lookup', 20 );
add_action( 'wp_ajax_acme_mixed', 'acme_lookup' );
add_action(
	'admin_post_acme_export',
	static function () {
		return 'export';
	}
);

add_shortcode( 'acme_box', 'acme_box_shortcode' );

add_action( 'acme_daily', 'acme_run_daily' );
add_filter( 'xmlrpc_methods', 'acme_xmlrpc_methods' );

add_action(
	'init',
	static function () use ( $acme_rest ) {
		register_setting(
			'acme',
			'acme_options',
			array(
				'sanitize_callback' => 'acme_sanitize_options',
				'show_in_rest'      => true,
			)
		);
		register_setting( 'acme', 'acme_plain' );
		register_meta(
			'post',
			'acme_flag',
			array(
				'show_in_rest'  => true,
				'auth_callback' => array( $acme_rest, 'can_edit' ),
			)
		);
		register_meta( 'user', 'acme_pref', array() );
	}
);
