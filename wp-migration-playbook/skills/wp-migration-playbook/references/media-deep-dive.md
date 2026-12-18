# Media Migration — Deep Dive

Media is the hardest part of a WordPress migration. Run the image-discovery and external-CDN queries in `pre-flight-sql.md` before designing anything here. For recovery after attachments were wrongly deleted, see `media-recovery-checklist.md`.

---

## Five sub-problems

A complete media migration lands all five. Missing any one breaks the site quietly.

| Sub-problem | Pattern |
|---|---|
| **Files on disk** | Cloud sources fetched by URL (`source_url` from REST or `guid` from DB); local sources copied via rsync / tarball / SCP |
| **`wp_posts.ID` preservation** | Direct `$wpdb->insert(['ID' => $legacy_id, ...])` |
| **`_wp_attached_file` postmeta** | Relative path under `uploads/` |
| **`_wp_attachment_metadata` postmeta** | `wp_generate_attachment_metadata()` regenerates the sizes array from the file on disk |
| **Inline references** | `wp-image-N`, `"id":N`, `_thumbnail_id`, ACF gallery rows must continue to resolve |

---

## ID preservation is load-bearing

Surviving content references attachments by ID — `wp-image-N` class, `"id":N` block attr, `_thumbnail_id`, ACF gallery numeric IDs. Rewriting every reference is intractable, so **the migration must put each attachment back at its original ID**.

WP normally lets MySQL autoincrement. Pass `ID` explicitly into the insert array to force it:

```php
$wpdb->insert( $wpdb->posts, [
    'ID'             => $legacy_id,    // explicit, not autoincrement
    'post_type'      => 'attachment',
    'post_status'    => 'inherit',
    'guid'           => $source_url,
    'post_mime_type' => $mime_type,
    // ...
] );
```

Since the IDs were deleted, the slots are free. MySQL's autoincrement counter tracks max-ever-issued, so future uploads stay above the restored range.

**Collision guard:** if a new attachment was uploaded after the migration and grabbed a since-deleted ID, the ID-preserving insert returns `false` (PRIMARY KEY collision). Log + skip — never silent-overwrite. The restorer must check the insert result on every row.

---

## The seven-source reference scanner

Before deleting any attachment, intersect its ID against a union of all reference sources in surviving content. Anything in the union is "in use" and must not be deleted; anything outside it is an orphan candidate.

| Reference pattern | Where it lives | Regex / SQL |
|---|---|---|
| `<img class="wp-image-N">` | `wp_posts.post_content` | `wp-image-(\d+)` |
| `"id":N` block attrs | `wp_posts.post_content` | `"id":\s*(\d+)` |
| `_thumbnail_id` | `wp_postmeta` | `meta_key='_thumbnail_id'` |
| ACF gallery / image fields | `wp_postmeta` | numeric `meta_value` matching attachment IDs |
| `[?&]attachment_id=N` | `wp_posts.post_content` | `[?&]attachment_id=(\d+)` |
| Filename match | `wp_postmeta._wp_attached_file` basename | substring match against `<img src>` basenames |
| Custom image-meta keys | `wp_postmeta` (`hero_image_id`, `og_image_id`, …) | enumerate per project |

Build a single function that returns the union set (the "in use" IDs). Run it against every "delete attachments" decision. The `_thumbnail_id`-only check is **not** sufficient — it misses block attrs, ACF galleries, and inline HTML.

> **The incident this prevents:** a Tier 3 DNM-delete bulk-deleted attachments flagged "do not migrate"; a large fraction were still referenced by surviving content. `wp_delete_post( $id, true )` calls `wp_delete_attachment()`, which deletes the file from disk — irrecoverable without backup. The intersect-before-delete guard is non-negotiable.

---

## Recovery when files are already gone

Two-tier strategy. Full step-by-step in `media-recovery-checklist.md`.

**Tier 1 — REST-based auto restore.** Query the legacy site:

```
GET <legacy-host>/wp-json/wp/v2/media/<id>
```

Returns `source_url`, `mime_type`, `slug`, `title`, `date`. HTTP-fetch the file from `source_url`, save under `wp-content/uploads/<year>/<month>/<basename>`, INSERT the `wp_posts` row at the original ID, set `_wp_attached_file`, regenerate metadata. Works for `post_status=publish` and `post_status=inherit` attachments.

**Tier 2 — manifest-driven registrar.** REST returns 401 for `post_status=private` attachments. The operator copies the files manually (rsync / scp / sftp) and feeds a CSV manifest:

```csv
id,relative_path,post_parent,post_title,post_name,post_mime_type
```

The registrar verifies the file exists, INSERTs at the explicit ID, regenerates metadata.

**Critical observation:** file URLs are public even when the post is private. WP only blocks via REST/frontend, not direct `/wp-content/uploads/...` access. `curl <source_url>` works without auth — only the REST *metadata* lookup needs the manifest fallback.

---

## Sideload for cross-CDN inline content

Inline `<img>` tags pointing at external CDNs (Cloudinary, Fastly, custom image hosts) need sideloading: download the file, insert as a local attachment, rewrite the inline `src`.

1. Discover unique external image hosts from `post_content` (see `pre-flight-sql.md` §9). Look past `<img src>`: CDN URLs also sit in `srcset`, inline `style="background-image:url(…)"`, block attributes (`"url":"…"`), links to the full-size file, and postmeta.
2. Normalize every URL to its original file, then dedupe (see **Size variants** below).
3. Plan the destination folders and check the per-folder file count (see **Upload folder** below).
4. For each unique original, sideload the file with a date, insert an attachment, record the new ID.
5. Rewrite every variant URL that pointed at that original to the new uploads URL.

**Upload folder:** with `uploads_use_yearmonth_folders` on, `wp_upload_dir( $time )` picks the `YYYY/MM` folder from the time it gets. `media_handle_sideload()` takes that time from `$post_data['post_date']`, then from the parent post's `post_date`, and falls back to `current_time( 'mysql' )`. `get_post( 0 )` falls back to the global `$post`, which is usually unset in a WP-CLI loop. With no parent post and no global `$post`, `media_sideload_image( $url, 0 )` puts every file in the folder of the month the migration runs. On a large import, that one folder holds every sideloaded file, and some hosts cap the number of files per folder. Give each file a date:

- Pass the parent post ID to `media_sideload_image( $url, $post_id )` so the file lands in the parent post's month. That post also becomes the attachment's `post_parent`.
- An image that several posts share is sideloaded once. Pass the earliest of those posts as the parent, or set an explicit `post_date`, so reruns put the file in the same folder.
- When the source file has its own date (a `/YYYY/MM/` segment in the source URL, the source attachment's date), call `download_url()` and `media_handle_sideload( $file_array, $post_id, null, [ 'post_date' => $date ] )`. The attachment row gets the same date. Outside wp-admin, load `wp-admin/includes/file.php`, `media.php` and `image.php` first.
  - Build `$file_array` with `name` (the original basename, after normalization) and `tmp_name` (the path `download_url()` returns).
  - Check `is_wp_error()` after `download_url()` and after `media_handle_sideload()`.
  - `download_url()` does not delete its temporary file. When `media_handle_sideload()` returns an error, delete `$file_array['tmp_name']`, as `media_sideload_image()` does.
- Before the first run, count the planned files per destination folder and compare the biggest folder with the host's limit. Ask the host for the limit. If `uploads_use_yearmonth_folders` is off, every file goes to one folder: turn it on for the import or plan the paths yourself.

A sideload pass over a large site can take days, so find folder problems in the dry run.

**Size variants:** a CDN or a legacy WordPress site links the same image in many forms: WordPress size suffixes (`photo-300x200.jpg`, `photo-scaled.jpg`), query-string transforms (`?w=600&h=400`), and provider path segments (`/w_600,h_400/`). Sideloading each form gives one attachment per variant and many copies of one image. Normalize first:

- Strip the size suffix, the query string and the provider transform segments to get the original URL. Keep the stripping rules in the per-source handlers.
- Sideload each original once. Keep a map from every variant URL to the new attachment ID.
- Rewrite each variant to the local original or to the nearest registered size (`wp_get_attachment_image_url( $id, $size )`). In `<img>` tags, add the `wp-image-{ID}` class and remove the old `srcset` and `sizes`. At render, `wp_filter_content_tags()` adds them back from the attachment metadata, but only when the tag has no `srcset`.
- Check that the normalized original exists before the sideload. If only a sized copy exists at the source, sideload that copy and log it.

**Provider quirks:** decode provider-specific URL encodings before sideload (e.g. Cloudinary IDs that arrive base64-encoded or in numeric form). Keep these in per-source handlers. `media_sideload_image()` checks the URL with an unanchored pattern: the part before the first `?` must contain `.jpg`, `.jpeg`, `.jpe`, `.png`, `.gif` or `.webp` (extendable with the `image_sideload_extensions` filter), and the file name comes from that match. A transform URL with no extension fails with `Invalid image URL.`. A URL such as `/photo.jpg/w_600/` passes and is saved as `photo.jpg`, so normalize the URL before the sideload.

**Filename collisions:** `media_sideload_image()` appends `-1`, `-2`, … when two sideloads share a basename. The rewriter must look up the *actual* new path from the inserted attachment row — never derive it from the source URL.

**Dependency order:** sideload BEFORE the orphan sweep. Otherwise still-external references look like orphans and get dropped.

---

## Image-format gotchas (the silent breakers)

| Format | Gotcha | Mitigation |
|---|---|---|
| **SVG** | WP core blocks SVG uploads. Surviving SVGs were authored on a stack that allowed them; the new install rejects the files the DB references. | Inventory via `WHERE post_mime_type='image/svg+xml'`. If non-zero, ship `safe-svg` (or equivalent) and confirm the policy with the client. |
| **WebP** | Imagick/GD on the destination host may not support WebP — `wp_generate_attachment_metadata()` silently fails to emit sizes → srcset breaks. | Test on staging: upload a WebP, verify `_wp_attachment_metadata` populates `sizes`. |
| **GIF (animated)** | Metadata regeneration renders the first frame for sized variants — animation lost in any size but the original, and inline `<img>` usually points at a sized variant. | Skip size-regeneration for `image/gif`, or accept first-frame stills in editorial chrome. Confirm with the client. |
| **Oversized originals** | Large files land in `uploads/`, but the host's resize ceiling (`memory_limit`, Imagick `set_resource_limit`) may reject regeneration — silent fail. | Pre-flight `find uploads -size +5M -name '*.jpg' \| head` on the source. Plan for `--scaled` variants or an `image_resize_dimensions` filter. |
| **Filename collisions on sideload** | `media_sideload_image()` suffixes duplicate basenames; rewrites that assume the basename survives break. | Read the actual new path from the inserted attachment row (`wp_unique_filename()` semantics), never from the source URL. |
| **EXIF / metadata stripping** | Some hosts strip EXIF on upload, some don't. Affects featured-image alt-text auto-population. | Decide the policy with the client; configure on the new host before migration if EXIF retention matters. |

---

## Metadata regeneration

After restoring or sideloading, run `wp_generate_attachment_metadata( $id, $absolute_path )` to read actual file dimensions and emit the sizes array WP needs for responsive images. Skip this and `srcset` breaks across the site. Pass the result to `wp_update_attachment_metadata( $id, $meta )`. Idempotent — safe to re-run.

Bulk regeneration for existing attachments where this was missed:

```bash
wp media regenerate --yes
```

---

## Orphan attachment detection

The seven-source reference scanner returns the set of IDs that ARE referenced. Anything NOT in that set is an orphan candidate. Conservative defaults:

- Drop orphans only when the cohort is large enough that manual review is impractical.
- Always dry-run first; eyeball the count + a sample of slugs.
- Log every drop with the file path so disk state can be reconciled.
- **Run the scan AFTER any sideload pass** so freshly-imported external images aren't classified as orphans.
