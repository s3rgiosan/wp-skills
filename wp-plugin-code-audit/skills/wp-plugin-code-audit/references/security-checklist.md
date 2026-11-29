# Security Checklist

Audit categories with detection patterns + verification. Every category points back to the verification procedure in `false-positive-traps.md` before reporting.

Every Detect command below has rows in `scripts/patterns.tsv` under its section number, and `scripts/sweep.sh` runs them all at once. When you add or change a Detect command, change its rows in `patterns.tsv` too; the sweep's test fails when a section with a Detect block has no rows.

---

## Rating by role

Severity follows the rubric in `shared-conventions.md`. For stored XSS and content integrity, the question is **which role can write the value this code renders or trusts**, answered from the capability that gates the write path, not from a comment or the UI:

| Lowest role that reaches the sink | Typical rating |
|---|---|
| Unauthenticated, an auto-granted role (Subscriber, Customer), or a gate every logged-in user holds (`read`) | **Critical** |
| Contributor or Author | **High** (a payload in a pending post runs in the browser of the Editor or Administrator who previews it) |
| Editor, or a per-site Administrator on multisite (neither holds `unfiltered_html` there) | **High** when it reaches a Super Admin or visitors, **Medium** otherwise |
| Any role holding `unfiltered_html` (Editors and Administrators on single site, Super Admins) | Not a vulnerability: they can already store script. At most a hardening note. |

On multisite, core maps `unfiltered_html` to `do_not_allow` for every user who is not a Super Admin, and `DISALLOW_UNFILTERED_HTML` removes it everywhere (`map_meta_cap()`). Escalate a Contributor or Author finding to Critical when open registration or an integration assigns that role automatically.

**Chains.** When one weakness feeds another (a Subscriber-writable option rendered raw on an admin screen, an upload filter that lets Authors store SVG files that a public template then embeds), rate the chain once, by its end-to-end precondition and impact, as one finding that cites every location. List the parts separately only when each is exploitable on its own. The number of patterns involved is not a reason to escalate.

---

## 1. Authentication & Authorization

### 1.1 REST routes missing `permission_callback`

**Detect:**
```bash
grep -RnE "register_rest_route" --include="*.php" .
# For each hit, read 5 lines around to confirm permission_callback exists and isn't __return_true.
```

**Bad:** `'permission_callback' => '__return_true'` on anything that mutates state or reads private data.
**Bad:** Missing `permission_callback` entirely (deprecated, defaults to public in some WP versions, throws notice in current).
**OK:** `'permission_callback' => fn() => current_user_can( 'edit_posts' )` — but verify the cap matches the action's impact.

### 1.2 AJAX handlers missing capability check

**Detect:**
```bash
grep -RnE "add_action\(\s*['\"]wp_ajax_" --include="*.php" .
grep -RnE "add_action\(\s*['\"]wp_ajax_nopriv_" --include="*.php" .  # public AJAX — extra scrutiny
```

For each callback, confirm:
- `check_ajax_referer()` or explicit `wp_verify_nonce()`.
- `current_user_can()` with a cap appropriate to the action.
- For `nopriv` handlers: rate limiting, input validation, no privileged operations.

### 1.3 Wrong capability

`current_user_can( 'read' )` on a settings save = effectively unauthenticated (every logged-in user has `read`). `manage_options` for global settings; `edit_posts` / `edit_post` / `edit_others_posts` for post-scoped actions; custom caps for custom CPTs.

### 1.4 Capability check after side effect

**Bad:** `update_option(...)` then `if ( ! current_user_can(...) ) return;`. Cap check must precede every side effect.

### 1.5 IDOR — record-level authorization

Capability check is necessary but not sufficient. An endpoint with the right cap can still be vulnerable if it acts on a record ID supplied by the caller without checking the caller has access to *that specific record*.

**Detect:**
```bash
# Endpoints reading an ID from request and acting on it
grep -RnE "\\\$_(GET|POST|REQUEST)\[['\"]?(id|post_id|user_id|order_id|customer_id|item_id)['\"]?\]" --include="*.php" .
```

For each callsite, trace the ID to its sink. Examples that need a record-level check:

| Pattern | Risk |
|---|---|
| `wc_get_order( $_POST['id'] )` → mutate / export | Shop Manager can act on any order, including orders not in their scope (multistore / vendor plugins). |
| `get_post( $_POST['id'] )` → update / publish / delete | Editor can act on posts they don't own when policy intends "own posts only". |
| `get_user_meta( $_POST['user_id'] )` → return | Profile data leak across users. |
| `wp_delete_attachment( $_POST['attachment_id'] )` | Attachment deletion across uploaders. |

**Fix patterns:**
- Check ownership explicitly: `if ( $order->get_customer_id() !== get_current_user_id() ) wp_die(403);`.
- Use map-meta-cap with a per-record capability: `current_user_can( 'edit_post', $post_id )` (note the second arg — this is the correct way to call it for record-scoped caps).
- For custom CPTs with per-record permissions, use a custom `capability_type` and `map_meta_cap` filter that reads post meta to determine access per record.

**Bulk actions.** A handler that receives a list of IDs (bulk edit, bulk export, a `foreach` over `$_POST['ids']`) must check each ID. A common shape checks `current_user_can( 'edit_post', $ids[0] )`, or the parent object once, and then writes every ID in the list.

**Severity:** IDOR with destructive impact is at least **High**; if the record holds sensitive data (PII / financial / private), **Critical** when reachable by Subscriber.

### 1.6 Hand-rolled token authentication

Some plugins authenticate REST or AJAX requests themselves: a bearer token, an API key header, a signed JWT, a webhook signature. The `permission_callback` then returns whatever the plugin's own check returns, and that check is the whole access control.

**Detect:**
```bash
grep -RniE "(HTTP_AUTHORIZATION|get_header\(\s*['\"](authorization|x-api-key|x-[a-z-]*signature)|Bearer )" --include="*.php" .
grep -RniE "(firebase.JWT|JWT::decode|jwt_decode)" --include="*.php" .
grep -RnE "hash_hmac\(" --include="*.php" .
```

For each, read the validation path and confirm:
- **Signature is verified with a pinned algorithm.** A JWT decoded without verification, or one that trusts its own `alg` header (including `none`), proves nothing.
- **Expiry is enforced.** `exp` (and `nbf` where issued) is checked; long-lived static keys have a rotation path.
- **The comparison is constant-time.** Shared secrets and HMACs are compared with `hash_equals()` (§9.1), never `==` / `===` / `strcmp`.
- **The token maps to a WordPress user, and that user's capabilities gate the action.** A valid token alone authorizes nothing; `wp_set_current_user()` followed by the normal `current_user_can()` check is the usual shape.
- **The token travels in a header.** A token accepted from the query string ends up in server logs, analytics and `Referer` headers.
- **Failures are uniform.** Missing, malformed, expired and wrong tokens get the same error and status; different messages let a caller probe which part is wrong.

Two related shapes get the same checks:

- **Custom sessions.** Code that calls `setcookie()` with its own login or "remember me" token. Generate the token as §9.1 describes, store only its hash, and end the session on logout and password change.
- **Custom password reset or magic-link login.** Check that the key is random and single-use, expires, is bound to one user, and that the response does not reveal whether an account exists. Core's `get_password_reset_key()` and `check_password_reset_key()` already do this.

Never send a token to a live endpoint to test it; the source trace is the evidence.

**Severity:** a bypass (unverified signature, `alg: none`, a check that can be skipped by omitting the header) is **Critical** when the endpoint changes data or returns private data. Missing expiry or a non-constant-time comparison is **Medium**. A query-string token is **Low**, **Medium** when the endpoint is public-facing and the token is long-lived.

**Fix:** use core's Application Passwords (Basic auth over HTTPS, mapped to a real user) where they fit. Otherwise use a maintained JWT library with the algorithm pinned in the decode call, enforce expiry, compare with `hash_equals()`, and resolve the token to a user before checking capabilities.

### 1.7 `admin_post_` handlers

`wp-admin/admin-post.php` fires `admin_post_{$action}` for logged-in users and `admin_post_nopriv_{$action}` for visitors, after `admin_init`. It checks no capability and no nonce. Any logged-in user, including a Subscriber, can post to `admin_post_{$action}`.

**Detect:**
```bash
grep -RnE "add_action\(\s*['\"]admin_post_(nopriv_)?" --include="*.php" .
grep -RnE "admin-post\.php" --include="*.php" --include="*.js" .   # forms and links that post there
```

For each handler, confirm a nonce check (`check_admin_referer()`) and a capability check inside the handler. The typical bug: a front-end form, for example a profile or preferences form, posts to `admin-post.php?action=acme_save_prefs`, and the handler trusts its hidden fields (`user_id`, `plan`). Who sees the form decides nothing: any logged-in user, or any visitor for a `nopriv` handler, can send the same request.

**Severity:** a state-changing handler with no capability check is reachable by Subscriber: **Critical** when it changes settings, content or users, per the Subscriber-exploitable rule. A missing nonce with a correct capability check is **High** (CSRF). `nopriv` handlers get the same scrutiny as `wp_ajax_nopriv_` (§1.2).

**Fix:** `check_admin_referer( 'acme_save_settings' )` and `current_user_can( 'manage_options' )` at the top of the handler, before any side effect.

### 1.8 `is_admin()` and `is_user_logged_in()` are not authorization

`is_admin()` reports an admin-side request, not a capability. It is true on every `admin-ajax.php` and `admin-post.php` request, because both files define `WP_ADMIN`, including requests from Subscribers and visitors. `is_user_logged_in()` is true for every role.

**Detect:**
```bash
grep -RnE "if\s*\(\s*!?\s*is_admin\(\s*\)" --include="*.php" .
grep -RnE "is_user_logged_in\(\s*\)" --include="*.php" .
```

Flag each one that gates a privileged action, a data export or a settings write. `is_admin()` used only to decide which assets or hooks to load is fine. `is_user_logged_in()` as a REST `permission_callback` is a Subscriber gate: rate what the route does by that role.

**Fix:** `current_user_can()` with the capability the action needs.

### 1.9 Role and capability writes

Code that sets a role or a capability decides who becomes an administrator.

**Detect:**
```bash
grep -RnE "(wp_insert_user|wp_update_user|wp_create_user)\(" --include="*.php" .
grep -RnE -e "->(set_role|add_role|add_cap|remove_cap)\(" -e "\badd_role\(" --include="*.php" .
grep -RnE "capabilities['\"]|wp_capabilities|user_level" --include="*.php" .
grep -RnE "add_action\(\s*['\"](personal_options_update|edit_user_profile_update|user_register|profile_update)['\"]" --include="*.php" .
grep -RnE "add_filter\(\s*['\"](user_has_cap|map_meta_cap|editable_roles)['\"]" --include="*.php" .
```

Check each:

- **Profile-save handlers.** Core checks the nonce and `edit_user` for the edited user before it fires `personal_options_update` (own profile) and `edit_user_profile_update` (another user's profile). Every user can edit their own profile, so a field saved in `personal_options_update` is writable by every role. A field the user must not set on their own account (a billing tier, an approval flag, a membership level, a role) needs its own capability check in the handler.
- **Role from the request.** `wp_insert_user()` and `wp_update_user()` call `set_role()` with `$userdata['role']` when the key is set, and fall back to the `default_role` option otherwise. A registration or profile form that passes request data through to `$userdata`, or reads the role from the request, lets the caller pick `administrator`. The role must come from a fixed allowlist the plugin controls.
- **Direct capability meta.** The roles of a user live in user meta under the blog prefix plus `capabilities` (for example `wp_capabilities`). A generic "save user meta" handler that accepts the key from the request can write it.

A `user_has_cap` or `map_meta_cap` callback that widens what a low role can do is rated through §6.2 (what the role can store) and the theme checklist §1 (what the role can write); the Rating by role table sets the severity.

**Severity:** a role or capability chosen by the caller is **Critical** when an auto-granted role or a visitor reaches it. A profile field that grants rights is **Critical** for the same reason (every role can edit its own profile).

**Fix:** a fixed allowlist for any role the plugin assigns, and a capability check in every profile-save handler for fields beyond the user's own contact details.

### 1.10 Meta exposed through REST

`register_meta()` / `register_post_meta()` with `show_in_rest` makes the key writable through the REST API. Without an `auth_callback`, core falls back to `is_protected_meta()`: a key with a leading underscore gets `__return_false`, any other key gets `__return_true`. The REST write also needs `edit_post` on the object, so a key without an underscore is writable by a Contributor on their own draft. An `auth_callback` that returns `true` re-opens a protected key the same way. Meta is not kses-filtered on save.

**Detect:**
```bash
grep -RnE "register_(post_|term_)?meta\(" --include="*.php" . -A10 | grep -E "register_|show_in_rest|auth_callback|sanitize_callback"
```

**Severity:** Contributor-writable meta that reaches a raw sink (output, a query, a file path, `unserialize`) follows the role table at the top of this file. Writable but always escaped at output: at most **Low** for a missing `sanitize_callback`.

**Fix:** an `auth_callback` that checks the capability the field needs, a `sanitize_callback` for its shape, and escaping at output.

### 1.11 XML-RPC methods

A plugin that adds methods through the `xmlrpc_methods` filter adds an endpoint that core does not guard with a nonce or a capability check. Authentication is whatever the method does with the credentials it receives. The `xmlrpc_enabled` filter disables only core's methods that require authentication. It does not disable methods a plugin adds.

**Detect:**
```bash
grep -RnE "add_filter\(\s*['\"]xmlrpc_methods['\"]" --include="*.php" .
```

For each method, confirm it authenticates the caller (core's `$wp_xmlrpc_server->login()`), checks a capability, and sanitizes its arguments. A method with no `login()` call is unauthenticated.

**Severity:** the lowest role that can call the method. A method with no `login()` call is open to an unauthenticated caller, so it is **Critical** when it changes data or returns private data. A method that logs in but skips the capability check is open to every role that has an account, so apply the Subscriber-exploitable rule in `shared-conventions.md`.

---

## 2. Nonces (CSRF)

### 2.1 Missing nonce on state-changing form / AJAX / link

**Detect:**
```bash
grep -RnE "(wp_nonce_field|wp_create_nonce|check_admin_referer|check_ajax_referer|wp_verify_nonce)" --include="*.php" .
```

Cross-reference with form handlers and AJAX handlers. Every destructive action needs a nonce.

**Verify before flagging:** see `false-positive-traps.md` §2 — REST cookie auth has implicit nonce semantics; admin-area pages with `manage_options` are still CSRF-vulnerable without nonces.

### 2.2 Nonce verified but result ignored

**Bad:**
```php
wp_verify_nonce( $_POST['_wpnonce'], 'foo' ); // result discarded
// ...mutate state...
```
Use `check_admin_referer()` (dies on failure) or check the return value. The same applies to `check_ajax_referer( $action, $query_arg, false )`: with `$stop` set to `false`, it returns `false` on failure and does not die, so the caller must check the result.

A nonce created or checked with no action (`wp_create_nonce()`, `wp_verify_nonce( $nonce )`, `check_ajax_referer()`) uses the default action `-1`, so it is not bound to one action (§2.3).

### 2.3 Same nonce reused for unrelated actions

Nonce action strings should be scoped: `delete_post_{$id}`, not `my_plugin_action`. A leaked broad nonce = blanket CSRF.

---

## 3. Input Handling: Sanitize

### 3.1 `$_GET` / `$_POST` / `$_REQUEST` / `$_COOKIE` used directly

**Detect:**
```bash
grep -RnE "\\\$_(GET|POST|REQUEST|COOKIE|SERVER)\[" --include="*.php" .
```

Every read must be sanitized at the boundary using the right function for the data shape:

| Data shape | Function |
|---|---|
| Text (single line) | `sanitize_text_field()` |
| Textarea | `sanitize_textarea_field()` |
| Email | `sanitize_email()` |
| URL | `esc_url_raw()` (storage), `esc_url()` (output) |
| Filename | `sanitize_file_name()` |
| HTML class | `sanitize_html_class()` |
| Key (used as array key / option key) | `sanitize_key()` |
| Title | `sanitize_title()` (slug) or `sanitize_text_field()` (display) |
| Hex color | `sanitize_hex_color()` |
| Integer | `(int)`, `absint()`, `intval()` |
| HTML content | `wp_kses_post()` with explicit allowed tags |

`wp_unslash()` before sanitizing (`$_POST` is magic-quotes-slashed historically; WP preserves this for compat).

### 3.2 Sanitize-for-storage vs sanitize-for-output

Sanitization at input + escape at output. Don't conflate. `sanitize_text_field()` strips tags but doesn't escape; output through `esc_html()` / `esc_attr()` regardless.

---

## 4. Output: Escape

### 4.1 Echoed values without escape

**Detect:**
```bash
grep -RnE "echo \\\$" --include="*.php" .
grep -RnE "<\?=" --include="*.php" .
```

| Context | Escape |
|---|---|
| HTML body text | `esc_html()` |
| HTML attribute (incl. `class`, `id`, `data-*`) | `esc_attr()` |
| URL in href / src | `esc_url()` |
| JavaScript variable (inline) | `wp_json_encode()` then output unescaped JSON |
| CSS value | `esc_attr()` or specific CSS escape |
| `<textarea>` content | `esc_textarea()` |
| Translated string for output | `esc_html__()` / `esc_attr__()` / `esc_html_e()` / etc. |

### 4.2 Double-escape / wrong-escape

`esc_html()` on a value already escaped → visible `&amp;amp;`. `esc_html()` on an attribute → broken markup if value contains quotes. Verify context before flagging "missing escape" — wrong-escape is a different finding.

### 4.3 Allowlisted HTML

Trusted-but-rich HTML output (admin-saved post content) → `wp_kses_post()` or `wp_kses( $value, $allowed )`. Never echo untrusted user HTML.

### 4.4 `add_query_arg()` / `remove_query_arg()` reflecting the request URI

Called without a URL argument, both build on `$_SERVER['REQUEST_URI']`: the current request's path and query, as the visitor sent them. Output without `esc_url()`, the result is reflected XSS. Pagination links, filter links, sort links and "dismiss notice" links in admin list tables are the usual places.

**Detect:**
```bash
grep -RnE "(add|remove)_query_arg\(" --include="*.php" .
```

For each call, check whether a URL is passed (the last argument, or the second when the first is an array) and whether the result goes through `esc_url()` before output. `wp_safe_redirect()` on the result is fine; `echo`, `printf` and attribute output without `esc_url()` are not.

**Severity:** reflected XSS on a front-end page: **High**. On an admin page: **Medium** (it needs a logged-in victim to follow a crafted link), **High** when the page is reachable by an auto-granted role and the payload can act with the victim's session.

**Fix:** `esc_url( add_query_arg( 'paged', 2 ) )`. A request path that starts with `//` stays in the result as a link to another host, because `esc_url()` leaves a value that starts with `/` as it is and the browser reads `//host/` as a different host. When the link must stay on the site, pass an explicit base built from `home_url()` or `admin_url()`.

---

## 5. SQL Injection

### 5.1 `$wpdb` direct query without `prepare()`

**Detect:**
```bash
grep -RnE "\\\$wpdb->(query|get_results|get_var|get_row|get_col)\(" --include="*.php" .
```

For each, confirm:
- `$wpdb->prepare()` wraps any interpolation, OR
- Identifiers (table / column names) come from a static allowlist (e.g. `post_type_exists( $type )` then interpolation), OR
- Value is an integer cast via `absint()` / `(int)` (low-risk, but flag as fragile).

**Verify before flagging:** `false-positive-traps.md` §1. Don't flag `esc_sql()`-wrapped interpolations that go through an allowlist.

### 5.2 `prepare()` misuse

**Bad:** `$wpdb->prepare( "SELECT * FROM $table WHERE id = $id" )` — interpolation happens before `prepare()` sees it.
**Bad:** `$wpdb->prepare( "SELECT * FROM %s WHERE id = %d", $table, $id )` — `%s` quotes table name, breaking the query and not actually escaping it as an identifier.

Table / column names: interpolate from an allowlisted constant (`$wpdb->prefix . 'foo'`), never from `prepare()`.

### 5.3 LIKE wildcards

**Bad:** `$wpdb->prepare( "WHERE name LIKE '%$user_input%'", ... )`.
**OK:** `$like = '%' . $wpdb->esc_like( $user_input ) . '%'; $wpdb->prepare( "WHERE name LIKE %s", $like );`

### 5.4 `IN ()` lists

**Bad:** `"WHERE ID IN (" . implode( ',', $_POST['ids'] ) . ")"`, also when wrapped in `prepare()` afterwards.
**OK:** one placeholder per value, values passed as an array: `$wpdb->prepare( "WHERE ID IN (" . implode( ',', array_fill( 0, count( $ids ), '%d' ) ) . ")", $ids )`. `prepare()` accepts the values as one array argument. An `array_map( 'absint', $ids )` before `implode()` is acceptable for integer lists.

### 5.5 The `%i` identifier placeholder

**OK** from WordPress 6.2: `$wpdb->prepare( "SELECT * FROM %i WHERE id = %d", $table, $id )`. Since `%i` is not a placeholder before 6.2, the plugin's `Requires at least` header must be 6.2 or later, and a lower value is a **Medium** compatibility finding.

**Detect:**
```bash
grep -RnE "prepare\s*\(.*%i" --include="*.php" .
```

---

## 6. File Operations

### 6.1 Path traversal

**Detect:**
```bash
grep -RnE "(file_get_contents|file_put_contents|fopen|unlink|copy|rename|include|require|readfile)\(" --include="*.php" .
```

User-controlled path components → traversal risk. Mitigate with:
- `realpath()` + prefix check against the allowed base directory.
- `basename()` if only the filename is user-controlled.
- Reject paths containing `..`, NUL, or absolute paths.

### 6.2 Arbitrary file upload

**Detect:**
```bash
grep -RnE "(move_uploaded_file|wp_handle_upload|wp_upload_bits|media_handle_upload)\(" --include="*.php" .
```

Confirm:
- MIME type allowlist (not denylist).
- The upload goes through `wp_handle_upload()` / `media_handle_upload()`, or the handler calls `wp_check_filetype_and_ext()`. It checks the file name and its real MIME type against the allowed types. It does not decide whether an allowed type is safe to serve, so the allowed list itself is part of the audit.
- Stored outside webroot OR `.htaccess`-protected / served via PHP with `Content-Disposition: attachment`.
- File size limits.

**Widened type lists.** An `upload_mimes` filter that adds `svg`, `html`, `htm`, `xml`, `js`, `phtml`, `phar` or any PHP-executable extension changes what uploaders can store, and SVG and HTML files run script when opened from the site's origin. Find the lowest role that can upload a widened type. Core gives `upload_files` to Author, Editor and Administrator, and removes `htm|html` and `js` from the list for users without `unfiltered_html` (`get_allowed_mime_types()`). A widened type that an Author can store is a Contributor-or-Author row in the Rating by role table (**High**); a filter that applies only to roles holding `unfiltered_html` is not a finding.

```bash
grep -RnE "add_filter\(\s*['\"](upload_mimes|wp_check_filetype_and_ext|mime_types)['\"]" --include="*.php" .
```

### 6.3 Arbitrary file read

Endpoints that serve file contents → confirm path is constrained. Never accept full paths or template names without an allowlist.

### 6.4 Archive extraction

Import, backup-restore and "upload a package" features extract archives. Two risks:

- **Entry names with `../` (zip slip).** Core's `unzip_file()` skips entries that fail `validate_file()`. Plugin code that loops over entries and writes each one by name (`$zip->getNameIndex()`, `$zip->statIndex()`, then `file_put_contents( $dir . $name, ... )`) must reject `..` and absolute paths itself. `basename()` on the whole path is not containment for a path that is joined to a directory later.
- **Executable files in a web-served folder.** An archive extracted under `wp-content/uploads/` that contains a `.php` file is code execution if the server runs PHP there. Check which extensions the extraction keeps and where it writes.

```bash
grep -RnE "(ZipArchive|unzip_file|PharData|->extractTo\(|getNameIndex|statIndex)" --include="*.php" .
```

**Severity:** extraction of an uploaded archive into a web-served folder with no extension allowlist: **Critical** at the uploading role's reach. Path escape from entry names: **High** or **Critical** depending on what can be overwritten.

---

## 7. HTTP Egress (SSRF)

**Detect:**
```bash
grep -RnE "wp_remote_(get|post|head|request)\(" --include="*.php" .
```

If URL is user-controlled:
- Use `wp_safe_remote_get()` / `wp_safe_remote_post()` / `wp_safe_remote_request()`. They set `reject_unsafe_urls`, which runs the URL through `wp_http_validate_url()` and rejects local and private addresses.
- Validate host against an allowlist.
- Reject internal IPs (`127.0.0.0/8`, `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `169.254.0.0/16`, `::1`, `fc00::/7`).
- Set a timeout (`'timeout' => 10`).
- Don't forward auth headers to attacker-controlled hosts.

---

## 8. Deserialization (Object Injection)

**Detect:**
```bash
grep -RnE "(^|[^a-zA-Z_])unserialize\(" --include="*.php" .
grep -RnE "maybe_unserialize\(" --include="*.php" .
```

`maybe_unserialize()` on `get_post_meta()` / `get_user_meta()` / `get_option()` values is usually safe (stored by the plugin). Dangerous when:
- The meta key is user-writable via REST / AJAX without sanitization.
- Reading meta written by another plugin / theme without knowing its shape.
- Deserializing data fetched from external HTTP.

Prefer `json_decode()` for new code; document any new `unserialize()` callsite.

On PHP versions below 8.0, file functions (`file_exists()`, `is_file()`, `filesize()`, `fopen()` and others) on a path that starts with `phar://` unserialize the archive's metadata. Flag a user-controlled path reaching a file function only when the plugin supports PHP 7.x (`Requires PHP`); PHP 8.0 stopped unserializing phar metadata automatically.

---

## 9. Cryptography & Secrets

### 9.1 Hardcoded secrets in source

```bash
bash scripts/find-secrets.sh <plugin-dir> <out-dir>    # tree + git history; locations and masked values only
```

It covers cloud keys, private keys, DB and SMTP credentials, WordPress keys and salts, credentials in URLs, licence keys and generic assignments, in tracked files and in git history (a key committed and later removed is still exposed). A plugin downloaded as a zip has no history; the script says so and scans the files. Classify each hit with the project skill's `secrets-scan.md` §1 (secret or public identifier).

- Hardcoded API keys / passwords / tokens in PHP / JS / config files.
- Encryption with `mcrypt_*` (removed in PHP 7.2) or hand-rolled AES.
- Token comparison with `==` / `===` instead of `hash_equals()` (timing attack).
- `wp_generate_password()` for passwords (OK); `wp_generate_uuid4()` / `random_bytes()` for security tokens.

### 9.2 Stored credentials — plaintext / autoloaded / form-visible

Third-party API keys / OAuth secrets / SMTP passwords stored in `wp_options` or post meta. Every one of these checks is a separate finding:

| Issue | Detect | Severity |
|---|---|---|
| Stored in plaintext (no encryption / signed-blob) | `grep -RnE "(update_option|add_option)\(\s*['\"](.*?(api[_-]?key\|secret\|password\|token).*?)['\"]" --include="*.php" .` | **High** (database backup / DB-read access / errant `get_option` exposure) |
| Stored with autoload=yes (default for `update_option`) | `wp option list --autoload=yes --format=csv \| grep -iE "(api[_-]?key\|secret\|token\|password)"` (on a live install) | **Medium** (loaded into memory on every request, broader exposure surface) |
| Form input rendered as `<input type="text">` instead of `type="password"` | Read settings page render code; look for `type="text"` near `api_key` / `secret` field IDs | **Medium** (shoulder-surfing, plain-text in clipboard / dev tools / screen sharing) |
| Logged via `error_log` / `wp_send_json` on error | `grep -RnE "(error_log\|wp_send_json)" --include="*.php" .` then look for adjacent secret variables | **High** if log files are public-readable; **Medium** otherwise |
| Returned in REST/AJAX response payloads (even partial) | Trace response shape — does it echo back the stored option? | **High** |
| Sensitive personal data (access tokens, financial, health or government-ID data) stored in plaintext in custom tables, user meta or options | Read the schema and the write paths (`$wpdb->insert`, `update_user_meta`, `update_option`) for those fields | **High**; **Critical** when a finding elsewhere exposes the table or the data is login credentials. Lower the residual risk in the rationale when the owner confirms database or disk encryption at rest. |

**Fix patterns:**
- Mark sensitive options `autoload=no`: `add_option( $key, $value, '', 'no' )` (note: changing autoload on an existing option requires `update_option` with explicit autoload param on WP 6.4+, or `wp_set_option_autoload` API on 6.6+).
- For settings forms, use `type="password"` (mask) with a separate "reveal" button if the admin needs to verify the stored value. Better: don't echo the stored secret back to the form at all — show a masked placeholder; only update if the user types a new value.
- Encrypted-at-rest: use a server-side secret (defined as a `wp-config.php` constant, e.g. `MY_PLUGIN_ENCRYPTION_KEY`) + `sodium_crypto_secretbox` for symmetric encryption. Avoid hand-rolled AES.

### 9.3 Secrets in user-facing error messages

```bash
grep -RnE "(echo|print|die|wp_die|wp_send_json_error)\(.*?\\\$.*?(api_key|secret|token|password)" --include="*.php" .
```

Stack traces, debug strings, or "API returned X" messages that include the credential. Even partial leaks ("first 4 chars match") help an attacker.

---

## 10. Cross-Site Scripting (Beyond Section 4)

- `the_title()` does not escape: its filters texturize and convert characters, they do not neutralize markup. Where post titles are low-trust (contributors, imported content), use `echo esc_html( get_the_title() )`, and `the_title_attribute()` or `esc_attr( get_the_title() )` inside an attribute such as `<input value="">`. See `false-positive-traps.md` §3.
- `wp_localize_script()` JSON-encodes values; safe for inline JS.
- Inline `onclick="..."` with PHP interpolation → `esc_js()` + `esc_attr()` double-escape minefield. Prefer event listeners.
- Stored XSS in user-editable fields rendered without `esc_html()` / `wp_kses_post()`.

---

## 11. Error Response & Information Disclosure

How an endpoint fails matters as much as how it succeeds.

### 11.1 Hard `die()` / `exit()` mid-AJAX or mid-REST

```bash
grep -RnE "\b(die|exit)\(" --include="*.php" . | grep -v "wp_die"
```

For each `die()` / `exit()` inside an AJAX or REST callback:

| Pattern | Issue |
|---|---|
| `die("error")` in `wp_ajax_*` callback | Returns `text/html` body instead of JSON. Breaks `wp_send_json_*` contract; downstream JS receives unparseable response. Plaintext content may leak internal state ("DB connection lost", record IDs, path fragments). |
| `exit;` after `wp_send_json_*` | Redundant (helpers call `wp_die` internally) and confuses readers. |
| `die( $exception->getMessage() )` | Echoes exception text — may leak file paths, query fragments, DB errors. |

**Fix:** use `wp_send_json_error( [ 'code' => 'no_order', 'message' => __('Order not found', 'plugin') ] )` and let WP handle status code + content-type.

### 11.2 Verbose error responses

| Issue | Detect |
|---|---|
| Exception messages echoed verbatim | `grep -RnE "(echo \|wp_send_json_error\()\\\$e->getMessage" --include="*.php" .` |
| SQL errors surfaced (`$wpdb->last_error` returned to client) | `grep -RnE "\\\$wpdb->last_error" --include="*.php" .` |
| Stack traces in production responses | `grep -RnE "(getTraceAsString\|debug_backtrace)" --include="*.php" .` |
| File paths in error strings | Visual inspection of error messages |

**Fix:** generic user-facing message + detailed log (`error_log` / Monolog) for developers.

### 11.3 Debug / development leftovers

- `error_reporting()` / `ini_set('display_errors', ...)` in production code — info disclosure.
- `phpinfo()` / `var_dump()` / `print_r()` left behind in any execution path.
- Debug routes / endpoints registered without conditional gate (`WP_DEBUG`, `defined('SCRIPT_DEBUG')`).
- `console.log()` of sensitive data in shipped JS.

---

## 12. Direct File Access

Every PHP file must guard against direct browser request. Without the guard, a misconfigured webserver, an exposed `wp-content/plugins/` index, or a directory traversal elsewhere can serve raw PHP for execution outside the WP context — leaking source, throwing fatals that disclose paths, or running code that assumes WP has booted.

```bash
# Files containing PHP code but no ABSPATH check
for f in $(find . -name "*.php" -not -path "*/vendor/*" -not -path "*/node_modules/*"); do
  if ! grep -q "ABSPATH\|WP_INC\|WP_USE_THEMES" "$f"; then
    echo "$f"
  fi
done
```

**Required guard:**
```php
defined( 'ABSPATH' ) || exit;
```

**Severity:**
- Templates (`templates/*.php`) and stand-alone callbacks: **Medium** — defense-in-depth; direct access typically harmless but the discipline matters.
- Files containing destructive logic (queries, file ops) reachable without the guard: **High**.
- Files with credentials / API calls hard-coded: **High** / **Critical** depending on what's exposed.

**Exceptions:** pure class files in PSR-4 autoload aren't reachable directly because they have no executable top-level code — still good practice but lower priority.

---

## 13. Misc

- **`extract()`** on user input → variable injection. Same for **`parse_str()`** without its second argument (PHP 7 only; PHP 8 requires the result array).
- **XML parsing.** libxml does not load external entities by default. XXE needs code that enables it: `LIBXML_NOENT` or `LIBXML_DTDLOAD` passed to `simplexml_load_string()` / `DOMDocument::loadXML()`, or `libxml_disable_entity_loader( false )`. Grep those flags; without them, untrusted XML is not an XXE finding.
- **`call_user_func()` / `call_user_func_array()`** with user-controlled callable → arbitrary function call.
- **Code-execution sinks** — `eval()`, `assert()` with a string argument, `create_function()` (removed in PHP 8), `preg_replace()` with the `/e` modifier (removed in PHP 7), and the shell family: `exec`, `shell_exec`, `system`, `passthru`, `proc_open`, `popen`, backticks. WPCS reports them through `Squiz.PHP.Eval` and `WordPress.PHP.DiscouragedPHPFunctions` (group `system_calls`), so the tool scan usually lists them already.

  ```bash
  grep -RnE "\b(eval|assert|create_function|exec|shell_exec|system|passthru|proc_open|popen)\s*\(" --include="*.php" .
  grep -RnE "preg_replace\s*\(\s*['\"]/.*/[a-zA-Z]*e[a-zA-Z]*['\"]" --include="*.php" .   # /e with a / delimiter; read other delimiters by hand
  grep -RnE "\`[^\`]*\\\$" --include="*.php" .   # backticks that interpolate a variable
  ```

  Trace each argument to its source. A constant string or a value built only from plugin constants is Info at most (note it for the wp.org review if the plugin ships there). Any request, cookie, option or meta value reaching the argument is code execution: rate it by who can write that value, per the Subscriber-exploitable rule. Fix: remove the call; for a shell command that must stay, pick the command from a fixed allowlist and pass every argument through `escapeshellarg()`.
- **Misspelled filenames that WP relies on** — e.g. `unistall.php` instead of `uninstall.php` → uninstall hook never fires → orphaned options / tables (call out as **Low** if no destructive logic; **Medium** if cleanup code is in there but unreachable; **High** if uninstall is supposed to remove credentials and they remain).
- **Misspelled constants** — e.g. `WP_UNISTALL_PLUGIN` vs `WP_UNINSTALL_PLUGIN` → guard never triggers. Same severity logic.

---

## 14. Personal data without exporters or erasers

Code that stores personal data (form entries, contact details, IP addresses, order or booking details, user meta beyond core's own fields, custom tables, files under uploads) should let the site answer export and erasure requests through WordPress's privacy tools.

```bash
grep -RnE "wp_privacy_personal_data_(exporters|erasers)" --include="*.php" .
grep -RnE "(\$wpdb->insert|update_user_meta|add_user_meta|update_post_meta|fputcsv|file_put_contents)\(" --include="*.php" . | grep -iE "email|phone|ip|address|name|user_agent" | head -20
```

**Severity.** **Low** when personal data is stored and neither filter is registered; **Info** when the data is incidental. Higher only when the owner confirms a compliance scope (GDPR, CCPA and similar) that makes erasure a requirement. How long the data is kept is often an owner call: mark the finding `[DECISION]` with the retention question and the current default (kept forever).

**Fix.** Register an exporter and an eraser for each data type (`wp_privacy_personal_data_exporters`, `wp_privacy_personal_data_erasers`), and add a retention setting or scheduled cleanup where the owner wants one.

---

## 15. Open redirects and host header trust

**What.** `wp_redirect()` and `header( 'Location: ...' )` with a target from the request (`redirect_to`, `return_url`, `next`) or from stored data send the visitor anywhere. `wp_safe_redirect()` passes the target to `wp_validate_redirect()`. When the host is not allowed, the redirect goes to `admin_url()` (the `wp_safe_redirect_fallback` filter can change that). The `allowed_redirect_hosts` filter sets the allowed hosts. `$_SERVER['HTTP_HOST']` or `SERVER_NAME` used to build links, canonical URLs or redirects lets a forged `Host` header change the output, and a page cache can store that and serve it to everyone.

**Detect:**
```bash
grep -RnE "wp_redirect\(|header\(\s*['\"]Location" --include="*.php" .
grep -RnE "add_filter\(\s*['\"]allowed_redirect_hosts['\"]" --include="*.php" .
grep -RnE "\\\$_SERVER\[\s*['\"](HTTP_HOST|SERVER_NAME|HTTP_X_FORWARDED_HOST)['\"]" --include="*.php" .
```

**Verify.** Trace each redirect target to its source. An `allowed_redirect_hosts` callback that adds a host stored in an option gives the redirect target to whoever can write that option, so rate it by the role that writes the option. For host-header use, ask whether a page cache or CDN sits in front before rating.

**Severity.** Open redirect from a request parameter: **Medium**, **High** after a login or OAuth flow (it can forward a token or a session to the attacker). Host header reflected into cached output: **Medium**, **High** when it feeds password-reset or login links. Redirect target that only an administrator can set: **Low**.

**Fix.** `wp_safe_redirect( $url ); exit;`, add only fixed, known hosts to `allowed_redirect_hosts`, and build URLs from `home_url()` / `admin_url()`.

---

## 16. Block editor and editor-side sinks

**What.** One question sets the severity of every block sink: **which role writes the value that reaches this output?** Block attributes, post meta and REST responses can all be written by a role below the one that views the result. Answer it from the capability that gates the write, and rate it with the Rating by role table at the top of this file.

**Render files.** A dynamic block (`"render": "file:./render.php"` or `render_callback`) receives `$attributes` from the block comment in post content, so any user who can edit the post can set any value, whatever the editor UI allows. For users without `unfiltered_html`, core runs attribute strings through `wp_kses()` at save. That strips tags. It does not make a value safe inside an HTML attribute, a URL or a `style` value. `get_block_wrapper_attributes( $extra )` escapes values but not keys. Check every `$attributes` value in the render file for escaping that fits its output context.

**Editor-side HTML.** `RawHTML` and `dangerouslySetInnerHTML` insert a string as HTML in the editor, so a value written by a lower role runs for the Editor or Administrator who opens the post.

**Style values.** A colour, size or URL written into `style=""` with only `esc_attr()` can carry extra CSS declarations, so validate it with `sanitize_hex_color()`, an allowlist or `safecss_filter_attr()`.

**Detect:**
```bash
grep -RnE "\"render\"\s*:" --include="block.json" .
grep -RnE "render_callback|\\\$attributes\[|\\\$block->context\[" --include="*.php" .
grep -RnE "RawHTML|dangerouslySetInnerHTML|innerHTML\s*=" --include="*.js" --include="*.jsx" --include="*.ts" --include="*.tsx" .
grep -RnE "style=['\"][^'\"]*<\?php" --include="*.php" .
```

Read source files (`src/`), not only `build/` output. Check `block.json` attribute types and `enum`: core validates the type when it parses the block, but a `string` attribute accepts any string.

**Severity.** From the Rating by role table, by the lowest role that writes the value: an unescaped attribute in render output is stored XSS by that role, and so is editor-side HTML insertion of a value that role writes. A style value follows the same row.

**Fix.** Escape every attribute at output for its context (`esc_html()`, `esc_attr()`, `esc_url()`), keep wrapper-attribute keys literal, and render editor-side strings as text, or through `wp.dom.safeHTML()` when markup is required.

---

## 17. Multisite

A per-site Administrator holds `manage_options` but not the network capabilities or `unfiltered_html`, so a network-wide action behind `manage_options` (for example a "clear caches on every site" button) hands it to every site admin.

```bash
grep -RnE "switch_to_blog\(|restore_current_blog\(" --include="*.php" .
grep -RnE "manage_network(_options|_plugins)?|is_super_admin\(|update_site_option\(" --include="*.php" .
```

**Severity.** A network action gated by `manage_options` is **High**. A `switch_to_blog()` with an ID from the request needs a capability check on the target site (`current_user_can_for_site()`, WordPress 6.7 and later) and a `restore_current_blog()` on every path.

---

## 18. Cross-origin requests

A plugin that sends its own `Access-Control-Allow-Origin` and `Access-Control-Allow-Credentials` headers on an admin-ajax or download endpoint does not get the protection core's REST API has: there, a cookie request without a valid `wp_rest` nonce runs as logged out.

```bash
grep -RnE "Access-Control-Allow-(Origin|Credentials)" --include="*.php" .
grep -RnE "add_filter\(\s*['\"](rest_pre_serve_request|allowed_http_origins|http_origin)['\"]" --include="*.php" .
```

**Severity.** The request `Origin` reflected with credentials on an endpoint that returns private data: **High**. On public data: not a finding. **Fix.** A fixed allowlist of origins.

---

## Verification reminder

Every finding goes through `false-positive-traps.md` before being written to the report. The four worst FP categories — SQLi, missing nonce, missing escape, missing sanitize — have explicit procedures there.
