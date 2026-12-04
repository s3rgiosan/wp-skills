<?php
/**
 * Registers the wp-admin pages built by the admin pages webpack add-on.
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License as published by the Free
 * Software Foundation; either version 2 of the License, or (at your option)
 * any later version.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 *
 * @package MyPlugin
 */

namespace MyPlugin;

defined( 'ABSPATH' ) || exit;

/**
 * Adds a menu entry for each page in `pages.php`, and boots the page with the
 * `@wordpress/boot` script module.
 *
 * A classic "prerequisites" script loads the globals that the modules use and
 * runs the boot call. The class preloads REST responses. A loader script
 * module pulls in `@wordpress/boot` and the route modules of the page.
 */
final class Admin_Pages {

	/**
	 * Absolute path to the pages build folder, with a trailing slash.
	 *
	 * @var string
	 */
	private $dir;

	/**
	 * URL of the pages build folder, with a trailing slash.
	 *
	 * @var string
	 */
	private $url;

	/**
	 * Plugin text domain. Also the prefix of the script module IDs.
	 *
	 * @var string
	 */
	private $text_domain;

	/**
	 * Folder with the plugin's JSON translation files.
	 *
	 * @var string
	 */
	private $languages_dir;

	/**
	 * Prefix of the hooks this class fires: the text domain with underscores.
	 *
	 * @var string
	 */
	private $hook_prefix;

	/**
	 * Page settings from `pages.php`, by page slug.
	 *
	 * @var array<string, array<string, mixed>>|null
	 */
	private $pages = null;

	/**
	 * Page slugs, by admin page hook suffix.
	 *
	 * @var array<string, string>
	 */
	private $hook_suffixes = array();

	/**
	 * Reasons a page cannot load, by page slug.
	 *
	 * @var array<string, string>
	 */
	private $errors = array();

	/**
	 * Constructor.
	 *
	 * @param string $plugin_file  Main plugin file.
	 * @param string $text_domain  Plugin text domain.
	 * @param string $build_folder Pages build folder, relative to the plugin folder.
	 */
	public function __construct( string $plugin_file, string $text_domain, string $build_folder = 'build/admin-pages' ) {
		$build_folder        = trailingslashit( $build_folder );
		$this->dir           = plugin_dir_path( $plugin_file ) . $build_folder;
		$this->url           = plugin_dir_url( $plugin_file ) . $build_folder;
		$this->text_domain   = $text_domain;
		$this->languages_dir = plugin_dir_path( $plugin_file ) . 'languages';
		$this->hook_prefix   = str_replace( '-', '_', $text_domain );
	}

	/**
	 * Hooks the menu and the asset loading.
	 *
	 * The menu entries go to the site admin menu (`admin_menu`).
	 *
	 * @return void
	 */
	public function register() {
		add_action( 'admin_menu', array( $this, 'add_menu_pages' ) );
		add_action( 'admin_enqueue_scripts', array( $this, 'enqueue' ) );
	}

	/**
	 * Adds a menu entry for each page.
	 *
	 * @return void
	 */
	public function add_menu_pages() {
		$pages     = $this->get_pages();
		$top_level = array();
		$children  = array();

		foreach ( $pages as $slug => $page ) {
			if ( empty( $page['parent'] ) ) {
				$top_level[ $slug ] = $page;
			} else {
				$children[ $slug ] = $page;
			}
		}

		// Top-level pages first, so their child pages have a parent to attach to.
		foreach ( $top_level as $slug => $page ) {
			$hook_suffix = add_menu_page(
				$page['title'],
				$page['menuTitle'] ?? $page['title'],
				$page['capability'] ?? 'manage_options',
				$slug,
				$this->render_callback( $slug ),
				$page['icon'] ?? '',
				$page['position'] ?? null
			);

			$this->hook_suffixes[ $hook_suffix ] = $slug;

			$has_children = in_array( $slug, array_column( $children, 'parent' ), true );
			if ( $has_children ) {
				$this->add_own_submenu_entry( $slug, $page );
			}
		}

		foreach ( $children as $slug => $page ) {
			$hook_suffix = add_submenu_page(
				$page['parent'],
				$page['title'],
				$page['menuTitle'] ?? $page['title'],
				$page['capability'] ?? 'manage_options',
				$slug,
				$this->render_callback( $slug ),
				$page['position'] ?? null
			);

			if ( $hook_suffix ) {
				$this->hook_suffixes[ $hook_suffix ] = $slug;
			}
		}
	}

	/**
	 * Adds a submenu entry that opens an existing page.
	 *
	 * Use it when the entries of one page come from PHP at runtime, such as one
	 * list entry per post type. Call it on `admin_menu` after priority 10, so the
	 * page's own entries exist. Each entry renders the same app. The app tells
	 * them apart by the `page` query argument, or by the `dataGlobal` data that
	 * the `<prefix>_admin_page_data` filter builds from it.
	 *
	 * @param string   $slug       Page slug: the folder name under `src/admin-pages/`.
	 * @param string   $menu_slug  Slug of the new entry, unique in the admin menu.
	 * @param string   $menu_title Menu label.
	 * @param int|null $position   Position in the submenu, from 0. Null adds it at the end.
	 * @return string|false Hook suffix of the entry, or false when the page does not exist or the user lacks the capability.
	 */
	public function add_page_screen( string $slug, string $menu_slug, string $menu_title, ?int $position = null ) {
		$page = $this->get_pages()[ $slug ] ?? null;
		if ( null === $page ) {
			return false;
		}

		$is_top_level = empty( $page['parent'] );
		$parent       = $is_top_level ? $slug : $page['parent'];

		if ( $is_top_level && empty( $GLOBALS['submenu'][ $slug ] ) ) {
			$this->add_own_submenu_entry( $slug, $page );
		}

		$hook_suffix = add_submenu_page(
			$parent,
			$page['title'],
			$menu_title,
			$page['capability'] ?? 'manage_options',
			$menu_slug,
			$this->render_callback( $slug ),
			$position
		);

		if ( $hook_suffix ) {
			$this->hook_suffixes[ $hook_suffix ] = $slug;
		}

		return $hook_suffix;
	}

	/**
	 * Enqueues the boot app on a page's screen.
	 *
	 * @param string $hook_suffix The current admin page.
	 * @return void
	 */
	public function enqueue( $hook_suffix ) {
		if ( ! isset( $this->hook_suffixes[ $hook_suffix ] ) ) {
			return;
		}

		$slug = $this->hook_suffixes[ $hook_suffix ];
		$page = $this->get_pages()[ $slug ];

		// The boot module comes from WordPress core.
		$boot_asset_file = ABSPATH . WPINC . '/js/dist/script-modules/boot/index.min.asset.php';
		$route_asset     = $this->get_asset( $slug, 'route' );
		$content_asset   = $this->get_asset( $slug, 'content' );
		if ( ! file_exists( $boot_asset_file ) ) {
			$this->errors[ $slug ] = __( 'This screen needs WordPress 7.0 or later.', 'my-plugin' );
			return;
		}
		if ( null === $route_asset || null === $content_asset ) {
			$this->errors[ $slug ] = __( 'This screen cannot load: its build files are missing.', 'my-plugin' );
			return;
		}

		$boot_asset = require $boot_asset_file;
		$module_id  = $this->text_domain . '/admin-pages/' . $slug;
		$route_id   = $module_id . '/route';
		$content_id = $module_id . '/content';

		wp_register_script_module( $route_id, $this->url . $slug . '/route.js', $route_asset['module_dependencies'], $route_asset['version'] );
		wp_register_script_module( $content_id, $this->url . $slug . '/content.js', $content_asset['module_dependencies'], $content_asset['version'] );
		wp_set_script_module_translations( $route_id, $this->text_domain, $this->languages_dir );
		wp_set_script_module_translations( $content_id, $this->text_domain, $this->languages_dir );

		$routes = array(
			array(
				'path'           => '/',
				'content_module' => $content_id,
				'route_module'   => $route_id,
			),
		);

		/**
		 * Filters the routes of an admin page.
		 *
		 * Each route is an array with `path`, and the IDs of registered script
		 * modules in `content_module` and `route_module`.
		 *
		 * @param array[] $routes Routes of the page.
		 * @param string  $slug   Page slug.
		 */
		$routes = apply_filters( "{$this->hook_prefix}_admin_page_routes", $routes, $slug );

		// The modules read classic scripts from window.wp, so those scripts load first.
		$scripts = array_values(
			array_unique(
				array_merge(
					$boot_asset['dependencies'],
					$route_asset['dependencies'],
					$content_asset['dependencies']
				)
			)
		);

		$missing = array_filter(
			$scripts,
			function ( $script ) {
				return ! wp_script_is( $script, 'registered' );
			}
		);
		if ( $missing ) {
			$this->errors[ $slug ] = sprintf(
				/* translators: %s: comma-separated list of script handles. */
				__( 'This screen cannot load. WordPress does not register these scripts: %s.', 'my-plugin' ),
				implode( ', ', $missing )
			);
			return;
		}

		$this->preload( $page, $slug );

		$handle = $slug . '-prerequisites';
		wp_register_script( $handle, false, $scripts, $boot_asset['version'], true );

		if ( ! empty( $page['dataGlobal'] ) ) {
			/**
			 * Filters the data that an admin page reads from its `dataGlobal` window global.
			 *
			 * @param array  $data Data for the page.
			 * @param string $slug Page slug.
			 */
			$data = apply_filters( "{$this->hook_prefix}_admin_page_data", array(), $slug );

			wp_add_inline_script(
				$handle,
				sprintf(
					'window.%s = %s;',
					$page['dataGlobal'],
					wp_json_encode( $data, JSON_HEX_TAG | JSON_UNESCAPED_SLASHES )
				),
				'before'
			);
		}

		/*
		 * Boot after DOMContentLoaded, so every classic script the boot module reads
		 * from window.wp has run before the module evaluates.
		 */
		$init_js_function = <<<'JS'
		( mountId, routes, initModules ) => {
			const run = async () => {
				const mod = await import( "@wordpress/boot" );
				mod.initSinglePage( { mountId, routes, initModules } );
			};
			if ( document.readyState === "loading" ) {
				document.addEventListener( "DOMContentLoaded", run );
			} else {
				run();
			}
		}
		JS;

		wp_add_inline_script(
			$handle,
			sprintf(
				'( %s )( %s, %s, %s );',
				$init_js_function,
				wp_json_encode( $slug . '-app', JSON_HEX_TAG | JSON_UNESCAPED_SLASHES ),
				wp_json_encode( $routes, JSON_HEX_TAG | JSON_UNESCAPED_SLASHES ),
				wp_json_encode( array(), JSON_HEX_TAG | JSON_UNESCAPED_SLASHES )
			)
		);

		// Styles of the classic scripts, such as wp-components and wp-theme.
		$styles = array_values(
			array_filter(
				$scripts,
				function ( $dependency ) {
					return wp_style_is( $dependency, 'registered' );
				}
			)
		);
		wp_register_style( $handle, false, $styles, $boot_asset['version'] );
		wp_enqueue_style( $handle );

		if ( file_exists( $this->dir . $slug . '/content.css' ) ) {
			wp_enqueue_style( $slug, $this->url . $slug . '/content.css', array( $handle ), $content_asset['version'] );
			wp_style_add_data( $slug, 'rtl', 'replace' );
		}

		$loader_dependencies = array(
			array(
				'import' => 'static',
				'id'     => '@wordpress/boot',
			),
		);
		foreach ( $routes as $route ) {
			if ( isset( $route['route_module'] ) ) {
				$loader_dependencies[] = array(
					'import' => 'static',
					'id'     => $route['route_module'],
				);
			}
			if ( isset( $route['content_module'] ) ) {
				$loader_dependencies[] = array(
					'import' => 'dynamic',
					'id'     => $route['content_module'],
				);
			}
		}

		// Empty module whose dependencies put boot and the routes in the import map.
		wp_register_script_module( $module_id, $this->url . 'loader.js', $loader_dependencies, $content_asset['version'] );

		wp_enqueue_script( $handle );
		wp_enqueue_script_module( $module_id );
	}

	/**
	 * Returns the page settings that the build wrote to `pages.php`.
	 *
	 * @return array<string, array<string, mixed>> Page settings, by page slug.
	 */
	private function get_pages() {
		if ( null === $this->pages ) {
			$file        = $this->dir . 'pages.php';
			$pages       = is_readable( $file ) ? require $file : array();
			$this->pages = is_array( $pages ) ? $pages : array();
		}

		return $this->pages;
	}

	/**
	 * Adds the first submenu entry of a top-level page, with the page's own slug.
	 *
	 * This entry stops WordPress from adding its automatic copy of the top-level
	 * entry. It has no callback: the top-level entry already renders the page.
	 *
	 * @param string $slug Page slug.
	 * @param array  $page Page settings.
	 * @return void
	 */
	private function add_own_submenu_entry( string $slug, array $page ) {
		$title = $page['submenuTitle'] ?? $page['menuTitle'] ?? $page['title'];

		/**
		 * Filters the label of a top-level page's own first submenu entry.
		 *
		 * @param string $title Menu label. Default: `submenuTitle`, then `menuTitle`, then `title`.
		 * @param string $slug  Page slug.
		 */
		$title = apply_filters( "{$this->hook_prefix}_admin_page_submenu_title", $title, $slug );

		add_submenu_page(
			$slug,
			$page['title'],
			$title,
			$page['capability'] ?? 'manage_options',
			$slug
		);
	}

	/**
	 * Returns the menu callback that renders a page.
	 *
	 * @param string $slug Page slug.
	 * @return callable Render callback.
	 */
	private function render_callback( string $slug ) {
		return function () use ( $slug ) {
			$this->render( $slug );
		};
	}

	/**
	 * Reads an entry's `.asset.php` sidecar.
	 *
	 * @param string $slug Page slug.
	 * @param string $name Entry name: `route` or `content`.
	 * @return array{dependencies: string[], module_dependencies: array, version: string}|null Asset data, or null when missing.
	 */
	private function get_asset( string $slug, string $name ) {
		$file = $this->dir . $slug . '/' . $name . '.asset.php';
		if ( ! is_readable( $file ) ) {
			return null;
		}

		$asset = require $file;
		if ( ! is_array( $asset ) ) {
			return null;
		}

		return array(
			'dependencies'        => $asset['dependencies'] ?? array(),
			'module_dependencies' => $asset['module_dependencies'] ?? array(),
			'version'             => $asset['version'] ?? false,
		);
	}

	/**
	 * Preloads REST responses that the page requests on load.
	 *
	 * @param array  $page Page settings.
	 * @param string $slug Page slug.
	 * @return void
	 */
	private function preload( array $page, string $slug ) {
		/*
		 * The site fields that @wordpress/core-data in WordPress 7.1 requests, in
		 * the same order, so the preloaded response matches the request. When
		 * core-data asks for other fields, the page fetches them on load.
		 */
		$paths = array(
			'/?_fields=description,gmt_offset,home,image_max_bit_depth,image_sizes,image_size_threshold,image_strip_meta,name,site_icon,site_icon_url,site_logo,timezone_string,url,page_for_posts,page_on_front,show_on_front',
			array( '/wp/v2/settings', 'OPTIONS' ),
		);

		if ( ! empty( $page['preload'] ) ) {
			$paths = array_merge( $paths, $page['preload'] );
		}

		/**
		 * Filters the REST paths preloaded for an admin page.
		 *
		 * Each entry is a path for a GET request, or an `array( $path, $method )` pair with the method GET or OPTIONS.
		 *
		 * @param array  $paths Paths to preload.
		 * @param string $slug  Page slug.
		 */
		$paths = apply_filters( "{$this->hook_prefix}_admin_page_preload_paths", $paths, $slug );

		$preload_data = array_reduce( $paths, 'rest_preload_api_request', array() );

		wp_add_inline_script(
			'wp-api-fetch',
			sprintf(
				'wp.apiFetch.use( wp.apiFetch.createPreloadingMiddleware( %s ) );',
				wp_json_encode( $preload_data, JSON_HEX_TAG | JSON_UNESCAPED_SLASHES )
			),
			'after'
		);
	}

	/**
	 * Renders a page's mount point.
	 *
	 * @param string $slug Page slug.
	 * @return void
	 */
	private function render( string $slug ) {
		$page  = $this->get_pages()[ $slug ];
		$error = $this->errors[ $slug ] ?? '';
		?>
		<style>
			/* Hide the wp-admin chrome that the app replaces, before the app loads. */
			#wpwrap {
				overflow-y: auto;
			}
			body.js {
				background: #fff;
			}
			body.js #wpcontent {
				padding-inline-start: 0;
			}
			body.js #wpbody-content {
				padding-bottom: 0;
			}
			body.js #wpbody-content > div:not(.boot-layout-container):not(#screen-meta) {
				display: none;
			}
			body.js #wpfooter {
				display: none;
			}
			.a11y-speak-region {
				inset-inline-start: -1px;
				top: -1px;
			}
			ul#adminmenu a.wp-has-current-submenu::after,
			ul#adminmenu > li.current > a.current::after {
				border-inline-end-color: #fff;
			}
			.media-frame select.attachment-filters:last-of-type {
				width: auto;
				max-width: 100%;
			}
			@media (min-width: 782px) {
				#wpwrap {
					overflow-y: initial;
				}
			}
		</style>
		<div class="wrap hide-if-js">
			<h1 class="wp-heading-inline"><?php echo esc_html( $page['title'] ); ?></h1>
			<?php
			wp_admin_notice(
				esc_html__( 'This screen requires JavaScript. Enable JavaScript in your browser settings to use it.', 'my-plugin' ),
				array(
					'type'               => 'error',
					'additional_classes' => array( 'hide-if-js' ),
				)
			);
			?>
		</div>
		<div id="<?php echo esc_attr( $slug . '-app' ); ?>" class="boot-layout-container">
			<?php
			if ( $error ) {
				wp_admin_notice( esc_html( $error ), array( 'type' => 'error' ) );
			}
			?>
		</div>
		<?php
	}
}
