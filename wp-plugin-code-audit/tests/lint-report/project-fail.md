# Project security audit: Acme Corp marketing site

## TL;DR

**Overall:** The site should not stay as it is: one problem needs containment today, and it can be contained without taking the site offline.

**What needs attention now**
- Anyone on the internet, without logging in, can read the site's private configuration through an add-on that shows image sliders.
- A backup of the site's settings can be downloaded by anyone from the public site.
- Logged-in subscribers can download every form submission.

**What is in good shape**
- WordPress itself is on a supported, up-to-date version.
- Production files match the repository and the official WordPress release.

**Recommended next steps**
1. Block the vulnerable slider path at the edge today.
2. Remove the settings backup from the public site and replace the mail service key.
3. Restrict the form export to administrators.

**At a glance:** 1 critical · 2 high · 0 medium · 1 low · 0 info; the most serious issues are in a third-party slider add-on and in what the deploy publishes.

**Verdict (production as deployed):** NO-GO
**Counts:** 🔴 1 critical · 🟠 2 high · 🟡 0 medium · 🟢 1 low · ⚪ 0 info
**By area:** General 2 · Plugins 3 (custom 2, committed third-party 1, managed third-party 0) · Themes 0
**Top 3 to fix first:**
1. `P-acme-slider-pro-C1` unauthenticated file read through the preview route (committed third-party)
2. `G-H1` environment backup served from the webroot (general)
3. `P-acme-forms-H1` subscriber-readable entries export (custom)

## Summary

The committed slider carries an unauthenticated file read with no vendor fix. NO-GO until `P-acme-slider-pro-C1` is mitigated.

| Area | 🔴 | 🟠 | 🟡 | 🟢 | ⚪ |
|---|---|---|---|---|---|
| General / codebase | 0 | 1 | 0 | 0 | 0 |
| Plugins: custom | 0 | 1 | 0 | 1 | 0 |

| Finding | Area | Category | Recommendation | Priority |
|---|---|---|---|---|
| `P-acme-slider-pro-C1` · Unauthenticated file read through the preview route | Plugins: committed third-party | security | Block the route at the edge | Critical |
| `G-H1` · Environment backup served from the webroot | General | security | Exclude the file from the deploy; rotate the key | High |
| `P-acme-forms-H1` · Subscriber-readable entries export | Plugins: custom | security | Require `manage_options` on the export route | High |
| `P-acme-forms-L1` · Text domain loaded after init | Plugins: custom | standards | Load the text domain on `init` | Low |

## General / codebase

### Deploy, CI and exposure

### 🟠 HIGH — G-H1: `.distignore` — Environment backup served from the webroot

**Severity rationale.** Unauthenticated download of a live API key for the mail service.

**Verified.** Read `bin/deploy.sh:10-20` and `.distignore`. Evidence: independently re-checked in source.

**Fix.** Add `.env*` to `.distignore`; rotate the key (`MAIL_API_KEY`, `a1b2…`).

## Plugins

### Committed third-party plugins

#### acme-slider-pro

### 🔴 CRITICAL — P-acme-slider-pro-C1: `includes/Preview.php:60` — Unauthenticated file read through the preview route

**Verified.** Read `includes/Preview.php:40-80`. Evidence: traced in source (single review).

**Fix.** Block `/wp-json/acme-slider/v1/preview` at the edge until a fixed version exists.

## Themes

No theme findings.

### 🟢 LOW — P-acme-forms-L1: `acme-forms.php:12` — Text domain loaded after init

**Evidence.** Duplicate summary.

## Decisions needed from the owner

| | Question | Default | Blocks |
|---|---|---|---|

## Recommendation

NO-GO until the slider route is blocked, per the phase 6 check.

## Appendix A: Component inventory

## Appendix B: Checked and clean

## Appendix C: Verified false

## Appendix D: Open questions for production

## Appendix E: Sources

## Appendix F: Notes

## Annex 1: acme-forms (plugin)

### Findings

### 🟠 HIGH — P-acme-forms-H1: `includes/rest/Entries.php:40` — Subscriber-readable entries export

**Evidence.** Read `includes/rest/Entries.php:30-60`. Evidence: independently re-checked in source.
**Fix.** Require `manage_options` in the `permission_callback`.

### 🟢 LOW — P-acme-forms-L1: `acme-forms.php:12` — Text domain loaded after init

**Evidence.** Read `acme-forms.php:10-14`. Evidence: traced in source (single review).
**Fix.** Load the text domain on `init`.
