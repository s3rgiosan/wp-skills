# Build: the webpack add-on

`tools/admin-pages-webpack.js` exports `withAdminPages( defaultConfig, options )`. It takes the wp-scripts webpack config and returns an array of configs: the wp-scripts configs that have entries, plus one `admin-pages` config.

```js
const defaultConfig = require( '@wordpress/scripts/config/webpack.config' );
const { withAdminPages } = require( './tools/admin-pages-webpack' );

module.exports = withAdminPages( defaultConfig, {
	source: 'src/admin-pages', // default
	textDomain: 'my-plugin', // default: "name" in package.json
	// output: default <wp-scripts output path>/admin-pages
} );
```

## Page folder

```
src/admin-pages/<page-slug>/
├── page.json    ← menu and page settings (see SKILL.md)
├── route.js     ← exports `route` ({ title() } and other route hooks)
├── content.js   ← exports `stage` (the component boot renders)
└── style.scss   ← imported from content.js
```

`route` and `content` may also be `.jsx`, `.ts` or `.tsx`. A folder without `page.json` is not a page. A page folder without `route.*` or `content.*` fails the build.

## Output

```
build/admin-pages/
├── pages.php                       ← page settings from every page.json
├── loader.js                       ← empty module; each page's dependency graph hangs from it
└── <page-slug>/
    ├── route.js, route.asset.php
    ├── content.js, content.asset.php
    ├── content.css, content-rtl.css
```

`<entry>.asset.php`:

```php
<?php return array(
	'dependencies' => array( 'react', 'react-jsx-runtime', 'wp-components', 'wp-data', 'wp-i18n' /* … */ ),
	'module_dependencies' => array(
		array( 'id' => '@wordpress/a11y', 'import' => 'static' ),
	),
	'version' => 'a1b2c3d4e5f6a7b8c9d0',
);
```

- `dependencies`: classic script handles. The PHP class loads them before boot runs.
- `module_dependencies`: script module IDs, for `wp_register_script_module()`.
- `version`: a hash of the entry's JS and CSS, so a style-only change also gets a new version.

`pages.php` returns the settings by page slug. `title`, `menuTitle` and `submenuTitle` become `__( '…', '<text domain>' )` calls, so `wp i18n make-pot` extracts them and PHP translates them at runtime. Strings are written as single-quoted PHP strings with `\` and `'` escaped.

## How imports resolve

The wp-scripts dependency extraction plugin, in a module build, throws `Attempted to use WordPress script in a module: <request>` for `react` and every classic `@wordpress/*` script, and its module `.asset.php` lists module dependencies only. A boot page needs classic scripts and script modules in one graph, so the add-on does its own externals.

For each import, the add-on reads the imported package's own `package.json`, from the importing file's folder upward:

| `package.json` | Result | Listed in |
| --- | --- | --- |
| `wpScriptModuleExports` covers the import path | stays an ES `import` of the script module | `module_dependencies` |
| `wpScript: true`, package root import | `window.wp.<camelCase name>`, handle `wp-<name>` | `dependencies` |
| neither | bundled | none |

`react`, `react-dom` (and `react-dom/client`), `react/jsx-runtime` (and `react/jsx-dev-runtime`) map to the core vendor handles `react`, `react-dom` and `react-jsx-runtime` and their globals `React`, `ReactDOM` and `ReactJSXRuntime`.

`wpScriptModuleExports` is checked first: `@wordpress/a11y` declares both fields and loads as a module. With the package versions that the add-on was tested with, these declare `wpScript: true` and load as classic scripts: `@wordpress/components`, `core-data`, `data`, `editor`, `element`, `i18n`, `notices`, `preferences`, `theme`. These declare neither field (`@wordpress/ui` declares `wpScript: false`) and are bundled: `@wordpress/admin-ui`, `dataviews`, `icons`, `ui`, `views`.

A package that is not installed has no `package.json` to read, so the build fails with `"<request>" is imported from <folder>, but <package> is not installed`. Install every `@wordpress/*` package that the pages import directly, even when another package already pulls it in.

## Webpack settings and why

The pages config starts from the wp-scripts classic-script config (loaders, Sass, PostCSS, Babel, Terser) and changes:

- Module output: `experiments.outputModule`, `output.module`, `output.library.type: 'module'`, `output.chunkFormat: 'module'`.
- `module.parser.javascript.dynamicImportMode: 'eager'`, `optimization.splitChunks: false` and `optimization.runtimeChunk: false`: one JS file per entry, and every external import is static.
- With `splitChunks` on, the wp-scripts `style` cache group moves any imported file named `style.css` or `style.scss` into a `style-<entry>.css` file. With it off, all of the page's CSS stays in `content.css`, the file the PHP class loads.
- A rule `{ test: /\.(sc|sa|c)ss$/, sideEffects: true }`. `@wordpress/dataviews` declares `"sideEffects": false`, so without the rule webpack drops `import '@wordpress/dataviews/build-style/style.css'`. Symptom: `content.css` is about 2 KB instead of about 95 KB. The page still shows DataViews styles in that case, because core's `wp-editor` stylesheet (`wp-editor` is in the boot module's `dependencies`) carries the DataViews CSS of core's own DataViews version. The page's import keeps the CSS in step with the DataViews version it bundles.
- Plugins: keeps `DefinePlugin`, `MiniCssExtractPlugin`, `RtlCssPlugin` and `BundleAnalyzerPlugin`, and adds the add-on. It drops the dependency extraction, block.json copy, PHP file paths, blocks manifest and fast refresh plugins, which serve classic scripts and blocks.
- `output.clean: true` on `build/admin-pages/` only. The add-on gives the other wp-scripts configs an `output.clean.keep` for `admin-pages/`, so the two compilers do not delete each other's output.
- wp-scripts configs with no entries (no `src/index.js` and no `block.json`) are left out. Their old files in `build/` stay until a build cleans them.

## Design tokens

- Write bare `var(--wpds-…)` in SCSS.
- `@wordpress/theme-build-tools/postcss-plugins/postcss-ds-token-fallbacks` (default export) adds each token's fallback from the installed `@wordpress/theme`. The add-on inserts it into the wp-scripts PostCSS plugin list when the package is installed. A project with its own `postcss.config.js` adds the plugin in that file, because wp-scripts then uses the project's config.
- `@wordpress/theme-build-tools` is ESM-only and declares Node.js `>=22.13.0` in `engines`. The add-on loads it with `require()`, which needs a Node.js version that can `require()` ES modules.
- wp-scripts' stylelint config enables `plugin-wpds/no-token-fallback-values`, `plugin-wpds/no-unknown-ds-tokens` and `plugin-wpds/no-setting-wpds-custom-properties`.

Token names come from `node_modules/@wordpress/theme/prebuilt/css/design-tokens.css`. Common ones: `--wpds-dimension-padding-{xs,sm,md,lg,xl,2xl,3xl}`, `--wpds-dimension-gap-*`, `--wpds-border-radius-*`, `--wpds-dimension-surface-width-{xs…2xl}`, `--wpds-motion-duration-*`, `--wpds-motion-easing-*`, `--wpds-color-background-surface-*`, `--wpds-color-stroke-surface-*`.

## Lint

`templates/eslint.config.cjs` extends the wp-scripts flat config and turns on:

- `@wordpress/use-recommended-components` (`@wordpress/eslint-plugin` 29): flags `@wordpress/components` that have a `@wordpress/ui` replacement and `@wordpress/ui` components that are not yet recommended.
- `@wordpress/i18n-text-domain` with the plugin text domain.

Run `npx wp-scripts lint-js` and `npx wp-scripts lint-style "src/**/*.scss"`.

## Bundle size

On the starter pages, the items content module (DataViews) is about 1.1 MB minified and the settings content module (DataForm only) is about 0.7 MB, because DataViews, `@wordpress/ui` and `@wordpress/admin-ui` are bundled into each page. webpack prints asset size warnings for them. Each page bundles its own copy.
