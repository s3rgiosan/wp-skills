# Changelog

All notable changes to wp-skills will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.35.2] - 2026-12-31

### Fixed

- **wp-design-to-block-theme 1.8.2:** the parity check measures the content column inside a wrapper with `max-width: 100%`, such as a Group that places a row with its padding. It reported the wrapper as a column with the wrong offset and width. Capture the pages again to get the inner column. ([#66](https://github.com/s3rgiosan/wp-skills/pull/66))

## [1.35.1] - 2026-12-26

### Fixed

- **wp-design-to-block-theme 1.8.1:** `capture.mjs` waits for images and for requests started by scrolling before the screenshot, including lazy images clipped by a carousel. It reports an image that did not load as `image not loaded`, and leaves out image requests that the browser aborted. ([#65](https://github.com/s3rgiosan/wp-skills/pull/65))

## [1.35.0] - 2026-12-22

### Added

- **wp-design-to-block-theme 1.8.0:** `capture.mjs --mask <selectors>` paints a solid box over live content such as calendars, random products, feeds and embeds, and leaves its headings and form controls out of the section data. `--hide <selectors>` hides overlays that come and go by timing, such as cookie banners. `compare.mjs` warns when the two captures used different lists, and in `--editor` mode when the front end was masked. ([#64](https://github.com/s3rgiosan/wp-skills/pull/64))
- **wp-design-to-block-theme 1.8.0:** `compare.mjs --ignore-request` and `--ignore-console` count third-party requests that the test network blocks on purpose without failing the network check. `--table` writes the result as one tab-separated line per route and breakpoint. ([#64](https://github.com/s3rgiosan/wp-skills/pull/64))
- **wp-design-to-block-theme 1.8.0:** An editor URL in a routes file that starts with `~/` is relative to the dashboard URL (`capture-editor.mjs --admin-url`, default `/wp-admin/`), and the editor URLs, canvas document, failed requests and console errors in the output show the dashboard URL as `~/`. ([#64](https://github.com/s3rgiosan/wp-skills/pull/64))

### Fixed

- **wp-design-to-block-theme 1.8.0:** `compare.mjs` network lines show URLs without their query string, sorted and counted once, so two runs on the same pages give the same output. ([#64](https://github.com/s3rgiosan/wp-skills/pull/64))
- **wp-design-to-block-theme 1.8.0:** `capture-editor.mjs` fails a route at once when its editor URL opens the login page. ([#64](https://github.com/s3rgiosan/wp-skills/pull/64))
- **wp-design-to-block-theme 1.8.0:** "Failed to load resource" console lines in `capture.mjs` name the resource. ([#64](https://github.com/s3rgiosan/wp-skills/pull/64))

## [1.34.1] - 2026-12-18

### Fixed

- **wp-design-to-block-theme 1.7.1:** `capture-editor.mjs` reports a route that opens in the classic editor once and leaves it out of the capture, and `compare.mjs --editor` shows it as NOT RUN. ([#63](https://github.com/s3rgiosan/wp-skills/pull/63))
- **wp-design-to-block-theme 1.7.1:** The `compare.mjs` pixel check compares the average colour of each 100px strip, so a light background change over a large area fails it. ([#63](https://github.com/s3rgiosan/wp-skills/pull/63))
- **wp-design-to-block-theme 1.7.1:** `capture.mjs` keeps capturing when one route fails to load, marks the failure in `capture.json` and exits `1`. `compare.mjs` shows the route as NOT RUN with the load error. ([#63](https://github.com/s3rgiosan/wp-skills/pull/63))
- **wp-design-to-block-theme 1.7.1:** The heading outline leaves out headings with visibility hidden, and headings in a fixed element hidden by opacity or a position outside the viewport width, such as a closed mini-cart drawer. ([#63](https://github.com/s3rgiosan/wp-skills/pull/63))

## [1.34.0] - 2026-12-18

### Added

- **wp-migration-playbook 1.1.0:** Sideload guidance for the uploads folder: each sideload gets a parent post or a `post_date`, and the dry run checks the planned file count per folder against the host limit. ([#62](https://github.com/s3rgiosan/wp-skills/pull/62))
- **wp-migration-playbook 1.1.0:** Size-variant and transform URLs of one image are normalized to the original and sideloaded once. ([#62](https://github.com/s3rgiosan/wp-skills/pull/62))
- **wp-migration-playbook 1.1.0:** Pre-flight queries list image hosts from every context, including postmeta, and find CDN URLs outside `<img src>`, size variants, postmeta keys with CDN URLs, and the destination folder per parent post date. ([#62](https://github.com/s3rgiosan/wp-skills/pull/62))

## [1.33.0] - 2026-12-18

### Added

- **wp-design-to-block-theme 1.7.0:** Template guidance for design pages that leave out the site header or footer: one such page gets `page-<slug>.html`, and pages that share that chrome get one selectable template registered in `theme.json` `customTemplates`. Props [@7strel](https://github.com/7strel) for the idea in [#42](https://github.com/s3rgiosan/wp-skills/pull/42). ([#61](https://github.com/s3rgiosan/wp-skills/pull/61))

## [1.32.0] - 2026-12-18

### Changed

- **wp-pr-review 1.8.0:** Step 9 asks the post question with AskUserQuestion, with a self-contained question and one option for the event the verdict sets plus **Don't post**. ([#60](https://github.com/s3rgiosan/wp-skills/pull/60))
- **wp-pr-review 1.8.0:** A new `post_question: caller` setting lets a calling skill ask the post question in its own dialog. When the verdict changes, the question returns with the new verdict and event. ([#60](https://github.com/s3rgiosan/wp-skills/pull/60))

## [1.31.0] - 2026-12-15

### Added

- **wp-pr-review 1.7.0:** The review doc has a "Dismissed findings" section. Each row records the defect, the code, the reason and the date, and rows carry over across rounds. ([#59](https://github.com/s3rgiosan/wp-skills/pull/59))
- **wp-pr-review 1.7.0:** Later rounds drop a candidate that repeats a dismissed finding, unless new commits add a way to reach it, widen its impact or raise its severity. ([#59](https://github.com/s3rgiosan/wp-skills/pull/59))

### Changed

- **wp-pr-review 1.7.0:** Step 9 accepts findings to dismiss and rows to restore. The verdict and event are recomputed, and the post question is asked again. ([#59](https://github.com/s3rgiosan/wp-skills/pull/59))
- **wp-pr-review 1.7.0:** The verifier checks comments, thread replies and previous findings against the dismissed rows. Same-day review docs get a `-2` suffix. ([#59](https://github.com/s3rgiosan/wp-skills/pull/59))

## [1.30.0] - 2026-12-07

### Added

- **wp-user-guide 1.4.0:** The generated plugin adds a `User Guide` link under the site name in the front-end admin bar, visible only to users with the guide capability. On multisite, only site members and super admins see it. ([#57](https://github.com/s3rgiosan/wp-skills/pull/57))

### Changed

- **wp-user-guide 1.4.0:** The README, `outputs.md`, the script docstring and the generated class docblock list the admin bar link. ([#57](https://github.com/s3rgiosan/wp-skills/pull/57))

## [1.29.0] - 2026-12-07

### Changed

- **wp-pr-review 1.6.0:** A review with any Blocker, Major or Minor finding posts as Request changes. A review with only Nits posts as Approve with the Nits attached. Minor now gives a Changes requested verdict. ([#58](https://github.com/s3rgiosan/wp-skills/pull/58))
- **wp-pr-review 1.6.0:** GitLab reviews go out as draft notes in one `bulk_publish`. The skill stops when the user has pending drafts on the merge request, deletes the run's drafts on failure, and posts an approved note when GitLab does not set the reviewer state. ([#58](https://github.com/s3rgiosan/wp-skills/pull/58))
- **wp-pr-review 1.6.0:** The final reply lists Minor comments together with Blocker and Major comments. ([#58](https://github.com/s3rgiosan/wp-skills/pull/58))

## [1.28.0] - 2026-12-05

### Added

- **wp-admin-pages 1.1.0:** List pages save each user's view with `useView` from `@wordpress/views`, so the view follows the user across browsers with no PHP. Locked filters use `activeViewOverrides`. ([#56](https://github.com/s3rgiosan/wp-skills/pull/56))

### Changed

- **wp-admin-pages 1.1.0:** The DataViews items template uses `useView`, and the install command and tested versions include `@wordpress/preferences` and `@wordpress/views`. ([#56](https://github.com/s3rgiosan/wp-skills/pull/56))
- **wp-admin-pages 1.1.0:** Component guidance recommends `ComboboxControl` for one value from a long searchable list and lists `SearchableSelectControl` as use with caution. ([#56](https://github.com/s3rgiosan/wp-skills/pull/56))

## [1.27.0] - 2026-12-04

### Added

- **wp-admin-pages 1.0.0:** New plugin that builds wp-admin screens as `@wordpress/boot` script-module pages with DataViews, DataForm, `@wordpress/admin-ui`, `@wordpress/ui` and `--wpds-*` tokens, in a plugin built with `@wordpress/scripts`. ([#55](https://github.com/s3rgiosan/wp-skills/pull/55))
- **wp-admin-pages 1.0.0:** A webpack add-on builds each page folder into script modules and writes `.asset.php` and `pages.php` files. A PHP class adds menu entries, loads assets, registers translations, preloads REST responses and boots each page. ([#55](https://github.com/s3rgiosan/wp-skills/pull/55))
- **wp-admin-pages 1.0.0:** Templates cover a DataViews list page and a DataForm settings page, with UI guidance for multi-select terms, server-fed lists, and error and busy states. ([#55](https://github.com/s3rgiosan/wp-skills/pull/55))

### Changed

- **Repository:** All plugins are licensed GPL-2.0-or-later, and each plugin gets a patch version bump. ([#55](https://github.com/s3rgiosan/wp-skills/pull/55))

## [1.26.0] - 2026-11-30

### Added

- **wp-pr-review 1.5.0:** On a later round, posting resolves each of the reviewer's own threads whose finding is Fixed. Step 9 lists these threads, and the post approval covers them. ([#54](https://github.com/s3rgiosan/wp-skills/pull/54))
- **wp-pr-review 1.5.0:** GitLab thread resolution needs the Merge Request: Update permission on a fine-grained token. Without it, the user gets the thread list to resolve by hand. ([#54](https://github.com/s3rgiosan/wp-skills/pull/54))

## [1.25.0] - 2026-11-29

### Added

- **wp-plugin-code-audit 1.6.0:** Read-only scripts in `scripts/` check a report against the report rules (`lint-report.sh`), show the available tools (`tool-check.sh`), run every checklist detection in one pass (`sweep.sh`), scope an audit to a diff (`range.sh`, `guard-delta.sh`), scan for secrets (`find-secrets.sh`) and list runtime registrations (`hook-map.php`). ([#53](https://github.com/s3rgiosan/wp-skills/pull/53))
- **wp-plugin-code-audit 1.6.0:** `references/security-reproduction.md` explains how to prove a finding on an approved local site. ([#53](https://github.com/s3rgiosan/wp-skills/pull/53))
- **wp-plugin-code-audit 1.6.0:** The checklist covers rating by role, `admin_post_` handlers, role and capability writes, REST meta, XML-RPC methods, `add_query_arg()` reflection, `IN ()` lists and `%i`, archive extraction, open redirects, block editor sinks, Multisite and CORS. ([#53](https://github.com/s3rgiosan/wp-skills/pull/53))
- **wp-plugin-audit-remediation 1.2.0:** `references/security-fixes.md` lists the checks behind a verified security fix, and `scripts/cvss.py` checks a CVSS 3.1 score against its vector. ([#53](https://github.com/s3rgiosan/wp-skills/pull/53))
- **wp-pr-review 1.4.0:** The review reads the checks a PR removed or weakened before the diff, and counts old code that the PR makes reachable as the PR's defect. ([#53](https://github.com/s3rgiosan/wp-skills/pull/53))
- **wp-theme-code-audit 1.1.0:** A short hotspot pass covers committed third-party themes, and the audit runs the plugin skill's report check, tool check and sweep. ([#53](https://github.com/s3rgiosan/wp-skills/pull/53))
- **wp-project-security-audit 1.1.0:** The secrets scan uses `find-secrets.sh`, and the audit runs the tool check, the report check and, on an approved local site, the hook map. ([#53](https://github.com/s3rgiosan/wp-skills/pull/53))

### Changed

- **wp-plugin-code-audit 1.6.0:** Shared conventions add verified-false evidence types, the lowest role per finding, an `Access after fix:` line on access-control fixes and a report check before delivery. Several checklist sections are corrected. ([#53](https://github.com/s3rgiosan/wp-skills/pull/53))
- **wp-project-security-audit 1.1.0:** A component with unknown ownership is audited as custom, and a worker that fails again marks its area "not verified". ([#53](https://github.com/s3rgiosan/wp-skills/pull/53))

## [1.24.0] - 2026-11-25

### Added

- **wp-user-guide 1.3.0:** The generated plugin links to the guide from the block editor Options menu with a translatable "User Guide: <section title>" item, and the README shows a demo video of a generated editor guide. ([#51](https://github.com/s3rgiosan/wp-skills/pull/51), [#52](https://github.com/s3rgiosan/wp-skills/pull/52))

### Changed

- **wp-user-guide 1.3.0:** The settings sidebar no longer shows a guide panel. ([#51](https://github.com/s3rgiosan/wp-skills/pull/51), [#52](https://github.com/s3rgiosan/wp-skills/pull/52))

## [1.23.3] - 2026-11-20

### Fixed

- **wp-user-guide 1.2.2:** The skill description is a folded block scalar, so the frontmatter parses as strict YAML. ([#50](https://github.com/s3rgiosan/wp-skills/pull/50))

## [1.23.2] - 2026-11-20

### Changed

- **wp-pr-review 1.3.1:** The fallback mapping subagent runs on Sonnet, which does this work at a lower cost than the session model. ([#49](https://github.com/s3rgiosan/wp-skills/pull/49))

## [1.23.1] - 2026-11-17

### Fixed

- **wp-user-guide 1.2.1:** The guide page starts with `<meta charset="utf-8">`, so a `guide.html` opened from disk shows accents correctly. ([#48](https://github.com/s3rgiosan/wp-skills/pull/48))

## [1.23.0] - 2026-11-15

### Added

- **wp-user-guide 1.2.0:** A guide with `section.chapter` markers builds one admin page per chapter, with a chapter index, previous and next links and `aria-current="page"` on the current chapter. ([#47](https://github.com/s3rgiosan/wp-skills/pull/47))
- **wp-user-guide 1.2.0:** A search field finds sections and `h3` headings across all chapters in the browser. ([#47](https://github.com/s3rgiosan/wp-skills/pull/47))

### Changed

- **wp-user-guide 1.2.0:** Links from `sections.json` and from the editor open the chapter page that holds the section. The chapter id `index` is reserved, and the build exits 2 with an error when a guide uses it. ([#47](https://github.com/s3rgiosan/wp-skills/pull/47))

## [1.22.0] - 2026-11-13

### Added

- **wp-design-to-block-theme 1.6.0:** `capture.mjs` accepts `--header LIST`, which merges several elements into one header section, and `--main LIST`, which names the content elements on a page without `<main>`. An invalid selector value stops the run before the first page. ([#46](https://github.com/s3rgiosan/wp-skills/pull/46))

### Changed

- **wp-design-to-block-theme 1.6.0:** `cascade-order.mjs` loads each page with `load`, then waits up to 15 seconds for `networkidle`. ([#46](https://github.com/s3rgiosan/wp-skills/pull/46))
- **wp-design-to-block-theme 1.6.0:** The docs explain that a `url()` in an imported stylesheet resolves against the entry stylesheet, and that heading values on a page-builder site can come from module settings. ([#46](https://github.com/s3rgiosan/wp-skills/pull/46))

## [1.21.0] - 2026-11-12

### Changed

- **wp-pr-review 1.3.0:** Every posted review comment starts with a bold severity line (`**Blocker: ...**`, `**Major: ...**`, `**Minor: ...**`, `**Nit: ...**` or `**Question: ...**`), so the severity shows in the PR or MR and can be counted. ([#45](https://github.com/s3rgiosan/wp-skills/pull/45))

## [1.20.0] - 2026-11-12

### Changed

- **wp-design-to-block-theme 1.5.0:** `capture.mjs` waits for `load`, then up to 15 seconds for `networkidle`, so bot challenges and chat widgets no longer stop a capture. ([#44](https://github.com/s3rgiosan/wp-skills/pull/44))
- **wp-design-to-block-theme 1.5.0:** Both capture scripts ignore certificate errors only for local hosts or with the new `--insecure` flag. ([#44](https://github.com/s3rgiosan/wp-skills/pull/44))
- **wp-design-to-block-theme 1.5.0:** `css-tokens.mjs` keeps core, WooCommerce and Smash Balloon custom properties out of the palette unless the page paints their colors, and a painted color that matches a core preset takes the preset slug. ([#44](https://github.com/s3rgiosan/wp-skills/pull/44))
- **wp-design-to-block-theme 1.5.0:** The spacing scale ends at a step more than 4 times the step below it, width-dependent values are dropped, and a narrower max-width becomes `contentSize` only when it is used often enough. Fonts get one `fontFace` entry per font file. ([#44](https://github.com/s3rgiosan/wp-skills/pull/44))
- **wp-design-to-block-theme 1.5.0:** Theme images in CSS use relative `url()` paths to `assets/`, and block background images go in `theme.json` with `file:./`. ([#44](https://github.com/s3rgiosan/wp-skills/pull/44))

## [1.19.0] - 2026-11-07

### Added

- **wp-user-guide 1.1.0:** Steps in an external service's own account come from its help pages, with a warning box before the step where the reader pastes a key. The walk shoots only the WordPress side and uses no real key. ([#43](https://github.com/s3rgiosan/wp-skills/pull/43))
- **wp-user-guide 1.1.0:** Each plugin whose screens the role reaches gets its own section under an **Extensions** group label in the index. ([#43](https://github.com/s3rgiosan/wp-skills/pull/43))
- **wp-user-guide 1.1.0:** `sections.json` `screens` keys accept `/` between path parts, for plugin pages registered by their file path. ([#43](https://github.com/s3rgiosan/wp-skills/pull/43))

### Changed

- **wp-user-guide 1.1.0:** A switch that saves on click counts as a save, so the option is backed up first. The screenshot tips cover hash-routed plugin views and icon-only buttons. ([#43](https://github.com/s3rgiosan/wp-skills/pull/43))
- **wp-user-guide 1.1.0:** The fallback POT file written without WP-CLI keeps the Author and Author URI headers. ([#43](https://github.com/s3rgiosan/wp-skills/pull/43))

## [1.18.0] - 2026-11-05

### Changed

- **wp-effort-estimation 1.4.0:** The "Custom plugin (admin UI + DB)" and "WooCommerce extension" rows size a whole product. A part of a larger build is sized from the S and M rows for its parts, and the whole-product row is a ceiling check. ([#41](https://github.com/s3rgiosan/wp-skills/pull/41))
- **wp-effort-estimation 1.4.0:** "Reclassify, don't discount" applies to all tasks smaller than a row. A risk factor whose condition the request does not state goes to "Risks & Unknowns" and the high end. ([#41](https://github.com/s3rgiosan/wp-skills/pull/41))
- **wp-effort-estimation 1.4.0:** For briefs in the request, the headline keeps ×0.5 and Recommendations says that the brief-writing share is mostly spent. The self-check has two new items, and Common Mistakes has a new row. Based on feedback from [@fabiomsnunes](https://github.com/fabiomsnunes). ([#41](https://github.com/s3rgiosan/wp-skills/pull/41))

## [1.17.0] - 2026-11-05

### Added

- **wp-user-guide 1.0.0:** New plugin that writes a step-by-step user guide to the WordPress admin for one audience role, with annotated screenshots of content types, media, taxonomies, custom fields, list screens, menus, users, settings and plugin screens. ([#40](https://github.com/s3rgiosan/wp-skills/pull/40))
- **wp-user-guide 1.0.0:** `survey.mjs` records what the role sees on each admin screen, and `shoot.mjs` takes annotated screenshots from a validated shot list. ([#40](https://github.com/s3rgiosan/wp-skills/pull/40))
- **wp-user-guide 1.0.0:** Outputs include an HTML artifact, PDF, Markdown, or an in-admin plugin with a translatable interface, a per-screen Help tab, editor panel links and the admin color scheme. ([#40](https://github.com/s3rgiosan/wp-skills/pull/40))

## [1.16.0] - 2026-11-05

### Changed

- **wp-effort-estimation 1.3.0:** Untiered own work sizes agent-workflow setup from the work left when capture or parity scripts exist, and sizes a local site from a database dump at about 1 hour. ([#39](https://github.com/s3rgiosan/wp-skills/pull/39))
- **wp-effort-estimation 1.3.0:** Sections of a desktop-only design that stack in normal flow take no multiplier. Components that cannot stack take "No design provided", as a risk. ([#39](https://github.com/s3rgiosan/wp-skills/pull/39))
- **wp-effort-estimation 1.3.0:** Template, pattern and navigation tasks take the strings-only ×1.1 when another party sets up and checks each language. Building pages from patterns is editors' work unless the request includes it. ([#39](https://github.com/s3rgiosan/wp-skills/pull/39))

## [1.15.0] - 2026-11-03

### Added

- **wp-effort-estimation 1.2.0:** Agentic delivery estimates for work done with an AI agent. ([#38](https://github.com/s3rgiosan/wp-skills/pull/38))

### Changed

- **wp-effort-estimation 1.2.0:** Multi-language work scales by task output, and the rounding rules are refined. ([#38](https://github.com/s3rgiosan/wp-skills/pull/38))

### Fixed

- **wp-design-to-block-theme 1.4.6:** The editor stops motion on selection, and scroll-driven behavior stays on the front end. ([#37](https://github.com/s3rgiosan/wp-skills/pull/37))

## [1.14.3] - 2026-10-24

### Fixed

- **wp-design-to-block-theme 1.4.5:** `capture.mjs` accepts the routes files that the editor capture script shares. ([#36](https://github.com/s3rgiosan/wp-skills/pull/36))

## [1.14.2] - 2026-10-20

### Fixed

- **wp-pr-review 1.2.2:** The final reply ends with complete file paths. ([#35](https://github.com/s3rgiosan/wp-skills/pull/35))

## [1.14.1] - 2026-10-20

### Fixed

- **wp-pr-review 1.2.1:** The skill triggers on follow-up review rounds. ([#34](https://github.com/s3rgiosan/wp-skills/pull/34))

## [1.14.0] - 2026-10-20

### Changed

- **wp-pr-review 1.2.0:** Every local file is named by its full path. ([#33](https://github.com/s3rgiosan/wp-skills/pull/33))

## [1.13.0] - 2026-10-20

### Added

- **wp-pr-review 1.1.0:** Findings are tracked across review rounds, and review docs are kept outside worktrees. ([#32](https://github.com/s3rgiosan/wp-skills/pull/32))

## [1.12.0] - 2026-10-19

### Added

- **wp-pr-review 1.0.0:** New plugin that reviews a pull request or merge request on a WordPress project with the context of its task, the project rules and a wp-mnemon map of the touched code. ([#31](https://github.com/s3rgiosan/wp-skills/pull/31))

### Changed

- **wp-mnemon 1.1.0:** Analyses of the same plugin version are reused, and each version is stored separately.

## [1.11.0] - 2026-10-16

### Added

- **wp-design-to-block-theme 1.4.4:** The editor parity gate checks stylesheet order and the default editor mode.
- **wp-theme-code-audit 1.0.2:** The audit flags block stylesheets loaded without a version.

### Changed

- **wp-design-to-block-theme 1.4.4:** The docs register the data architecture outside the theme, call content types plugin-territory functionality, name multisite siloing as the theme fallback case, and version custom block stylesheets with a hash of their contents.

## [1.10.0] - 2026-10-15

### Added

- **wp-design-to-block-theme 1.3.0:** An editor parity gate checks that the block editor matches the front end. The page collectors and browser helpers are shared between the capture scripts.
- **wp-v0-to-block-theme 2.0.1:** The docs list the editor capture script.
- **wp-claude-design-to-block-theme 1.0.2:** The editor parity gate runs at every breakpoint.

## [1.9.1] - 2026-10-12

### Changed

- **wp-design-to-block-theme 1.2.1:** The docs describe the navigation fallback that core applies.

## [1.9.0] - 2026-10-12

### Added

- **wp-design-to-block-theme 1.2.0:** Filtered lists use Query Loop filters.
- **wp-design-to-block-theme 1.2.0:** Custom block controls are built from core components first, then 10up block components.

### Fixed

- **wp-design-to-block-theme 1.2.0:** Database IDs stay out of patterns, templates and template parts.

## [1.8.0] - 2026-10-12

### Added

- **wp-design-to-block-theme 1.1.0:** Sticky and full-height elements are offset by the admin bar.

### Changed

- **wp-design-to-block-theme 1.1.0:** Theme CSS is split into base, block and component files.
- **wp-claude-design-to-block-theme 1.0.1:** Canvas styles map to the modular theme CSS.

## [1.7.0] - 2026-10-12

### Added

- **wp-design-to-block-theme 1.0.0:** New plugin that turns a rendered web design (a preview URL, a dev server or static HTML) into a WordPress block theme.
- **wp-claude-design-to-block-theme 1.0.0:** New plugin that turns a Claude design canvas or HTML artifact into a WordPress block theme, on top of wp-design-to-block-theme.
- **Repository:** The repository has an MIT license.

### Changed

- **wp-v0-to-block-theme 2.0.0:** The skill builds on wp-design-to-block-theme. This is a breaking change.

## 1.6.0 - 2026-10-01

### Added

- **wp-plugin-code-audit 1.5.0:** New token-auth and code-execution checks, shared guardrails and a spot-check rule. ([#30](https://github.com/s3rgiosan/wp-skills/pull/30))
- **Repository:** `AGENTS.md` documents the example-data and repository conventions.

### Fixed

- **wp-migration-playbook 1.0.1, wp-plugin-code-audit 1.5.0, wp-plugin-audit-remediation 1.1.1, wp-project-security-audit 1.0.1:** Examples use generic data. ([#29](https://github.com/s3rgiosan/wp-skills/pull/29))

## 1.5.0 - 2026-09-25

### Changed

- **wp-plugin-code-audit 1.4.0:** Shared audit conventions live in one reference file, which the theme audit reads. ([#25](https://github.com/s3rgiosan/wp-skills/pull/25))
- **wp-project-security-audit 1.0.0:** Renamed from wp-project-audit. ([#25](https://github.com/s3rgiosan/wp-skills/pull/25))

### Fixed

- **wp-v0-to-block-theme 1.0.2:** OKLCH palette colors are written as hex. ([#27](https://github.com/s3rgiosan/wp-skills/pull/27))

## 1.4.0 - 2026-09-25

### Added

- **wp-theme-code-audit 1.0.0:** New plugin for a code audit of a WordPress theme. ([#28](https://github.com/s3rgiosan/wp-skills/pull/28))
- **wp-project-audit 1.0.0:** New plugin for an audit of a whole WordPress project. ([#25](https://github.com/s3rgiosan/wp-skills/pull/25))

## 1.3.0 - 2026-09-25

### Added

- **wp-plugin-code-audit 1.3.0:** Ownership-based fix guidance and shared report sections, audit reports that keep to the current state, and a shareable TL;DR at the top of every report. ([#25](https://github.com/s3rgiosan/wp-skills/pull/25))
- **wp-plugin-audit-remediation 1.1.0:** Fix branches are reviewed before findings are marked verified. ([#25](https://github.com/s3rgiosan/wp-skills/pull/25))
- **wp-v0-to-block-theme 1.0.1:** A parity gate and hardened capture and token scripts. ([#24](https://github.com/s3rgiosan/wp-skills/pull/24))

### Fixed

- **wp-mnemon 1.0.1:** Scripts resolve from the skill folder, and the phase count is corrected. ([#26](https://github.com/s3rgiosan/wp-skills/pull/26))
- **wp-effort-estimation 1.1.1:** The uninstall script is guarded, and every reference file is listed. ([#26](https://github.com/s3rgiosan/wp-skills/pull/26))

## 1.2.0 - 2026-09-24

### Added

- **wp-v0-to-block-theme 1.0.0:** New plugin that turns a v0 or React and Tailwind design into a WordPress block theme. ([#24](https://github.com/s3rgiosan/wp-skills/pull/24))

## 1.1.0 - 2026-08-28

### Added

- **wp-plugin-audit-remediation 1.0.0:** New plugin that fixes findings from a wp-plugin-code-audit report. ([#20](https://github.com/s3rgiosan/wp-skills/pull/20))
- **wp-plugin-code-audit 1.1.0:** A silent-corruption severity axis, an owner-decision finding class, prefix and folder-slug ownership checks, computed report counts, an optional Reproduce phase, operating constraints in Discover, a cross-plugin integration checklist and permanent finding IDs. ([#13](https://github.com/s3rgiosan/wp-skills/pull/13), [#14](https://github.com/s3rgiosan/wp-skills/pull/14), [#15](https://github.com/s3rgiosan/wp-skills/pull/15), [#16](https://github.com/s3rgiosan/wp-skills/pull/16), [#17](https://github.com/s3rgiosan/wp-skills/pull/17), [#18](https://github.com/s3rgiosan/wp-skills/pull/18), [#19](https://github.com/s3rgiosan/wp-skills/pull/19), [#21](https://github.com/s3rgiosan/wp-skills/pull/21))
- **Repository:** The README documents the marketplace auto-update toggle and manual update commands.

### Changed

- **wp-effort-estimation 1.1.0:** Tighter rules for base selection, multipliers and the ACF policy. ([#3](https://github.com/s3rgiosan/wp-skills/pull/3))
- **wp-plugin-code-audit 1.1.0:** Audit report output is hardened against accidental repository leaks. ([#2](https://github.com/s3rgiosan/wp-skills/pull/2))

### Fixed

- **wp-plugin-audit-remediation 1.0.0, wp-plugin-code-audit 1.1.0:** The remediation plugin has its missing `plugin.json`. ([#23](https://github.com/s3rgiosan/wp-skills/pull/23))

## 1.0.0 - 2026-05-25

### Added

- **wp-effort-estimation 1.0.0:** Effort estimation skill with reference estimates.
- **wp-migration-playbook 1.0.0:** Playbook for planning, sizing and running a WordPress content migration.
- **wp-plugin-code-audit 1.0.0:** Code audit skill for WordPress plugins, with a severity rubric, a security checklist and a report template.
- **wp-mnemon 1.0.0:** Skill that documents the architecture of a WordPress plugin.
- **Repository:** The repository is a Claude Code plugin marketplace named `s3rgiosan-wp-skills`.

[Unreleased]: https://github.com/s3rgiosan/wp-skills/compare/1.35.2...HEAD
[1.35.2]: https://github.com/s3rgiosan/wp-skills/compare/1.35.1...1.35.2
[1.35.1]: https://github.com/s3rgiosan/wp-skills/compare/1.35.0...1.35.1
[1.35.0]: https://github.com/s3rgiosan/wp-skills/compare/1.34.1...1.35.0
[1.34.1]: https://github.com/s3rgiosan/wp-skills/compare/1.34.0...1.34.1
[1.34.0]: https://github.com/s3rgiosan/wp-skills/compare/1.33.0...1.34.0
[1.33.0]: https://github.com/s3rgiosan/wp-skills/compare/1.32.0...1.33.0
[1.32.0]: https://github.com/s3rgiosan/wp-skills/compare/1.31.0...1.32.0
[1.31.0]: https://github.com/s3rgiosan/wp-skills/compare/1.30.0...1.31.0
[1.30.0]: https://github.com/s3rgiosan/wp-skills/compare/1.29.0...1.30.0
[1.29.0]: https://github.com/s3rgiosan/wp-skills/compare/1.28.0...1.29.0
[1.28.0]: https://github.com/s3rgiosan/wp-skills/compare/1.27.0...1.28.0
[1.27.0]: https://github.com/s3rgiosan/wp-skills/compare/1.26.0...1.27.0
[1.26.0]: https://github.com/s3rgiosan/wp-skills/compare/1.25.0...1.26.0
[1.25.0]: https://github.com/s3rgiosan/wp-skills/compare/1.24.0...1.25.0
[1.24.0]: https://github.com/s3rgiosan/wp-skills/compare/1.23.3...1.24.0
[1.23.3]: https://github.com/s3rgiosan/wp-skills/compare/1.23.2...1.23.3
[1.23.2]: https://github.com/s3rgiosan/wp-skills/compare/1.23.1...1.23.2
[1.23.1]: https://github.com/s3rgiosan/wp-skills/compare/1.23.0...1.23.1
[1.23.0]: https://github.com/s3rgiosan/wp-skills/compare/1.22.0...1.23.0
[1.22.0]: https://github.com/s3rgiosan/wp-skills/compare/1.21.0...1.22.0
[1.21.0]: https://github.com/s3rgiosan/wp-skills/compare/1.20.0...1.21.0
[1.20.0]: https://github.com/s3rgiosan/wp-skills/compare/1.19.0...1.20.0
[1.19.0]: https://github.com/s3rgiosan/wp-skills/compare/1.18.0...1.19.0
[1.18.0]: https://github.com/s3rgiosan/wp-skills/compare/1.17.0...1.18.0
[1.17.0]: https://github.com/s3rgiosan/wp-skills/compare/1.16.0...1.17.0
[1.16.0]: https://github.com/s3rgiosan/wp-skills/compare/1.15.0...1.16.0
[1.15.0]: https://github.com/s3rgiosan/wp-skills/compare/1.14.3...1.15.0
[1.14.3]: https://github.com/s3rgiosan/wp-skills/compare/1.14.2...1.14.3
[1.14.2]: https://github.com/s3rgiosan/wp-skills/compare/1.14.1...1.14.2
[1.14.1]: https://github.com/s3rgiosan/wp-skills/compare/1.14.0...1.14.1
[1.14.0]: https://github.com/s3rgiosan/wp-skills/compare/1.13.0...1.14.0
[1.13.0]: https://github.com/s3rgiosan/wp-skills/compare/1.12.0...1.13.0
[1.12.0]: https://github.com/s3rgiosan/wp-skills/compare/1.11.0...1.12.0
[1.11.0]: https://github.com/s3rgiosan/wp-skills/compare/1.10.0...1.11.0
[1.10.0]: https://github.com/s3rgiosan/wp-skills/compare/1.9.1...1.10.0
[1.9.1]: https://github.com/s3rgiosan/wp-skills/compare/1.9.0...1.9.1
[1.9.0]: https://github.com/s3rgiosan/wp-skills/compare/1.8.0...1.9.0
[1.8.0]: https://github.com/s3rgiosan/wp-skills/compare/1.7.0...1.8.0
[1.7.0]: https://github.com/s3rgiosan/wp-skills/releases/tag/1.7.0
