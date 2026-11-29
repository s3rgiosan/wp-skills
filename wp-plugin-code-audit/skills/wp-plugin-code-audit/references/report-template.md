# Report Template

Full `AUDIT-<yyyy-mm-dd>.md` skeleton plus a worked example showing the level of detail expected per finding.

---

## Where to write it

**Always ask the user where to write the report** (see `shared-conventions.md` → Report → "Where to write the report"). The report contains vulnerability details — never default it into a git-tracked project root where it could be committed to a public repo.

- Name the file `AUDIT-<yyyy-mm-dd>.md` (e.g. `AUDIT-2026-05-29.md`) so each run keeps a dated history instead of overwriting the last. Second audit the same day → append a time suffix: `AUDIT-<yyyy-mm-dd>-<HHMM>.md`.
- Preferred location: `.claude/` (commonly git-excluded), a path outside the repo, or a dedicated report folder that holds a `.gitignore` containing `*`.
- Never write inside the plugin directory being audited (don't pollute the artifact).
- Multi-plugin audits: prefix with the slug too: `AUDIT-foo-<yyyy-mm-dd>.md`.
- Before writing to a git-tracked location, confirm the report is ignored (`git check-ignore`); if not, propose the dedicated folder. Never edit the project's `.gitignore`.

---

## Skeleton

````markdown
# Audit: <Plugin Name> <Version>

## TL;DR

(First section, shareable on its own; contract in `shared-conventions.md` → Report → TL;DR. Worked example further below.)

**Overall:** <the verdict in one plain sentence>

**What needs attention now**
- <most serious issue in plain language: what is wrong, why it matters, who could exploit it>
- ...

**What is in good shape**
- <a verified positive>
- ...

**Recommended next steps**
1. <containment first>
2. ...
3. ...

**At a glance:** <C> critical · <H> high · <M> medium · <L> low · <I> info; most serious issues in <area>.

**Verdict:** GO WITH FIXES
**Counts:** 🔴 0 critical · 🟠 2 high · 🟡 4 medium · 🟢 3 low · ⚪ 2 info
**Top 3 to fix first:**
1. `<file>:<line>` — short title (the most consequential High).
2. `<file>:<line>` — short title.
3. `<file>:<line>` — short title.
**Decisions needed from the owner:** 1 — see § Decisions needed from the owner (omit this line when there are none)

---

## Summary

| Finding | Area | Category | Recommendation | Priority |
|---|---|---|---|---|
| H1 · Unauthenticated search returns private titles | REST | security | Require `edit_posts` in the route's `permission_callback` | High |
| H2 · No activation hook | data | standards | Create tables on activation and on new sites | High |
| M1 · Uncached query on every page load | front end | performance | Cache the result in a transient | Medium |

One row per finding, by its permanent ID, in severity order. The table is an index into Findings: IDs, severities and titles match the headings exactly. No effort column.

**Glossary** (optional): one line per term the TL;DR could not avoid.

- *Nonce:* a one-time token that proves a request came from the site's own form.
- *Capability:* a named permission WordPress checks before an action (for example `edit_posts`).

---

## Scope

- **Source:** local path / wp.org slug / GitHub URL (commit SHA if available)
- **Plugin version:** X.Y.Z
- **Requires:** WP >= A.B, PHP >= X.Y
- **Distribution:** wp.org / GitHub / private / commercial marketplace
- **Update channel:** wp.org auto-updates / custom updater (`Update URI`) / manual upload only
- **Author / contact:** Name / email / repo URL (for disclosure path on private plugins)
- **Audience:** internal staff only / multi-tenant public / SaaS / e-commerce customers
- **LOC:** N PHP, N JS, N CSS (excluding vendor / node_modules)
- **Surface:**
  - REST endpoints: N (`/my-plugin/v1/...`)
  - AJAX handlers: N (`wp_ajax_*`, `wp_ajax_nopriv_*`)
  - Admin pages: N (`add_menu_page` / `add_options_page`)
  - CLI commands: N (`wp my-plugin ...`)
  - Blocks: N (`block.json` files)
  - Custom tables: N
  - Custom CPTs / taxonomies: N
- **System of record:** yes / no — authoritative data it owns (stock, entitlements, invoices, bookings, backups, …), or "view over <source>" (drives the silent-corruption rule)
- **Operating constraints:** (ask the user — invisible in source)
  - Other writers of this data: another plugin / scheduled import / external integration / admin user / staging→prod sync — or "none reported"
  - How changes reach production: version control + CI / hand-edited on the server (drives which remediations are reachable)
  - Planned but not yet installed: multilingual layer / platform migration / headless front end / new integration — or "none reported"
- **Dependencies (PHP):** key composer packages
- **Dependencies (JS):** key npm packages
- **Tools run:**
  - PHPCS (WPCS standard): yes, N errors, N warnings
  - PHPStan (level 5): yes, N errors
  - Plugin Check: yes, N issues
  - Composer audit: yes — N vulnerable packages
  - npm audit: skipped (no source for `dist/`)
- **Ignored (gitignore/distignore):** …, vendor/node_modules skipped
- **Reproduce:** run on <local site> / not run — <reason>; Critical and High without a `Reproduced.` line: <IDs>
- **Scope of the diff:** whole plugin / `<base>..<head>` (<n> commits, <n> files) — omit for a whole-plugin audit
- **Sections audited:** auth/authz ✓ · admin-post ✓ · roles/caps ✓ · REST meta ✓ · XML-RPC ✓ · nonces ✓ · IDOR ✓ · sanitize/escape ✓ · query-arg reflection ✓ · SQLi ✓ · file-ops ✓ · archives ✓ · SSRF ✓ · deserialization ✓ · secrets ✓ · error-disclosure ✓ · ABSPATH ✓ · personal data ✓ · redirects ✓ · block editor ✓ · multisite ✓ (or n/a) · CORS ✓ · perf ✓ · standards ✓ · integration ✓ (or n/a — no shared-data companion) · FP-traps ✓

---

## Findings

(Numbering convention: severity letter + index, as in C1, C2, H1, H2, M1, L1, I1. Reference findings by ID in the Top-3 list and Verdict section. **IDs are permanent: allocate once, never renumber or reuse** (see `shared-conventions.md` → Finding IDs are permanent). A severity change keeps the original ID; a dropped finding's number stays retired; new findings take the next unused number even if that leaves gaps. Leave gaps silent. The report states each finding's current severity and rationale only; withdrawn, superseded and re-rated history lives in the remediation log.)

<!-- If a section is empty: -->
### 🔴 Critical
None.

---

### 🟠 HIGH — H1: `<file.php>:<line>` — Short title

**Severity rationale.** Why this is High and not Medium / Critical. If reachable by Subscriber and destructive, escalate to Critical per the rubric. If it silently, cumulatively, and unreconstructibly corrupts data the plugin is the system of record for, escalate to Critical per the silent-corruption rule — regardless of who triggers it.

**Description.**
Trace through source. What the attacker / triggering scenario looks like.
What breaks. Why the current code doesn't protect against it.

**Verified.** How you confirmed (which file:line you read; what call chain you followed; what input the verification used). Critical and High end with "independently re-checked in source" (`shared-conventions.md` → Verify).

**Reproduced.** *(optional — phase 5)* The fixture recipe: exact records + settings, and the before/after observed (e.g. "add one variant → validated; add a second → silently accepted; error surfaces one page later"). Include only when an environment was available; omit the line entirely otherwise. State once, up front, if the whole audit was static.

**In range:** *(diff scope only)* yes / no, with a short reason when no.

**Fix.**
Concrete change. Often a code snippet:

```php
// Before
if ( isset( $_POST['save'] ) ) {
    update_option( 'foo_settings', $_POST['settings'] );
}

// After
if ( isset( $_POST['save'] ) ) {
    check_admin_referer( 'foo_save_settings' );
    if ( ! current_user_can( 'manage_options' ) ) {
        wp_die( __( 'Unauthorized', 'foo' ) );
    }
    $settings = sanitize_text_field( wp_unslash( $_POST['settings'] ?? '' ) );
    update_option( 'foo_settings', $settings );
}
```

**Access after fix:** Administrators (`manage_options`). *(Every access-control fix; `shared-conventions.md` → Writing a fix. Add a line on stored data when existing rows need cleaning.)*

---

### 🟡 MEDIUM — M1: `<file>:<line>` — Short title

(Same format, less depth — Medium findings can be one paragraph + a `// suggested change` snippet.)

---

### 🟡 MEDIUM — M5: `<file>:<line>` — Short title [DECISION]

> **[DECISION] Needs a decision from the owner.** Should the plugin overrule the explicit setting the user chose, or refuse and surface an error? Default if unanswered: current behaviour silently overrides.

(An owner-decision finding — see `shared-conventions.md` → Owner-decision findings. It keeps its severity emoji and ID; the `[DECISION]` token and the callout are the only additions. The code isn't wrong — a defensible alternative exists and only the owner can pick. Every one states its default and, in the collected table, what it blocks.)

---

### 🟢 LOW — L1: `<file>:<line>` — Short title

One sentence + one-line fix. Don't pad.

---

### ⚪ INFO — I1: Observation

One sentence. No fix required (these are suggestions / context for the maintainer).

---

## Verified false (appendix)

- `<file>:<line>` — pattern that looked like X — guard at `<file>:<line>` / unreachable / core handles it: why. Listed
  so the next auditor doesn't re-flag it.

False positives only: patterns that looked like a bug and are not. Withdrawn or superseded findings are not listed here or anywhere in the report (see `shared-conventions.md` → Finding IDs are permanent).

---

## Decisions needed from the owner

Every `[DECISION]` finding, collected. Omit the whole section when there are none. These don't drive the verdict, but an unanswered one can block other work — the last column says which.

| | Question | Default if unanswered | Consequence / blocks |
|---|---|---|---|
| **M5** | Silently override the user's explicit setting, or refuse and explain? | Current behaviour silently overrides. | Free-standing. |
| **M6** | On uninstall, drop the custom tables or leave them? Any personal data? | Tables left in place. | Free-standing (GDPR question for the owner). |
| **H4** | When the upstream API is unreachable, fail open (allow) or fail closed (block)? | Fails open — operation proceeds. | **Blocks all integration work** until resolved. |

---

## Recommendation

Two-sentence verdict reasoning. State the verdict explicitly and which findings drive it.

**If distribution is private / no auto-update channel:** name the author / vendor and the suggested disclosure path. Examples:

- "Private plugin, no `Update URI` set. Report findings C1–C3 to the author (Acme Plugins / security@acme.example) before deploying."
- "Source is private GitHub repo `acme/foo`; open an issue with severity tag or email the maintainer at security@acme.example."
- "Plugin is on wp.org. Critical findings should be reported via wp.org's plugins@wordpress.org with a copy to the author through the plugin's support forum."

If the site owner cannot wait for an upstream fix, list the safest interim mitigations (deactivate the plugin, block the affected endpoint via mu-plugin, restrict capability).

**Every recommendation must be reachable within the operating constraints captured in Scope.** Where the obvious fix is one the owner has ruled out, give the reachable alternative instead — unreachable advice makes the report read as written for someone else. Example: the owner hand-edits the plugin on the server and will never put it under version control, so instead of "adopt VCS":

- Keep it a **single file** so a partial upload can't leave a half-working plugin.
- Put the **changelog inside the file** — the header `Version` is the only history that will exist.
- Set **`Update URI: false`** so an automatic update can't silently discard the hand edits.

---

## Sources

What the audit was based on, so a reader can tell what it did and did not see:

- Code: repository URL and commit SHA / wp.org slug and version / archive name and checksum; branch.
- Environment: none (static) / local install / staging, and when it was reached.
- Owner answers: what was asked and when the answers arrived.
- Data: database export used or not (never its contents).
- Audit runs: one line per run when there was more than one (date, what it covered: first audit, owner answers, re-audit after fixes).

Name private material by title and date only; never link it.

---

## Tooling output

- PHPCS <version>: N errors, N warnings
  - Top rules: WordPress.Security.EscapeOutput.OutputNotEscaped (N), ...
- PHPStan <version>: level 5, N errors
- Plugin Check <version>: N issues
- `composer audit`: N advisories

Tool names, versions and counts only; the raw output files are working files and are not cited (`shared-conventions.md` → Report → Plain terms).

---

## Audit metadata

- Auditor: <the person or team who ran the audit>
- Date: YYYY-MM-DD
- Hours spent (approximate): N
- Confidence: high / medium / low (low if source not fully available, or if scope was time-boxed)
````

---

## Worked example: TL;DR (fabricated)

````markdown
# Audit: Acme Events 2.3.0

## TL;DR

**Overall:** The plugin is safe to keep running once two problems are fixed; neither needs the site taken offline.

**What needs attention now**
- Anyone on the internet, without logging in, can see the titles of unpublished and private events. That can reveal plans before they are announced.
- A settings screen can be changed by tricking a logged-in administrator into clicking a crafted link. An attacker could switch off the event notifications.

**What is in good shape**
- Event data is stored and read safely: no way was found to inject database commands.
- Visitor input shown on event pages is cleaned before display.

**Recommended next steps**
1. Restrict the public event search to published events (a small code change).
2. Add the missing request check to the settings screen.
3. Re-test both after the change, then schedule the smaller clean-ups.

**At a glance:** 0 critical · 2 high · 3 medium · 1 low · 2 info; the two most serious issues are in the public event search and the settings screen.
````

---

## Worked example — one Critical finding

````markdown
### 🔴 CRITICAL — C1: `includes/rest/Search.php:46` — Unauthenticated search returns private post titles + IDs

**Severity rationale:** Network-exploitable, no auth required. Discloses all
post titles regardless of status (including `draft`, `private`, `pending`),
plus author IDs and editor user IDs. Combined with the user-search endpoint
(see H-2), gives an unauth attacker a full content + user map.

**Description.**
The REST route `/my-plugin/v1/search` registered at `Search.php:42`:

```php
register_rest_route( 'my-plugin/v1', '/search', [
    'methods'             => 'GET',
    'callback'            => [ $this, 'search' ],
    'permission_callback' => '__return_true',
] );
```

`permission_callback => __return_true` means anyone, including unauthenticated
visitors, can hit this. The `search()` method at `Search.php:54` runs a
`WP_Query` with `post_status => 'any'`, then returns `ID`, `post_title`,
`post_author` for every matched post.

A `curl https://target/wp-json/my-plugin/v1/search?q=<term>` returns titles
the author would not expect to be public, plus post IDs that can then be
combined with other endpoints to escalate.

**Verified:** Read `Search.php:42–87`. Confirmed:
- `permission_callback` is `__return_true` (line 45).
- `WP_Query` arg `post_status => 'any'` (line 61).
- Response shape includes `post_title` unconditionally (line 78).
- Issued `curl http://localhost/wp-json/my-plugin/v1/search?q=test` against a
  test install seeded with one draft post titled "DRAFT-CONFIDENTIAL"; the
  draft title appeared in the response.

Independently re-checked in source.

**Fix.**
Restrict to authenticated users with edit capability, OR scope query to
publicly visible statuses only:

```php
register_rest_route( 'my-plugin/v1', '/search', [
    'methods'             => 'GET',
    'callback'            => [ $this, 'search' ],
    'permission_callback' => function () {
        return current_user_can( 'edit_posts' );
    },
] );

// And/or in the callback:
$query = new WP_Query( [
    'post_status' => current_user_can( 'edit_posts' ) ? 'any' : 'publish',
    // ...
] );
```
````

---

## Worked example — one High finding

````markdown
### 🟠 HIGH — H1: `plugin.php:60` — No activation hook; tables created on `admin_init`

**Severity rationale:** Data-loss risk. On a frontend-only site (e.g.,
headless WP, REST-only consumer), or in a non-admin activation flow,
tables never get created. First write to the relationship table throws
a fatal `Table 'wp_my_plugin_things' doesn't exist`.

**Description.**
`Plugin.php:60` hooks `BaseTable::setup()` to `admin_init`:

```php
add_action( 'admin_init', [ BaseTable::class, 'setup' ] );
```

`BaseTable::setup()` runs `dbDelta()` to create / upgrade tables. Two
gaps:

1. `admin_init` only fires for admin requests. A frontend-only site
   never enters `wp-admin`, so the tables are never created.
2. Multisite: activating across a network doesn't trigger `admin_init`
   per-site; `wpmu_new_blog` (new sites added after activation) is
   uncovered.

**Verified:** Read `Plugin.php:55–72`. Searched for any
`register_activation_hook` — none present. Tested by deleting the
table and hitting a frontend route that writes a relationship; got
fatal. Independently re-checked in source.

**Fix.**

```php
register_activation_hook( __FILE__, [ BaseTable::class, 'setup' ] );
add_action( 'wpmu_new_blog', [ BaseTable::class, 'setup_for_new_site' ] );

// Keep admin_init as a safety net for upgrades within an existing install:
add_action( 'admin_init', [ BaseTable::class, 'upgrade' ] );
```
````

---

## Inline summary in chat

After writing the report, also output a short summary in chat (not the whole file):

```markdown
**wp-plugin-code-audit complete.** Wrote `.claude/AUDIT-2026-05-29.md`.

- Verdict: **GO WITH FIXES**
- 🔴 0 critical · 🟠 2 high · 🟡 4 medium · 🟢 3 low · ⚪ 2 info
- Top 3 to fix:
  1. `includes/rest/Search.php:46` — Unauthenticated search returns private titles
  2. `plugin.php:60` — No activation hook; tables never created on frontend-only sites
  3. `includes/Helpers.php:109` — Request-scoped static cache never invalidated

See the report file for full findings + traces + fixes.
```

Keep it under 10 lines. Reader skims the file for the full picture.
