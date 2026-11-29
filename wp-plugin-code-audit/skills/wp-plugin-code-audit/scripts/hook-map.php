<?php
/**
 * Lists the runtime surface of one plugin on a loaded WordPress site as JSON.
 *
 * Usage, from the site root, with the script kept outside the plugin:
 *   wp eval-file - <plugin-dir-name|absolute-path> < hook-map.php
 *
 * The argument is a directory name under WP_PLUGIN_DIR, a path relative to
 * WP_PLUGIN_DIR (for example my-plugin/my-plugin.php), or an absolute path to
 * the plugin directory or main file. The script keeps only the entries whose
 * callback source file is inside that plugin and prints one JSON document to
 * STDOUT. Errors go to STDERR with exit status 2.
 *
 * Read-only: the script writes no options, meta, posts or transients and
 * schedules no cron events. Its only side effect is the first call to
 * rest_get_server(), which fires rest_api_init when nothing fired it yet.
 * The script reads the 'cron' option directly because _get_cron_array()
 * calls update_option() when the stored array has no version key.
 *
 * WP-CLI runs this code with eval() inside a class method, so the code uses
 * closures only and reads globals through $GLOBALS.
 */

$rti_fail = static function ( $message ) {
	fwrite( STDERR, 'hook-map: ' . $message . "\n" );
	exit( 2 );
};

if ( ! defined( 'ABSPATH' ) || ! defined( 'WP_PLUGIN_DIR' ) || ! function_exists( 'rest_get_server' ) ) {
	$rti_fail( 'WordPress is not loaded. Run: wp eval-file - <plugin> < hook-map.php' );
}

$rti_args   = ( isset( $args ) && is_array( $args ) ) ? array_values( $args ) : array();
$rti_target = isset( $rti_args[0] ) ? (string) $rti_args[0] : '';

if ( '' === $rti_target ) {
	$rti_fail( 'Missing plugin argument. Usage: wp eval-file - <plugin-dir-name|absolute-path> < hook-map.php' );
}

// Returns true when $haystack starts with a non-empty $needle.
$rti_starts = static function ( $haystack, $needle ) {
	$needle = (string) $needle;
	return '' !== $needle && 0 === strpos( (string) $haystack, $needle );
};

$rti_norm = static function ( $path ) {
	return rtrim( wp_normalize_path( (string) $path ), '/' );
};

// Resolve the plugin root: a directory, or one file for a single-file plugin.
$rti_drive_path  = (bool) preg_match( '#^[A-Za-z]:[\\\\/]#', $rti_target );
$rti_is_absolute = ( '/' === $rti_target[0] ) || $rti_drive_path;
$rti_given       = $rti_is_absolute ? $rti_target : WP_PLUGIN_DIR . '/' . $rti_target;
$rti_real        = realpath( $rti_given );

if ( false === $rti_real ) {
	$rti_fail( 'Plugin path not found: ' . $rti_given );
}

$rti_plugins_dir = realpath( WP_PLUGIN_DIR );
$rti_plugins_dir = ( false === $rti_plugins_dir ) ? $rti_norm( WP_PLUGIN_DIR ) : $rti_norm( $rti_plugins_dir );
$rti_single_file = false;

if ( is_file( $rti_real ) ) {
	$rti_parent = $rti_norm( dirname( $rti_real ) );
	if ( $rti_parent === $rti_plugins_dir ) {
		$rti_single_file = true;
		$rti_root        = $rti_norm( $rti_real );
	} else {
		$rti_root = $rti_norm( dirname( $rti_real ) );
	}
} else {
	$rti_root = $rti_norm( $rti_real );
}

$rti_broad = array( $rti_plugins_dir, '' );
foreach ( array( ABSPATH, dirname( WP_PLUGIN_DIR ) ) as $rti_broad_path ) {
	$rti_broad_real = realpath( $rti_broad_path );
	$rti_broad[]    = $rti_norm( $rti_broad_path );
	$rti_broad[]    = ( false === $rti_broad_real ) ? '' : $rti_norm( $rti_broad_real );
}
if ( in_array( $rti_root, $rti_broad, true ) ) {
	$rti_fail( 'Path is not one plugin: ' . $rti_root );
}

// The script must run from outside the audited plugin.
$rti_self = $rti_norm( preg_replace( '/\(\d+\) : eval\(\)\'d code$/', '', __FILE__ ) );
if ( $rti_self === $rti_root || $rti_starts( $rti_self, $rti_root . '/' ) ) {
	$rti_fail( 'The script is inside the audited plugin. Keep it outside and pipe it on STDIN.' );
}

// Returns the normalized path and, when it differs, its normalized real path.
$rti_variants = static function ( $path ) use ( $rti_norm ) {
	$variants = array( $rti_norm( $path ) );
	$real     = realpath( (string) $path );
	if ( false !== $real ) {
		$variants[] = $rti_norm( $real );
	}
	return array_values( array_unique( $variants ) );
};

$rti_abspaths  = $rti_variants( ABSPATH );
$rti_core_dirs = array();
foreach ( $rti_abspaths as $rti_abspath ) {
	$rti_core_dirs[] = $rti_abspath . '/' . ( defined( 'WPINC' ) ? WPINC : 'wp-includes' ) . '/';
	$rti_core_dirs[] = $rti_abspath . '/wp-admin/';
}

$rti_in_plugin = static function ( $file ) use ( $rti_root, $rti_single_file, $rti_variants, $rti_starts ) {
	if ( ! is_string( $file ) || '' === $file ) {
		return false;
	}
	foreach ( $rti_variants( $file ) as $candidate ) {
		$inside = $rti_single_file ? ( $candidate === $rti_root ) : $rti_starts( $candidate, $rti_root . '/' );
		if ( $inside ) {
			return true;
		}
	}
	return false;
};

$rti_is_core = static function ( $file ) use ( $rti_core_dirs, $rti_variants, $rti_starts ) {
	foreach ( $rti_variants( $file ) as $candidate ) {
		foreach ( $rti_core_dirs as $dir ) {
			if ( $rti_starts( $candidate, $dir ) ) {
				return true;
			}
		}
	}
	return false;
};

// Shows plugin files relative to the plugin root and core files relative to ABSPATH.
$rti_display = static function ( $file ) use ( $rti_root, $rti_single_file, $rti_norm, $rti_in_plugin, $rti_starts, $rti_variants, $rti_abspaths ) {
	$file = $rti_norm( $file );
	if ( $rti_in_plugin( $file ) ) {
		$real = realpath( $file );
		$file = ( false !== $real ) ? $rti_norm( $real ) : $file;
		return $rti_single_file ? basename( $file ) : substr( $file, strlen( $rti_root ) + 1 );
	}
	foreach ( $rti_variants( $file ) as $candidate ) {
		foreach ( $rti_abspaths as $abspath ) {
			if ( $rti_starts( $candidate, $abspath . '/' ) ) {
				return substr( $candidate, strlen( $abspath ) + 1 );
			}
		}
	}
	return $file;
};

/*
 * Resolves a callable with Reflection. Returns the callable name, a location
 * ("file:line", "internal" or "unknown") and whether the code is in the plugin.
 * A method counts as plugin code when the method or the object's class is
 * declared in the plugin, so a plugin subclass of a core class is kept.
 */
$rti_resolve = static function ( $callback ) use ( $rti_in_plugin, $rti_display, $rti_starts ) {
	$name       = 'unknown';
	$ref        = null;
	$class_file = null;

	try {
		if ( is_array( $callback ) ) {
			// array( object|class, method )
			if ( 2 === count( $callback ) && isset( $callback[0], $callback[1] ) && is_string( $callback[1] ) && ( is_object( $callback[0] ) || is_string( $callback[0] ) ) ) {
				$class      = is_object( $callback[0] ) ? get_class( $callback[0] ) : $callback[0];
				$method     = $callback[1];
				$name       = $class . ( is_object( $callback[0] ) ? '->' : '::' ) . $method;
				$class_ref  = new ReflectionClass( $class );
				$class_file = $class_ref->getFileName();
				if ( $rti_starts( $method, 'parent::' ) ) {
					$method    = substr( $method, 8 );
					$class_ref = $class_ref->getParentClass();
				}
				if ( $class_ref instanceof ReflectionClass ) {
					if ( $class_ref->hasMethod( $method ) ) {
						$ref = $class_ref->getMethod( $method );
					} elseif ( is_object( $callback[0] ) && $class_ref->hasMethod( '__call' ) ) {
						$ref = $class_ref->getMethod( '__call' );
					} elseif ( ! is_object( $callback[0] ) && $class_ref->hasMethod( '__callStatic' ) ) {
						$ref = $class_ref->getMethod( '__callStatic' );
					}
				}
			}
		} elseif ( $callback instanceof Closure ) {
			$ref   = new ReflectionFunction( $callback );
			$scope = $ref->getClosureScopeClass();
			$name  = ( null !== $scope ) ? '{closure} in ' . $scope->getName() : '{closure}';
		} elseif ( is_string( $callback ) && false !== strpos( $callback, '::' ) ) {
			// 'Class::method'
			$name                   = $callback;
			list( $class, $method ) = explode( '::', $callback, 2 );
			$class_ref              = new ReflectionClass( $class );
			$class_file             = $class_ref->getFileName();
			$ref                    = $class_ref->getMethod( $method );
		} elseif ( is_string( $callback ) ) {
			// Plain function name.
			$name = $callback;
			if ( function_exists( $callback ) ) {
				$ref = new ReflectionFunction( $callback );
			}
		} elseif ( is_object( $callback ) && method_exists( $callback, '__invoke' ) ) {
			$class      = get_class( $callback );
			$name       = $class . '->__invoke';
			$class_ref  = new ReflectionClass( $class );
			$class_file = $class_ref->getFileName();
			$ref        = $class_ref->getMethod( '__invoke' );
		}
	} catch ( Throwable $e ) {
		$ref = null;
	}

	// Anonymous class names hold a NUL byte followed by a path.
	$name = (string) preg_replace( '/\x00.*$/s', '', $name );

	if ( null === $ref ) {
		return array(
			'callable'  => $name,
			'location'  => 'unknown',
			'in_plugin' => $rti_in_plugin( $class_file ),
		);
	}

	$file = $ref->getFileName();
	if ( false === $file ) {
		return array(
			'callable'  => $name,
			'location'  => 'internal',
			'in_plugin' => $rti_in_plugin( $class_file ),
		);
	}

	return array(
		'callable'  => $name,
		'location'  => $rti_display( $file ) . ':' . (int) $ref->getStartLine(),
		'in_plugin' => $rti_in_plugin( $file ) || $rti_in_plugin( $class_file ),
	);
};

$rti_public = static function ( $resolved ) {
	unset( $resolved['in_plugin'] );
	return $resolved;
};

// Returns array( array( priority, callback ), ... ) for one hook name.
$rti_hook_callbacks = static function ( $hook_name ) {
	$hook = isset( $GLOBALS['wp_filter'][ $hook_name ] ) ? $GLOBALS['wp_filter'][ $hook_name ] : null;
	if ( is_object( $hook ) && isset( $hook->callbacks ) && is_array( $hook->callbacks ) ) {
		$by_priority = $hook->callbacks;
	} elseif ( is_array( $hook ) ) {
		$by_priority = $hook;
	} else {
		return array();
	}
	$out = array();
	foreach ( $by_priority as $priority => $items ) {
		if ( ! is_array( $items ) ) {
			continue;
		}
		foreach ( $items as $item ) {
			if ( is_array( $item ) && array_key_exists( 'function', $item ) ) {
				$out[] = array( (int) $priority, $item['function'] );
			}
		}
	}
	return $out;
};

/*
 * Finds the file that called a registration function. It skips core
 * wrappers such as register_post_meta(). Returns 'core' for a core caller,
 * a file path for any other caller, or null when no frame matched.
 */
$rti_trace_caller = static function ( $function ) use ( $rti_is_core ) {
	$frames = debug_backtrace( DEBUG_BACKTRACE_IGNORE_ARGS );
	$count  = count( $frames );
	for ( $i = 0; $i < $count; $i++ ) {
		if ( ! isset( $frames[ $i ]['function'] ) || $function !== $frames[ $i ]['function'] || ! empty( $frames[ $i ]['class'] ) ) {
			continue;
		}
		for ( $j = $i; $j < $count; $j++ ) {
			if ( empty( $frames[ $j ]['file'] ) ) {
				continue;
			}
			if ( ! $rti_is_core( $frames[ $j ]['file'] ) ) {
				return $frames[ $j ]['file'];
			}
			$next = isset( $frames[ $j + 1 ]['function'] ) ? $frames[ $j + 1 ]['function'] : '';
			$is_meta_wrapper = (bool) preg_match( '/^register_\w*meta$/', $next );
			if ( empty( $frames[ $j + 1 ]['class'] ) && $is_meta_wrapper ) {
				continue;
			}
			return 'core';
		}
		return null;
	}
	return null;
};

// Traces settings and meta registered while this script runs (on rest_api_init).
$rti_traced = array(
	'settings' => array(),
	'meta'     => array(),
);

$rti_setting_tracer = static function ( $option_group, $option_name ) use ( &$rti_traced, $rti_trace_caller ) {
	$rti_traced['settings'][ (string) $option_name ] = $rti_trace_caller( 'register_setting' );
};

$rti_meta_tracer = static function ( $meta_args, $defaults, $object_type, $meta_key ) use ( &$rti_traced, $rti_trace_caller ) {
	$subtype = ( is_array( $meta_args ) && ! empty( $meta_args['object_subtype'] ) ) ? (string) $meta_args['object_subtype'] : '';
	$rti_traced['meta'][ (string) $object_type ][ $subtype ][ (string) $meta_key ] = $rti_trace_caller( 'register_meta' );
	return $meta_args;
};

add_action( 'register_setting', $rti_setting_tracer, 10, 2 );
add_filter( 'register_meta_args', $rti_meta_tracer, PHP_INT_MAX, 4 );

ob_start();

$rti_rest_init_before = did_action( 'rest_api_init' ) > 0 || ! empty( $GLOBALS['wp_rest_server'] );
$rti_server           = rest_get_server();
$rti_routes           = $rti_server->get_routes();

remove_action( 'register_setting', $rti_setting_tracer, 10 );
remove_filter( 'register_meta_args', $rti_meta_tracer, PHP_INT_MAX );

// REST endpoints.
$rti_rest = array();
foreach ( (array) $rti_routes as $route => $handlers ) {
	if ( ! is_array( $handlers ) ) {
		continue;
	}
	$options   = method_exists( $rti_server, 'get_route_options' ) ? $rti_server->get_route_options( $route ) : null;
	$namespace = ( is_array( $options ) && isset( $options['namespace'] ) ) ? (string) $options['namespace'] : null;

	foreach ( $handlers as $key => $handler ) {
		if ( ! is_numeric( $key ) || ! is_array( $handler ) ) {
			continue;
		}
		$keep     = false;
		$callback = isset( $handler['callback'] ) ? $rti_resolve( $handler['callback'] ) : array(
			'callable'  => 'none',
			'location'  => 'unknown',
			'in_plugin' => false,
		);
		$keep     = $keep || $callback['in_plugin'];

		$permission_name = ( isset( $handler['permission_callback'] ) && is_string( $handler['permission_callback'] ) ) ? strtolower( ltrim( $handler['permission_callback'], '\\' ) ) : '';
		if ( ! isset( $handler['permission_callback'] ) ) {
			$permission = 'none';
		} elseif ( '__return_true' === $permission_name ) {
			$permission = 'open';
		} else {
			$resolved   = $rti_resolve( $handler['permission_callback'] );
			$keep       = $keep || $resolved['in_plugin'];
			$permission = $rti_public( $resolved );
		}

		$weak_args = array();
		$arg_list  = ( isset( $handler['args'] ) && is_array( $handler['args'] ) ) ? $handler['args'] : array();
		foreach ( $arg_list as $arg_name => $arg ) {
			if ( ! is_array( $arg ) ) {
				continue;
			}
			foreach ( array( 'sanitize_callback', 'validate_callback' ) as $arg_cb ) {
				if ( ! empty( $arg[ $arg_cb ] ) ) {
					$resolved = $rti_resolve( $arg[ $arg_cb ] );
					$keep     = $keep || $resolved['in_plugin'];
				}
			}
			$sanitizes = ! empty( $arg['sanitize_callback'] );
			$validates = ! empty( $arg['validate_callback'] );
			if ( ! $sanitizes || ! $validates ) {
				$weak_args[] = array(
					'name'              => (string) $arg_name,
					'sanitize_callback' => $sanitizes,
					'validate_callback' => $validates,
					'type'              => isset( $arg['type'] ) ? $arg['type'] : null,
					'required'          => ! empty( $arg['required'] ),
				);
			}
		}

		if ( ! $keep ) {
			continue;
		}

		$methods = ( isset( $handler['methods'] ) && is_array( $handler['methods'] ) ) ? array_keys( $handler['methods'] ) : array();

		$rti_rest[] = array(
			'route'                  => (string) $route,
			'namespace'              => $namespace,
			'methods'                => array_values( array_map( 'strval', $methods ) ),
			'callback'               => $rti_public( $callback ),
			'permission_callback'    => $permission,
			'args_missing_callbacks' => $weak_args,
		);
	}
}

// AJAX and admin-post handlers.
$rti_ajax       = array();
$rti_admin_post = array();
$rti_prefixes   = array(
	array( 'wp_ajax_nopriv_', 'ajax', true ),
	array( 'wp_ajax_', 'ajax', false ),
	array( 'admin_post_nopriv_', 'admin_post', true ),
	array( 'admin_post_', 'admin_post', false ),
);
$rti_filters    = ( isset( $GLOBALS['wp_filter'] ) && is_array( $GLOBALS['wp_filter'] ) ) ? $GLOBALS['wp_filter'] : array();

foreach ( array_keys( $rti_filters ) as $hook_name ) {
	$hook_name = (string) $hook_name;
	$match     = null;
	if ( 'admin_post_nopriv' === $hook_name ) {
		$match = array( 'admin_post', true, '' );
	} elseif ( 'admin_post' === $hook_name ) {
		$match = array( 'admin_post', false, '' );
	} else {
		foreach ( $rti_prefixes as $prefix ) {
			if ( $rti_starts( $hook_name, $prefix[0] ) ) {
				$match = array( $prefix[1], $prefix[2], substr( $hook_name, strlen( $prefix[0] ) ) );
				break;
			}
		}
	}
	if ( null === $match ) {
		continue;
	}
	foreach ( $rti_hook_callbacks( $hook_name ) as $entry ) {
		$resolved = $rti_resolve( $entry[1] );
		if ( ! $resolved['in_plugin'] ) {
			continue;
		}
		$row = array(
			'hook'     => $hook_name,
			'action'   => $match[2],
			'nopriv'   => $match[1],
			'priority' => $entry[0],
		) + $rti_public( $resolved );
		if ( 'ajax' === $match[0] ) {
			$rti_ajax[] = $row;
		} else {
			$rti_admin_post[] = $row;
		}
	}
}

// Shortcodes.
$rti_shortcodes = array();
$rti_tags       = ( isset( $GLOBALS['shortcode_tags'] ) && is_array( $GLOBALS['shortcode_tags'] ) ) ? $GLOBALS['shortcode_tags'] : array();
foreach ( $rti_tags as $tag => $callback ) {
	$resolved = $rti_resolve( $callback );
	if ( $resolved['in_plugin'] ) {
		$rti_shortcodes[] = array( 'tag' => (string) $tag ) + $rti_public( $resolved );
	}
}

/*
 * Settings and meta hold no source file. An entry is kept when one of its
 * callbacks is in the plugin ('callback'), when this script traced its
 * registration to the plugin ('registration'), or when it was registered
 * before the script ran and no trace exists ('unattributed'). Entries traced
 * to core or to another file are dropped.
 */
$rti_slug     = $rti_single_file ? basename( $rti_root, '.php' ) : basename( $rti_root );
$rti_slug_lower    = strtolower( $rti_slug );
$rti_slug_head     = (string) strtok( $rti_slug_lower, '-_' );
$rti_slug_prefixes = array( $rti_slug_lower, str_replace( '-', '_', $rti_slug_lower ) );
// A first slug segment of three or more letters also counts, for example "acme_" for acme-plugin.
if ( strlen( $rti_slug_head ) >= 3 ) {
	$rti_slug_prefixes[] = $rti_slug_head . '_';
	$rti_slug_prefixes[] = $rti_slug_head . '-';
}
$rti_slug_prefixes = array_unique( $rti_slug_prefixes );
$rti_name_hit      = static function ( $name ) use ( $rti_slug_prefixes, $rti_starts ) {
	$name = ltrim( strtolower( (string) $name ), '_' );
	foreach ( $rti_slug_prefixes as $prefix ) {
		if ( $rti_starts( $name, $prefix ) ) {
			return true;
		}
	}
	return false;
};

$rti_attribute = static function ( $callbacks_in_plugin, $trace ) use ( $rti_in_plugin ) {
	if ( $callbacks_in_plugin ) {
		return 'callback';
	}
	if ( null === $trace ) {
		return 'unattributed';
	}
	if ( 'core' !== $trace && $rti_in_plugin( $trace ) ) {
		return 'registration';
	}
	return null;
};

$rti_settings = array();
foreach ( (array) get_registered_settings() as $option_name => $setting ) {
	if ( ! is_array( $setting ) ) {
		continue;
	}
	$sanitize    = null;
	$cb_in_plugn = false;
	if ( ! empty( $setting['sanitize_callback'] ) ) {
		$sanitize    = $rti_resolve( $setting['sanitize_callback'] );
		$cb_in_plugn = $sanitize['in_plugin'];
	}
	$trace       = array_key_exists( (string) $option_name, $rti_traced['settings'] ) ? $rti_traced['settings'][ (string) $option_name ] : null;
	$attribution = $rti_attribute( $cb_in_plugn, $trace );
	if ( null === $attribution ) {
		continue;
	}
	$rti_settings[] = array(
		'option'            => (string) $option_name,
		'group'             => isset( $setting['group'] ) ? (string) $setting['group'] : null,
		'sanitize_callback' => null !== $sanitize,
		'sanitize'          => ( null !== $sanitize ) ? $rti_public( $sanitize ) : null,
		'show_in_rest'      => ! empty( $setting['show_in_rest'] ),
		'attribution'       => $attribution,
		'name_matches_slug' => $rti_name_hit( $option_name ),
	);
}

$rti_meta = array();
foreach ( array( 'post', 'term', 'user', 'comment' ) as $object_type ) {
	foreach ( (array) get_registered_meta_keys( $object_type, '' ) as $meta_key => $meta ) {
		if ( ! is_array( $meta ) ) {
			continue;
		}
		$cb_in_plugn = false;
		$auth        = 'none';
		if ( ! empty( $meta['auth_callback'] ) ) {
			$resolved    = $rti_resolve( $meta['auth_callback'] );
			$cb_in_plugn = $resolved['in_plugin'];
			$auth        = $rti_public( $resolved );
		}
		$sanitizes = ! empty( $meta['sanitize_callback'] );
		if ( $sanitizes ) {
			$resolved    = $rti_resolve( $meta['sanitize_callback'] );
			$cb_in_plugn = $cb_in_plugn || $resolved['in_plugin'];
		}
		$trace       = isset( $rti_traced['meta'][ $object_type ][''] ) && array_key_exists( (string) $meta_key, $rti_traced['meta'][ $object_type ][''] ) ? $rti_traced['meta'][ $object_type ][''][ (string) $meta_key ] : null;
		$attribution = $rti_attribute( $cb_in_plugn, $trace );
		if ( null === $attribution ) {
			continue;
		}
		$rti_meta[] = array(
			'object_type'       => $object_type,
			'meta_key'          => (string) $meta_key,
			'show_in_rest'      => ! empty( $meta['show_in_rest'] ),
			'auth_callback'     => $auth,
			'sanitize_callback' => $sanitizes,
			'protected'         => (bool) is_protected_meta( (string) $meta_key, $object_type ),
			'attribution'       => $attribution,
			'name_matches_slug' => $rti_name_hit( $meta_key ),
		);
	}
}

// Cron hooks with a plugin callback. Both stored formats keep the hook name at the same depth.
$rti_cron_events = array();
$rti_cron_option = get_option( 'cron' );
if ( is_array( $rti_cron_option ) ) {
	foreach ( $rti_cron_option as $timestamp => $hooks ) {
		if ( 'version' === $timestamp || ! is_array( $hooks ) ) {
			continue;
		}
		foreach ( $hooks as $hook_name => $events ) {
			$hook_name = (string) $hook_name;
			if ( ! isset( $rti_cron_events[ $hook_name ] ) ) {
				$rti_cron_events[ $hook_name ] = array(
					'next_run'  => (int) $timestamp,
					'events'    => 0,
					'schedules' => array(),
				);
			}
			$rti_cron_events[ $hook_name ]['next_run'] = min( $rti_cron_events[ $hook_name ]['next_run'], (int) $timestamp );
			$list = ( is_array( $events ) && ( array_key_exists( 'schedule', $events ) || array_key_exists( 'args', $events ) ) ) ? array( $events ) : (array) $events;
			foreach ( $list as $event ) {
				++$rti_cron_events[ $hook_name ]['events'];
				$schedule = ( is_array( $event ) && ! empty( $event['schedule'] ) ) ? (string) $event['schedule'] : 'single';
				$rti_cron_events[ $hook_name ]['schedules'][ $schedule ] = true;
			}
		}
	}
}

$rti_cron = array();
foreach ( $rti_cron_events as $hook_name => $info ) {
	$callbacks = array();
	foreach ( $rti_hook_callbacks( $hook_name ) as $entry ) {
		$resolved = $rti_resolve( $entry[1] );
		if ( $resolved['in_plugin'] ) {
			$callbacks[] = array( 'priority' => $entry[0] ) + $rti_public( $resolved );
		}
	}
	if ( array() === $callbacks ) {
		continue;
	}
	$rti_cron[] = array(
		'hook'      => $hook_name,
		'next_run'  => gmdate( 'Y-m-d\TH:i:s\Z', $info['next_run'] ),
		'events'    => $info['events'],
		'schedules' => array_keys( $info['schedules'] ),
		'callbacks' => $callbacks,
	);
}

// XML-RPC: plugin callbacks on the xmlrpc_methods filter. The filter is not applied.
$rti_xmlrpc = array();
foreach ( $rti_hook_callbacks( 'xmlrpc_methods' ) as $entry ) {
	$resolved = $rti_resolve( $entry[1] );
	if ( $resolved['in_plugin'] ) {
		$rti_xmlrpc[] = array( 'priority' => $entry[0] ) + $rti_public( $resolved );
	}
}

$rti_stray = ob_get_clean();
if ( is_string( $rti_stray ) && '' !== $rti_stray ) {
	fwrite( STDERR, 'hook-map: discarded ' . strlen( $rti_stray ) . " bytes of output printed during collection\n" );
}

// Untraced settings and meta can belong to any plugin or to core, so they are listed
// apart, by name only, and left out of the totals. A name that carries the plugin's
// slug is the only hint of ownership.
$rti_split = function ( $entries ) {
	$kept = array();
	$hint = array();
	foreach ( $entries as $entry ) {
		if ( 'unattributed' !== $entry['attribution'] ) {
			$kept[] = $entry;
		} elseif ( ! empty( $entry['name_matches_slug'] ) ) {
			$hint[] = isset( $entry['option'] ) ? $entry['option'] : ( isset( $entry['meta_key'] ) ? $entry['meta_key'] : ( isset( $entry['name'] ) ? $entry['name'] : '' ) );
		}
	}
	return array( $kept, $hint );
};
list( $rti_settings, $rti_settings_hint ) = $rti_split( $rti_settings );
list( $rti_meta, $rti_meta_hint )         = $rti_split( $rti_meta );

$rti_report = array(
	'totals'                     => array(
		'admin_post' => count( $rti_admin_post ),
		'ajax'       => count( $rti_ajax ),
		'cron'       => count( $rti_cron ),
		'meta'       => count( $rti_meta ),
		'rest'       => count( $rti_rest ),
		'settings'   => count( $rti_settings ),
		'shortcodes' => count( $rti_shortcodes ),
		'xmlrpc'     => count( $rti_xmlrpc ),
	),
	'tool'                       => 'hook-map',
	'plugin_path'                => $rti_root,
	'single_file_plugin'         => $rti_single_file,
	'wordpress_version'          => isset( $GLOBALS['wp_version'] ) ? (string) $GLOBALS['wp_version'] : null,
	'rest_api_init_fired_before' => $rti_rest_init_before,
	'admin_post'                 => $rti_admin_post,
	'ajax'                       => $rti_ajax,
	'cron'                       => $rti_cron,
	'meta'                       => $rti_meta,
	'rest'                       => $rti_rest,
	'settings'                   => $rti_settings,
	'shortcodes'                 => $rti_shortcodes,
	'xmlrpc'                     => $rti_xmlrpc,
	'untraced_names_matching_slug' => array(
		'settings' => $rti_settings_hint,
		'meta'     => $rti_meta_hint,
	),
	'blind_spots'                => array(
		'Code loaded only behind is_admin() is not inventoried. WP-CLI does not load the admin, so hooks added inside is_admin() checks or on admin_init and admin_menu are missing, including many register_setting() calls and wp_ajax_* handlers.',
		'Hooks added only during a specific request (inside REST callbacks, on template_redirect, for logged-in users) are not seen.',
		'Settings and meta registered before this script ran carry no source file. They are listed only when a callback resolves inside the plugin; untraced entries whose name carries the plugin slug are listed by name under untraced_names_matching_slug, as a hint, not proof.',
		'Meta registered for one object subtype (for example one post type) is not listed. Only subtype "" is read.',
		'register_meta() sets auth_callback to __return_true or __return_false when none is given, so these values can be core defaults.',
		'Cron lists only hooks that are scheduled now and have a callback from the plugin.',
		'XML-RPC lists callbacks on the xmlrpc_methods filter; the methods they add are not listed because the filter is not applied.',
	),
);

echo json_encode( $rti_report, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE ) . "\n";
