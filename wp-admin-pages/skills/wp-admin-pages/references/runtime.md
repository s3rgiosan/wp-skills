# Runtime: the PHP class

`includes/class-admin-pages.php` holds `Admin_Pages` in the `MyPlugin` namespace. It reads `build/admin-pages/pages.php` and boots each page with `@wordpress/boot`.

```php
use MyPlugin\Admin_Pages;

require_once __DIR__ . '/includes/class-admin-pages.php';

( new Admin_Pages( __FILE__, 'my-plugin' ) )->register();
// Optional third argument: the pages build folder, default 'build/admin-pages'.
```

A main plugin file in the global namespace imports the class with `use`, as above. A namespaced main file uses the class name directly.

`register()` hooks `admin_menu` and `admin_enqueue_scripts`. Pages appear in the site admin menu and do not appear in the network admin.

## Menu

- Top-level pages (no `parent`) are added first with `add_menu_page()`, then child pages with `add_submenu_page()`.
- WordPress adds an automatic first submenu entry that copies the top-level title, unless the first submenu entry uses the parent's own slug (`add_submenu_page()` in `wp-admin/includes/plugin.php`). When a top-level page has children, the class adds that first entry itself, with the parent's slug, the label from `submenuTitle`, and no callback (a callback there would render the page twice, because both entries share one hook name).
- The class keeps each hook suffix that `add_menu_page()` and `add_submenu_page()` return, and loads assets only on those screens.

### One page, several menu entries

When the entries of one page come from PHP at runtime (for example one list entry per post type), add them with `add_page_screen( $slug, $menu_slug, $menu_title, $position )` on `admin_menu` after priority 10:

```php
$admin_pages = new Admin_Pages( __FILE__, 'my-plugin' );
$admin_pages->register();

add_action(
	'admin_menu',
	function () use ( $admin_pages ) {
		$types    = array(
			'archived' => __( 'Archived items', 'my-plugin' ),
			'drafts'   => __( 'Draft items', 'my-plugin' ),
		);
		$position = 1;
		foreach ( $types as $type => $label ) {
			$admin_pages->add_page_screen( 'my-plugin-items', 'my-plugin-items-' . $type, $label, $position++ );
		}
	},
	11
);
```

- Each entry renders the same page. The page tells the entries apart by the `page` query argument, usually through the `<prefix>_admin_page_data` filter, which reads it and passes the current type to the app.
- The method adds the page's own first submenu entry when it is missing, so WordPress does not add its copy of the top-level entry.
- `$position` counts from 0 within the parent's submenu, so position 1 puts an entry right after the page's own entry and before child pages from `page.json`.
- It returns the hook suffix, or `false` when the page does not exist or the user lacks the page's capability.

## Assets on a page's screen

For the page with slug `<slug>` and text domain `<td>`:

| Item | Handle or ID |
| --- | --- |
| Route module | `<td>/admin-pages/<slug>/route` |
| Content module | `<td>/admin-pages/<slug>/content` |
| Loader module (`loader.js`) | `<td>/admin-pages/<slug>` |
| Prerequisites script and style | `<slug>-prerequisites` |
| Page CSS (`content.css`, RTL replace) | `<slug>` |
| Mount element | `<slug>-app` |

Steps:

1. Read `wp-includes/js/dist/script-modules/boot/index.min.asset.php`. When it is missing, stop and show "This screen needs WordPress 7.0 or later."
2. Register the route and content modules with their `module_dependencies` and `version`, and call `wp_set_script_module_translations()` for each with the text domain and the plugin's `languages/` folder.
3. Filter the routes (`<prefix>_admin_page_routes`).
4. Merge the classic `dependencies` of boot, the route and the content. When a handle is not registered, stop and show "This screen cannot load. WordPress does not register these scripts: …". A missing dependency would otherwise stop WordPress from printing the prerequisites script, and the page would stay blank.
5. Preload REST responses (below).
6. Register the prerequisites script with no `src` and the merged dependencies, in the footer. Add the `dataGlobal` data as an inline script `before`, and the boot call as an inline script `after`.
7. Register the prerequisites style with the merged dependencies that are registered styles (`wp-components`, `wp-theme` and others), and enqueue the page CSS after it.
8. Register the loader module with `@wordpress/boot` and each route module as static dependencies, and each content module as a dynamic dependency, then enqueue it and the prerequisites script.

The boot call waits for `DOMContentLoaded`, so every classic script that the boot module reads from `window.wp` has run before the module evaluates:

```js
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
```

## Render

The menu callback prints:

- Critical CSS that resets the wp-admin padding, hides the footer, and, when JavaScript runs, hides the direct `div` children of `#wpbody-content` except `.boot-layout-container` and `#screen-meta` (`body.js #wpbody-content > div:not(.boot-layout-container):not(#screen-meta)`). Because of this rule, the `div.notice` markup of `admin_notices` and any other `div` printed in `#wpbody-content` does not show on a boot page.
- A `.wrap.hide-if-js` block with the page title and a "This screen requires JavaScript" notice.
- `<div id="<slug>-app" class="boot-layout-container">`, where boot mounts the app. Load errors from the steps above print inside this element, so they stay visible.

## Hooks

The prefix is the text domain with `-` replaced by `_` (`my-plugin` gives `my_plugin`).

| Filter | Arguments | Use |
| --- | --- | --- |
| `<prefix>_admin_page_data` | `array $data, string $slug` | Data for the page's `dataGlobal`. Encoded with `wp_json_encode( $data, JSON_HEX_TAG \| JSON_UNESCAPED_SLASHES )`. |
| `<prefix>_admin_page_preload_paths` | `array $paths, string $slug` | REST paths to preload. |
| `<prefix>_admin_page_routes` | `array $routes, string $slug` | Routes: `path`, `content_module`, `route_module` (IDs of registered script modules). |
| `<prefix>_admin_page_submenu_title` | `string $title, string $slug` | Label of a top-level page's own first submenu entry, when the label comes from PHP at runtime. |

```php
add_filter(
	'my_plugin_admin_page_data',
	function ( $data, $slug ) {
		if ( 'my-plugin-items' !== $slug ) {
			return $data;
		}
		return array(
			'items' => array(
				array(
					'id'     => 101,
					'title'  => 'Example item',
					'status' => 'draft',
					'date'   => '2026-05-29',
				),
			),
		);
	},
	10,
	2
);
```

The page reads `window.myPluginItems`. The data is printed in the page HTML, so it must hold only what the current user may see.

## Preloading

The class preloads, through `rest_preload_api_request()` and `wp.apiFetch.createPreloadingMiddleware()` on `wp-api-fetch`:

- The site fields that `@wordpress/core-data` requests in WordPress 7.1.5, in its order. A preload is used only when the path matches the request exactly.
- `[ '/wp/v2/settings', 'OPTIONS' ]`.
- The page's `preload` list from `page.json`, then the `<prefix>_admin_page_preload_paths` filter.

`rest_preload_api_request()` accepts a path string (GET) or `[ path, method ]` with the method `GET` or `OPTIONS`. It treats any other method as GET (`wp-includes/rest-api.php`), and the add-on rejects such a `page.json` at build time.

The site fields list can go stale. The npm `@wordpress/core-data` in the demo's `node_modules` already lists `generate_animated_image_subsizes` in the `_fields` of its site entity (`src/entities.ts`, line 49). When a core release adopts a list like that, the request no longer matches the class's path, the preload is unused, and the page fetches the fields on load. Compare the class's path with the `_fields` list in the `page-wp-admin.php` of the running core (for example `wp-includes/build/pages/font-library/page-wp-admin.php`), and copy that list into `preload()`.

With `"preload": [ "/wp/v2/settings" ]`, a settings page that reads the core-data site entity makes no REST request on load.

## Translations

`wp_set_script_module_translations( $id, $domain, $path )` (added in WordPress 7.0.0) sets the text domain and folder for a script module. WordPress prints the translations of every enqueued module and its dependencies, static and dynamic, at `admin_print_footer_scripts` priority 11, before the modules run. It looks for `<domain>-<locale>-<md5>.json`, where `<md5>` is the MD5 of the module file's path relative to the plugin folder, with `.min.js` read as `.js` (for example `md5( 'build/admin-pages/my-plugin-items/content.js' )`), first in the given folder and then in `wp-content/languages/plugins/`.

Workflow:

```bash
wp i18n make-pot . languages/my-plugin.pot --exclude=src,tools
# translate languages/my-plugin-<locale>.po
wp i18n make-json languages --no-purge
wp i18n make-mo languages
```

- `make-pot` reads the strings from the built `build/admin-pages/*/*.js` files and from `pages.php`. Excluding `src` keeps the references on the built files, which are the paths `make-json` hashes.
- The PHP menu strings in `pages.php` load through the plugin's normal text domain loading. For a translation file in the plugin's own `languages/` folder, call `load_plugin_textdomain()` on `init` (see "Set up a plugin" in `SKILL.md`).
- Every `__()` in the pages passes the plugin text domain. Strings inside bundled packages (DataViews, `@wordpress/ui`, `@wordpress/admin-ui`) use the `default` domain. They show translated when the `default` locale data that core prints for its own scripts on the page holds the same string.

## Load errors

| Message in the page | Cause |
| --- | --- |
| This screen needs WordPress 7.0 or later. | No boot module in core. |
| No message: the menu has no entry for the page. | `build/admin-pages/pages.php` is missing or not readable, for example before the first build. The class reads no pages, so it adds no menu entry and has no screen to show a message on. Run the build. |
| This screen cannot load: its build files are missing. | No `route.asset.php` or `content.asset.php`: run the build. |
| This screen cannot load. WordPress does not register these scripts: … | A page imports a classic package that this WordPress version does not register. Remove the import or require a newer WordPress. |
