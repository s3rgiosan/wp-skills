# Theme audit: Acme Agency 1.4.0

## TL;DR

**Overall:** The plugin is safe to keep running once two problems are fixed; neither needs the site taken offline.

**What needs attention now**
- Anyone on the internet, without logging in, can see the titles of unpublished and private events.
- A settings screen can be changed by tricking a logged-in administrator into clicking a crafted link.

**What is in good shape**
- Event data is stored and read safely: no way was found to inject database commands.
- Visitor input shown on event pages is cleaned before display.

**Recommended next steps**
1. Restrict the public event search to published events.
2. Add the missing request check to the settings screen.
3. Re-test both after the change, then schedule the smaller clean-ups.

**At a glance:** 0 critical · 2 high · 2 medium · 1 low · 1 info; the most serious issues are in the public event search and the settings screen.

**Verdict:** GO WITH FIXES
**Counts:** 🔴 0 critical · 🟠 2 high · 🟡 2 medium · 🟢 1 low · ⚪ 1 info
**Top 3 to fix first:**
1. `includes/rest/Search.php:46` — Unauthenticated search returns private event titles
2. `admin/Settings.php:30` — Settings form has no nonce
3. `includes/Query.php:88` — Uncached query on every page load
**Decisions needed from the owner:** 1 — see § Decisions needed from the owner

---

## Summary

| Finding | Area | Category | Recommendation | Priority |
|---|---|---|---|---|
| H1 · Unauthenticated search returns private event titles | REST | security | Require `edit_posts` in the route's `permission_callback` | High |
| H2 · Settings form has no nonce | admin | security | Add `check_admin_referer()` to the save handler | High |
| M1 · Uncached query on every page load | front end | performance | Cache the result in a transient | Medium |
| M2 · Past events stay public after they end | front end | security | Owner decides | Medium |
| L1 · Text domain loaded after init | i18n | standards | Load it on `init` | Low |
| I1 · No PHPStan configuration | tooling | standards | Add a baseline | Info |

---

## Scope

- **Theme shape:** block theme, no parent

- **Source:** local path at commit `a1b2c3d`
- **Plugin version:** 2.3.0
- **Tools run:** PHPCS (WPCS): yes, 4 errors · PHPStan: no
- **Sections audited:** auth/authz ✓ · nonces ✓ · SQLi ✓

---

## Findings

### 🔴 Critical
None.

### 🟠 HIGH — H1: `includes/rest/Search.php:46` — Unauthenticated search returns private event titles

**Severity rationale.** Network-reachable without login; discloses unpublished titles.

**Description.** The route uses `__return_true` as its `permission_callback`.

**Verified.** Read `includes/rest/Search.php:42-87`. Independently re-checked in source.

**Fix.** Require `edit_posts`.

### 🟠 HIGH — H2: `admin/Settings.php:30` — Settings form has no nonce

**Severity rationale.** CSRF on an administrator action.

**Verified.** Read `admin/Settings.php:20-60`. Independently re-checked in source.

**Fix.** Add `check_admin_referer( 'acme_events_settings' )`.

### 🟡 MEDIUM — M1: `includes/Query.php:88` — Uncached query on every page load

**Verified.** Read `includes/Query.php:80-95`. Traced in source (single review).

**Fix.** Cache the result.

### 🟡 MEDIUM — M2: `includes/Visibility.php:12` — Past events stay public after they end [DECISION]

> **[DECISION] Needs a decision from the owner.** Should past events be hidden from the archive? Default if unanswered: they stay public.

**Verified.** Read `includes/Visibility.php:10-20`. Traced in source (single review).

### 🟢 LOW — L1: `acme-events.php:12` — Text domain loaded after init

**Verified.** Read `acme-events.php:10-14`.

**Fix.** Load the text domain on `init`.

### ⚪ INFO — I1: No PHPStan configuration

**Verified.** No `phpstan.neon` in the plugin root.

---

## Verified false (appendix)

- `includes/Admin/List.php:88` — IN clause looked injectable; the values come from a fixed allowlist.

---

## Decisions needed from the owner

| | Question | Default if unanswered | Consequence / blocks |
|---|---|---|---|
| **M2** | Hide past events from the archive? | They stay public. | Free-standing. |

---

## Recommendation

GO WITH FIXES: H1 and H2 drive the verdict.

## Sources

- Code: local checkout at commit `a1b2c3d`.

## Tooling output

- PHPCS 3.10: 4 errors, 9 warnings

## Audit metadata

- Date: 2026-05-29
- Confidence: high
