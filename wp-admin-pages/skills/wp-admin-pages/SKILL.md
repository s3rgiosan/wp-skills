---
name: wp-admin-pages
description: >-
  Use when adding or changing a React admin screen in a WordPress plugin that builds with @wordpress/scripts (wp-scripts): a @wordpress/boot page like the core Fonts and Connectors screens, a DataViews list or DataForm settings screen in wp-admin, a "modern admin page", a script-module admin page, or admin pages built with @wordpress/admin-ui, @wordpress/ui and the design system tokens. Also when wp-scripts fails with "Attempted to use WordPress script in a module", a boot page is blank, the DataViews CSS is missing from the page build, snackbars show twice, admin notices never show on the page, the page CSS lands in a style-<entry>.css file, page strings stay untranslated, or stylelint reports plugin-wpds/no-token-fallback-values or no-unknown-ds-tokens.
---

# WordPress admin pages with @wordpress/boot

## Overview

WordPress core builds its newest admin screens (Fonts, Connectors) as boot pages. A boot page is a React app inside the normal wp-admin chrome:

- A classic "prerequisites" script loads the `window.wp.*` globals the app reads, and runs `initSinglePage()` from the `@wordpress/boot` script module.
- Each route has two script modules. The route module exports `route`, whose `title()` becomes the document title. The content module exports `stage`, the component that boot renders.
- The screen uses `Page` from `@wordpress/admin-ui`, DataViews and DataForm from `@wordpress/dataviews`, components from `@wordpress/ui` and `@wordpress/components`, and `--wpds-*` design tokens.

This skill ships two files that a plugin copies in:

- `templates/tools/admin-pages-webpack.js`: a webpack add-on for wp-scripts. It builds each page folder into script modules with `.asset.php` sidecars, and writes `pages.php` with the page settings.
- `templates/includes/class-admin-pages.php`: the PHP that adds the menu entries and boots each page.

With both in place, a plugin adds a page by adding a folder with `page.json`, `route.js` and `content.js`.

## When to use

- A plugin needs a list screen (search, filters, sorting, pagination, row and bulk actions) or a settings screen in wp-admin.
- An existing boot page has a build, loading, styling or translation problem from the symptom list in the description.

Use the Settings API (`add_settings_section()`, `register_setting()` with a PHP form) when the screen is a few plain options with no app behavior. Use the block editor surfaces for post meta on block-editor post types.

## Requirements

- WordPress 7.0 or later: the class calls `wp_set_script_module_translations()` (added in 7.0.0) and loads the `@wordpress/boot` script module from core. When core has no boot module, the page shows "This screen needs WordPress 7.0 or later."
- `@wordpress/scripts` as the build. The add-on was built and tested with wp-scripts 37.3, webpack 5.113, `@wordpress/dataviews` 22.2, `@wordpress/admin-ui` 3.3, `@wordpress/ui` 0.28, `@wordpress/views` 3.3 on WordPress 7.1.5.
- Node.js `^22.22.2 || ^24.15.0 || >=26.0.0`, the range that `@wordpress/scripts` 37.3.0 declares in `engines`. `@wordpress/theme-build-tools` (ESM-only, `>=22.13.0`) adds the design-token fallbacks.

## Set up a plugin

1. Copy the templates into the plugin root:
   - `templates/tools/admin-pages-webpack.js` to `tools/admin-pages-webpack.js`.
   - `templates/includes/class-admin-pages.php` to `includes/class-admin-pages.php`.
   - `templates/webpack.config.js` and `templates/eslint.config.cjs` to the root. Merge them into existing files when the plugin has its own.
2. Replace the placeholders. `MyPlugin` is the PHP namespace, `my-plugin` is the text domain and page slug prefix, `my_plugin` is the PHP option and hook prefix, and `myPlugin` is the JavaScript global prefix. Run `npx wp-scripts format` after the rename, because longer names change the line breaks that Prettier wants. In the main plugin file, add `Requires at least: 7.0` to the plugin header, and call `load_plugin_textdomain( 'my-plugin', false, dirname( plugin_basename( __FILE__ ) ) . '/languages' )` on `init`. The class registers the same `languages/` folder for the page modules, and `load_plugin_textdomain()` loads it for the PHP menu strings.
3. Install every `@wordpress/*` package that the pages import, plus the tools:

   ```bash
   npm install @wordpress/admin-ui @wordpress/api-fetch @wordpress/components @wordpress/core-data @wordpress/data @wordpress/dataviews @wordpress/element @wordpress/i18n @wordpress/icons @wordpress/notices @wordpress/preferences @wordpress/theme @wordpress/ui @wordpress/url @wordpress/views
   npm install --save-dev @wordpress/scripts @wordpress/theme-build-tools
   ```

   The add-on reads each imported package's `package.json` to decide how it loads, so an import of a package that is not installed fails the build with a message that names the package.
4. Boot the class from the main plugin file. The class lives in the `MyPlugin` namespace, so a main file in the global namespace imports it first:

   ```php
   use MyPlugin\Admin_Pages;

   require_once __DIR__ . '/includes/class-admin-pages.php';

   ( new Admin_Pages( __FILE__, 'my-plugin' ) )->register();
   ```

   The class hooks `admin_menu`, so its pages appear in the site admin menu and do not appear in the network admin.
5. Add a page: copy `templates/pages/my-plugin-items/` (a DataViews list) or `templates/pages/my-plugin-settings/` (a DataForm settings screen) to `src/admin-pages/<page-slug>/`, then rename these in the copy:
   - The folder name. It is the menu slug, so start it with the plugin slug.
   - `parent` in the settings `page.json`: the folder name of the parent page (`my-plugin-items` in the template).
   - `dataGlobal` in the items `page.json`, `window.myPluginItems` in the items `content.js` (code and header comment), and the `<prefix>_admin_page_data` filter that fills it.
   - The root CSS class `my-plugin-items` (the `className` of `Page` in the items `content.js`) and its selector in `style.scss`.
   - The edit panel names in the items `content.js` and `style.scss`: `my-plugin-edit-panel`, `my-plugin-edit-panel__header`, `my-plugin-edit-panel__content`, `my-plugin-edit-panel__footer` and the keyframes `my-plugin-edit-panel-slide-in`.
   - The root CSS class `my-plugin-settings` in the settings `content.js` and `style.scss`.
   - The option name `my_plugin_settings` in the settings `content.js` (the `OPTION` constant and the header comment). The settings page also needs the `register_setting()` code from "Settings page" in `references/ui.md`, with the same option name.
   - The text domain `my-plugin` in every `__()` call of `route.js` and `content.js`.
6. Build with `npm run build` (`wp-scripts build`). The add-on builds the pages as modules itself. Restart `wp-scripts start` after adding a page folder.
7. Open `wp-admin/admin.php?page=<page-slug>` and run the checks in "Verify".

## page.json

| Key | Type | Use |
| --- | --- | --- |
| `$schema` | string | Accepted and ignored by the add-on. |
| `title` | string, required | Page title. Translated. |
| `menuTitle` | string | Menu label. Default: `title`. Translated. |
| `submenuTitle` | string | Label of a top-level page's own first submenu entry, when other pages use it as `parent`. Translated. |
| `parent` | string | Parent menu slug, such as `options-general.php`, `tools.php` or another page's folder name. Empty: a top-level menu entry. |
| `capability` | string | Default `manage_options`. |
| `icon` | string | Dashicon class, URL or data URI, for a top-level entry. |
| `position` | number | Menu position. |
| `dataGlobal` | string | Name of the `window` global that receives the PHP data from the `<prefix>_admin_page_data` filter. |
| `preload` | array | REST paths to preload: a path string for GET, or `[ path, method ]` with the method `GET` or `OPTIONS`. WordPress treats any other method as GET, so the add-on rejects it at build time. |

The add-on rejects unknown keys, wrong types and preload methods other than `GET` and `OPTIONS`. It writes the translated keys into `build/admin-pages/pages.php` as `__()` calls, so `wp i18n make-pot` extracts them.

## Rules

Build:

- Import `DataViews`, `DataForm` and `filterSortAndPaginate` from the root `@wordpress/dataviews` entry. On the starter items page, the root entry gives a content module of about 1.1 MB minified and `@wordpress/dataviews/wp` gives about 1.7 MB.
- Import CSS from JavaScript: `import '@wordpress/dataviews/build-style/style.css'` in every content module that renders DataViews or DataForm, and `import './style.scss'` for the page's own styles. Sass `@import` is deprecated, so keep every CSS import in JavaScript.
- Write bare `var(--wpds-…)` tokens in SCSS. The add-on adds the fallbacks at build time from the installed `@wordpress/theme`. Stylelint rejects hand-written fallbacks (`plugin-wpds/no-token-fallback-values`) and tokens that `@wordpress/theme` does not define (`plugin-wpds/no-unknown-ds-tokens`).

Runtime:

- Show messages inside the app. The page's critical CSS hides the direct `div` children of `#wpbody-content` except `.boot-layout-container` and `#screen-meta`, so the `div.notice` markup of `admin_notices` never shows on a boot page. Use a `Notice` from `@wordpress/ui` in the page, or a snackbar.
- Dispatch snackbars with `createSuccessNotice( message, { type: 'snackbar' } )` from `@wordpress/notices`. Boot renders the snackbar list, so the page only dispatches notices.
- Pass PHP data with `dataGlobal` and the `<prefix>_admin_page_data` filter. Use REST and `@wordpress/core-data` for data the page saves.
- When one page needs several menu entries that PHP builds at runtime, such as one per post type, add them with `add_page_screen()` on `admin_menu` after priority 10 (see `references/runtime.md`).
- Use the plugin text domain in every `__()` call. The PHP class registers the plugin's `languages/` folder for the page modules.

UI:

- Wrap each stage in `Page` from `@wordpress/admin-ui` with `title`, a one-line `subTitle`, and the primary action in `actions` as a `Button variant="primary" size="compact"`. Leave `hasPadding` off on DataViews pages and set it on other pages. Each admin submenu entry is its own page, so the admin submenu does the navigation between pages.
- Turn on `@wordpress/use-recommended-components` (in `templates/eslint.config.cjs`). It flags the `@wordpress/components` that have a `@wordpress/ui` replacement.
- A multi-value field whose values come from a list (taxonomy terms, tags, status flags) uses a `SearchableChipSelectControl` dropdown from `@wordpress/ui` as its `Edit` control. The dropdown has an "Add" entry when the user may create values, and none for a fixed set. `FormTokenField`, the default control of `type: 'array'`, is for free text with no list. See "Custom field controls" in `references/ui.md`.
- Save each list's view per user with `useView` from `@wordpress/views`, which stores it in the core user preferences. Keep `page` and `search` in `queryParams`, and keep a filter that a link sets out of the saved view. See "Saved view" in `references/ui.md`.
- A list fed by REST or abilities follows "Server data" in `references/ui.md`. Every request has an error path and resets its busy state, as "Errors and busy state" there describes.
- Create in a centered `Modal`. Edit in a side panel: a `Modal` docked to the right, with its header hidden and a `contentLabel`.
- Pass an `EmptyState` to DataViews `empty`, with other text when a search or filter is active, and the Add button only when none is.

## Verify

- `npm run build` ends with `admin-pages (webpack …) compiled`, and `build/admin-pages/<slug>/` holds `route.js`, `content.js`, `content.css`, `content-rtl.css` and two `.asset.php` files. `content.css` of a page that imports the DataViews CSS is about 90 KB or more.
- The page loads with no console errors, the tab title is the route title, and the menu shows each entry once.
- One action shows one snackbar.
- Hide a column of a list and reload: the column stays hidden. Paging and search still work.
- `npx wp-scripts lint-js` and `npx wp-scripts lint-style "src/**/*.scss"` pass.
- With translations: `wp i18n make-pot . languages/my-plugin.pot --exclude=src,tools`, then translate, `wp i18n make-json languages --no-purge` and `wp i18n make-mo languages`. The page strings show in the user's language.

## References

- `references/build.md`: how the add-on resolves imports, the files it writes, the webpack settings it needs and why, CSS, tokens and lint.
- `references/runtime.md`: what the PHP class does on each request, hooks, data, preloading, menus, translations and errors.
- `references/ui.md`: page layout, component choice, the list page (DataViews, saved view, custom field controls, server data, errors and busy state, actions, Add modal, Edit panel, empty state) and the settings page (DataForm with core-data).
