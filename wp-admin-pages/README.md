# wp-admin-pages

Part of [wp-skills](../README.md) — Claude Code skills for WordPress developers (including the React surfaces of the WP ecosystem).

A Claude Code skill that builds modern wp-admin screens the way WordPress 7 builds its own new screens (Fonts, Connectors): `@wordpress/boot` script-module pages with DataViews and DataForm, `Page` from `@wordpress/admin-ui`, `@wordpress/ui` components and `--wpds-*` design tokens, in a plugin whose build is `@wordpress/scripts` (wp-scripts).

The skill ships a webpack add-on for wp-scripts and a PHP class. Together they let a plugin add a page by adding a folder:

```
src/admin-pages/my-plugin-items/
├── page.json    ← title, menu entry, capability, PHP data, REST preloads
├── route.js     ← route title
├── content.js   ← the page component
└── style.scss
```

- **Webpack add-on** (`tools/admin-pages-webpack.js`): builds each page into script modules. Each import loads the way its package declares: a script module stays an ES import, a classic WordPress script reads its `window.wp` global, anything else is bundled. It writes `.asset.php` files with the classic script handles, the script module IDs and a version hashed from the JS and CSS, keeps each page's CSS in one file, keeps the DataViews CSS that tree shaking would drop, adds design-token fallbacks, and writes `pages.php` with translatable menu strings.
- **PHP class** (`includes/class-admin-pages.php`): adds the menu entries without the automatic duplicate submenu entry, loads the classic scripts and styles the page needs, registers the route and content modules with their translations, preloads REST responses, passes PHP data to the page, boots it with `initSinglePage()`, and shows a clear message in the page when it cannot load.
- **Starter pages**: a DataViews list page (search, filter, sort, a view saved per user, bulk delete, an Add modal, an Edit side panel, an empty state, snackbars) and a DataForm settings page that saves an option through `/wp/v2/settings`.

---

## Installation

### Via Claude Code plugin marketplace (recommended)

```
/plugin marketplace add s3rgiosan/wp-skills
/plugin install wp-admin-pages@s3rgiosan-wp-skills
```

Or wire `wp-admin-pages@s3rgiosan-wp-skills` into `settings.json` under `enabledPlugins` (see the [root README](../README.md#install-via-claude-code-plugin-marketplace-recommended) for the full snippet).

### Via shell script (fallback)

```bash
git clone https://github.com/s3rgiosan/wp-skills.git
cd wp-skills/wp-admin-pages

# Default → ~/.claude
bash install.sh

# Custom Claude config dir (override via env var)
CLAUDE_CONFIG_DIR=~/.some-other-dir bash install.sh
```

Uninstall:

```bash
bash uninstall.sh                              # → ~/.claude
CLAUDE_CONFIG_DIR=~/.some-other-dir bash uninstall.sh # → custom dir
```

---

## Usage

Open a Claude Code session in the plugin and ask naturally:

```
"Add a DataViews admin page that lists this plugin's items."
"Add a settings screen to this plugin with the WordPress design system."
"Move this plugin's options page to a boot page."
"wp-scripts fails with 'Attempted to use WordPress script in a module'."
```

---

## Requirements

- [Claude Code](https://claude.ai/code).
- WordPress 7.0 or later in the target site.
- A plugin built with `@wordpress/scripts`. Tested with wp-scripts 37.3, webpack 5.113, `@wordpress/dataviews` 22.2, `@wordpress/admin-ui` 3.3, `@wordpress/ui` 0.28 and `@wordpress/views` 3.3 on WordPress 7.1.5.
- Node.js 22.13 or later, for the design-token fallbacks from `@wordpress/theme-build-tools`.

---

## Files

```
skills/wp-admin-pages/
├── SKILL.md                          ← setup, page.json, rules, checks
├── references/
│   ├── build.md                      ← how the add-on resolves imports, output files, webpack settings, CSS, tokens, lint
│   ├── runtime.md                    ← what the PHP class does, hooks, data, preloading, menus, translations, load errors
│   └── ui.md                         ← Page, component choice, list page, custom field controls, server data, Add modal, Edit panel, empty state, settings page
└── templates/
    ├── tools/admin-pages-webpack.js  ← webpack add-on
    ├── includes/class-admin-pages.php ← menu entries and page boot
    ├── webpack.config.js             ← wp-scripts config plus the pages build
    ├── eslint.config.cjs             ← wp-scripts lint plus recommended components
    └── pages/
        ├── my-plugin-items/          ← DataViews list page
        └── my-plugin-settings/       ← DataForm settings page
```

---

## License

[GPL-2.0-or-later](../LICENSE)
