# Security Reproduction

How to prove a security finding on a local site. Read it when the Reproduce phase runs (`shared-conventions.md` → Reproduce). The theme audit uses it unchanged.

Reproduction runs only on a disposable local site that the owner provides or approves (DDEV, Lando, a local container or similar). Never send a request to staging or production, and never follow a redirect off the local host. With an approved site, prove every Critical and High finding. Prove a Medium when the owner asks.

---

## When a result counts

A probe can give a wrong answer for three reasons: the site ran other code, the request ran as another user, or you looked for the effect in the wrong place. The three sections below rule each one out. A result counts only when it carries two pieces of evidence:

- **It was able to succeed.** A twin request, sent through the same path by a role the code allows, produces the effect. When the twin also fails, the setup is at fault: fix it and run both again.
- **Its code path ran.** The sink log (below) holds the probe's marker, so the request reached the code the finding names.

A failed probe without both is no evidence about the finding. After any change to the environment (permalinks, caches, a rebuilt copy), run the probe and its twin again.

---

## Wrong code

- **The copy the site runs.** Confirm that the plugin on the site is the copy you read (version header, file modification time) and that it is active on the site you probe.
- **An older checkout.** A tag checked out for the run lacks Composer dependencies and built assets. Install and build in that copy before probing, or the plugin fails for reasons unrelated to the finding.
- **Routing.** With plain permalinks, `/wp-json/...` is not routed. Set pretty permalinks, or call routes as `/?rest_route=/acme/v1/items`.
- **Admin-only loading.** Code loaded behind `is_admin()` does not load in WP-CLI or on front-end requests. Probe it through an admin screen in a browser session, or through `admin-ajax.php`.
- **Caches.** Object and page caches can serve a response from before a change. Flush them between runs.

---

## Wrong identity

Create one test user per role you probe (Subscriber, Contributor, Author, Editor, Administrator, plus any role the plugin adds), with fabricated names.

| Endpoint | How the probe authenticates |
|---|---|
| REST | An Application Password for the test user, sent as HTTP Basic auth. Core accepts Application Passwords only on REST and XML-RPC requests, and only over HTTPS unless the site's environment type is `local`. |
| `admin-ajax.php`, `admin-post.php`, admin pages | A login session (cookie jar from `wp-login.php`) and a nonce read from a page the plugin renders for that user, often its localized script object. |
| XML-RPC | The test user's credentials in the method call. |

A nonce verifies only for the session it was created in. A nonce from `wp eval` or another WP-CLI call belongs to no browser session and fails; read it from the page instead.

`admin-ajax.php` answers before the handler's own checks run in two cases. `0` with HTTP 400 means no handler is registered for that action and login state. `-1` with HTTP 403 means `check_ajax_referer()` failed. Neither reply tells you anything about the handler's capability check.

Prove a low-role write as that user, over HTTP, through the path a real user takes. A WP-CLI fixture shows only that the value can be stored.

---

## Wrong place to look

### The sink log

Leave the audited code unchanged. Put a small must-use plugin in the local site's own `wp-content/mu-plugins/` (never in the audited tree), and log through the core hooks the sink passes through. Give every payload a unique marker (for example `acme-probe-7`) and log only lines that contain it.

| Sink | Core hook |
|---|---|
| SQL | `query` filter (`wpdb::query()`): the query text |
| Outbound HTTP | `pre_http_request` filter: the URL; return `false` so the request continues |
| Redirect | `wp_redirect` filter: the location |
| Mail | `wp_mail` filter: the recipients and subject |
| Rendered HTML | an output buffer started on `template_redirect` (front end) or `admin_init` (admin), searched on `shutdown` |

```php
<?php
// wp-content/mu-plugins/acme-probe-log.php on the local site only. Listed in the run ledger.
add_filter( 'query', function ( $sql ) {
	if ( str_contains( $sql, 'acme-probe-7' ) ) {
		error_log( 'acme-probe query: ' . $sql );
	}
	return $sql;
} );
```

### Where each class shows its effect

Send each probe as a visitor first, then as the lowest role the finding names. The twin runs as a role the code allows.

| Class | Send | Look at |
|---|---|---|
| Missing capability | The legitimate request, as the lower role | The side effect in the database, not the response |
| CSRF | The request with no nonce, then with a nonce for another action | The side effect in the database |
| Role or capability write | The profile, registration or settings request with an added `role` field or roles meta key, as the lower role | `wp user get <id> --field=roles` and the user's capabilities meta, read after the request |
| SQL injection | A time delay (`SLEEP(5)`) against a baseline request, with the marker in the payload | The delay on every run, and the marker in the `query` log |
| Stored XSS | The payload saved as the low role; the page opened as a higher role in a browser | The script running in the higher role's session |
| Reflected XSS | A crafted link opened in a logged-in browser | The script running |
| SSRF | A URL that points at a local listener the probe controls | The listener's log |
| File read or traversal | A path outside the allowed folder, such as `wp-config.php` | The file content in the response |
| XML-RPC write | `wp.newPost` or the plugin's method, as the low role | The stored value, read back from the database |

---

## Recording

Each Critical and High finding gets one line:

- `**Reproduced.**` The users and roles, the requests, the payload, the twin, and what was observed. Fabricated values only.
- `**Not reproduced.**` The reason: no approved local site, the owner declined, or the probe could not reach the sink. The finding stays as traced in source, and the report's Scope line lists it (`shared-conventions.md` → Reproduce).

A probe that failed for an environment reason never downgrades a finding.

---

## Run ledger

Start a ledger in the working directory, outside the audited tree, before the first change to the site. Add a line at the moment you create anything: what it is, its identifier, and the command that removes it. Never write a password or a cookie value in the ledger.

```text
mu-plugin  wp-content/mu-plugins/acme-probe-log.php      rm wp-content/mu-plugins/acme-probe-log.php
user       101 probe-subscriber                           wp user delete 101 --yes
app-pass   102 probe-author, name "probe"                 wp user application-password delete 102 <uuid>
post       103 fixture                                    wp post delete 103 --force
file       <work>/jar-subscriber.txt                      rm <work>/jar-subscriber.txt
session    browser tab logged in as 101                   log out, close the tab
```

Before the report is written, work through the ledger from the last line to the first. Run each removal command, check that the item is gone, and mark the line. The run is finished when every line is marked and `git status --porcelain` in the audited tree prints nothing. Then delete the ledger.
