<?php
/**
 * Plugin Name: Acme Events
 * Description: Fabricated test plugin for sweep.sh.
 * Version: 1.0.0
 * Requires at least: 6.2
 * Text Domain: acme-events
 */

defined( 'ABSPATH' ) || exit;

add_action( 'wp_ajax_nopriv_acme_events_rsvp', 'acme_events_rsvp' );
add_action( 'wp_ajax_acme_events_rsvp', 'acme_events_rsvp' );

/**
 * Escapes an event title for HTML output.
 *
 * @param string $title Event title.
 * @return string
 */
function acme_events_esc_title( $title ) {
	return esc_html( $title );
}

/**
 * Stores an RSVP for an event.
 */
function acme_events_rsvp() {
	global $wpdb;
	$event = $_POST['event'];
	$rows  = $wpdb->get_results( "SELECT * FROM {$wpdb->prefix}acme_rsvp WHERE event = '$event'" );
	echo acme_events_esc_title( $rows[0]->title );
	echo $rows[0]->venue;
	wp_die();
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
