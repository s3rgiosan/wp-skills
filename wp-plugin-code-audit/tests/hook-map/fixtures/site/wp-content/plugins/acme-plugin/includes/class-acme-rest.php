<?php
/**
 * Fabricated REST handlers for the hook-map test.
 */

class Acme_Rest {
	public function register_routes() {
		register_rest_route(
			'acme/v1',
			'/items',
			array(
				'methods'             => 'GET',
				'callback'            => array( $this, 'get_items' ),
				'permission_callback' => '__return_true',
				'args'                => array(
					'page'   => array(
						'type'              => 'integer',
						'sanitize_callback' => 'absint',
					),
					'search' => array(
						'type' => 'string',
					),
					'status' => array(
						'sanitize_callback' => 'sanitize_key',
						'validate_callback' => array( $this, 'validate_status' ),
					),
				),
			)
		);

		register_rest_route(
			'acme/v1',
			'/items/(?P<id>\d+)',
			array(
				array(
					'methods'  => 'POST, PUT',
					'callback' => 'Acme_Rest::update_item',
				),
				array(
					'methods'             => 'DELETE',
					'callback'            => static function () {
						return true;
					},
					'permission_callback' => array( $this, 'can_delete' ),
				),
			)
		);

		register_rest_route(
			'acme/v1',
			'/ping',
			array(
				'callback'            => new Acme_Ping(),
				'permission_callback' => 'acme_can_ping',
			)
		);

		register_rest_route(
			'acme/v1',
			'/acme-posts',
			array(
				'callback'            => array( new Acme_Posts_Controller(), 'get_items' ),
				'permission_callback' => array( $this, 'can_delete' ),
			)
		);

		register_setting( 'acme', 'acme_rest_setting', array( 'sanitize_callback' => 'sanitize_text_field' ) );
		register_post_meta( '', '_acme_secret', array( 'sanitize_callback' => 'sanitize_text_field' ) );
		register_post_meta( 'acme_book', 'acme_isbn', array() );
	}

	public function get_items() {
		return array();
	}

	public static function update_item() {
		return true;
	}

	public function can_delete() {
		return false;
	}

	public function can_edit() {
		return false;
	}

	public function validate_status( $value ) {
		return is_string( $value );
	}

	public function save() {
	}
}

class Acme_Ping {
	public function __invoke() {
		return 'pong';
	}
}

class Acme_Posts_Controller extends WP_REST_Controller {
}
