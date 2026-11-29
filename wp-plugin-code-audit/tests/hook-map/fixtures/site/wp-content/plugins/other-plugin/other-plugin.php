<?php
/**
 * Plugin Name: Other Plugin
 *
 * Fabricated second plugin. Nothing from this file may appear in the
 * inventory of acme-plugin.
 */

function other_handler() {
	return true;
}

function other_xmlrpc_methods( $methods ) {
	return $methods;
}

add_action(
	'rest_api_init',
	static function () {
		register_rest_route(
			'other/v1',
			'/thing',
			array(
				'callback'            => 'other_handler',
				'permission_callback' => 'other_handler',
			)
		);
		register_setting( 'other', 'other_opt', array( 'sanitize_callback' => 'sanitize_text_field' ) );
		register_meta( 'term', 'other_meta', array() );
	}
);

add_action( 'wp_ajax_other_do', 'other_handler' );
add_action( 'wp_ajax_acme_mixed', 'other_handler' );
add_action( 'admin_post_nopriv_other_send', 'other_handler' );
add_shortcode( 'other_tag', 'other_handler' );
add_action( 'other_cron', 'other_handler' );
add_filter( 'xmlrpc_methods', 'other_xmlrpc_methods' );
