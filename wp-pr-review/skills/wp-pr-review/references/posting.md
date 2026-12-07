# Posting

The verdict sets the review event on both hosts. Changes requested (any Blocker, Major, or Minor) posts as Request changes. Passed with comments (only Nits) and Passed post as Approve, with the Nit comments attached. On the user's own PR, every verdict posts without a verdict action: GitHub `event: COMMENT`, and on GitLab no `reviewer_state` and no approval. The PR is the user's own when its author (GitHub `author.login`, GitLab `author.username`) equals the login or username from Step 2.

Post only after the user approves the exact text, the target PR, and the event in this run. Any change to the text, target, or event after approval needs a new approval. Post from the doc as it is on disk now: its **Summary comment**, **Inline comments**, and **Thread replies** sections, never the Reviewer notes. On GitHub, post the replies after the review, one call each. On GitLab, the replies go out with the review as drafts. Then resolve each own thread whose previous finding is **Fixed** in the doc and that is still unresolved (`isResolved` on GitHub, `resolved` on GitLab, from Step 2). The Step 9 approval names these threads. Leave Still open and Outdated threads, new comments, and threads started by others unresolved.

## GitHub

One review with inline comments. Write the payload with the Write tool, then post it alone in one Bash call:

```bash
gh api repos/<owner>/<repo>/pulls/<n>/reviews --method POST --input "$WT/review.json"
```

`review.json`:

```json
{
  "commit_id": "<headRefOid>",
  "event": "REQUEST_CHANGES | APPROVE | COMMENT (own PR only)",
  "body": "<summary comment>",
  "comments": [
    { "path": "<path>", "line": 12, "side": "RIGHT", "body": "<comment, including any suggestion block>" },
    { "path": "<path>", "start_line": 10, "start_side": "RIGHT", "line": 14, "side": "RIGHT", "body": "<multi-line comment>" },
    { "path": "<path>", "line": 30, "side": "LEFT", "body": "<comment on a removed line>" }
  ]
}
```

A comment whose line is not in the diff moves into `body` under its heading. GitHub does not let the author approve or request changes on their own PR.

Thread reply, using the first comment's `databaseId`:

```bash
gh api repos/<owner>/<repo>/pulls/<n>/comments/<comment id>/replies --method POST -f body='<reply>'
```

Resolve a thread, using the thread `id` from the `reviewThreads` query:

```bash
gh api graphql -f query='mutation($id:ID!){resolveReviewThread(input:{threadId:$id}){thread{isResolved}}}' -f id=<thread id>
```

## GitLab

Post the review as one GitLab review: every postable part is a draft note, and one `bulk_publish` call publishes them together.

1. **Check for pending drafts.** `bulk_publish` publishes every pending draft the user has on the MR, not only the drafts of this run. List them first:

   ```bash
   glab api projects/<url-encoded path>/merge_requests/<n>/draft_notes
   ```

   When the list is not empty, stop. Tell the user how many drafts are pending and ask them to publish or delete those drafts on the MR. Never publish a draft that is not part of the approved review.
2. **Create the drafts**, one call each, in this order, and keep each returned `id`:
   - The summary comment, as a draft with `note` only (no `position`). A comment whose line is not in the diff moves into the summary under its heading.
   - Each inline comment, as a draft with `note` and `position`: `position_type: "text"`, `base_sha`, `start_sha`, and `head_sha` from `diff_refs`, `old_path` and `new_path` (both required), and `new_line` for an added or unchanged line or `old_line` for a removed line.
   - Each thread reply, as a draft with `note` and `in_reply_to_discussion_id: "<discussion id>"`.

   ```bash
   glab api projects/<url-encoded path>/merge_requests/<n>/draft_notes --method POST --input "$WT/draft-<i>.json"
   ```

3. **Publish.** For Changes requested, `publish.json` is `{"reviewer_state": "requested_changes"}`. For Passed with comments, Passed, and the user's own MR, it is `{}`.

   ```bash
   glab api projects/<url-encoded path>/merge_requests/<n>/draft_notes/bulk_publish --method POST --input "$WT/publish.json"
   ```

4. **Approve** for Passed with comments and Passed, except on the user's own MR. Pass the reviewed head sha (`head_sha` from `diff_refs`), so the approval fails when the branch moved after the review:

   ```bash
   glab api projects/<url-encoded path>/merge_requests/<n>/approve --method POST -f sha=<head_sha>
   ```

5. **Read back** after a Changes requested post:

   ```bash
   glab api projects/<url-encoded path>/merge_requests/<n>/reviewers
   ```

   GitLab sets `reviewed` in place of `requested_changes` when the user cannot request changes (for example on the Free tier, or without approval permission). A user who is not a listed reviewer may have no entry. When the user's entry is missing or its `state` is not `requested_changes`, tell the user at once. Then post the fallback note that Step 9 approved, with the text `**Changes requested.** See the review comments above.`:

   ```bash
   glab api projects/<url-encoded path>/merge_requests/<n>/notes --method POST -f body='**Changes requested.** See the review comments above.'
   ```

Resolve a thread:

```bash
glab api "projects/<url-encoded path>/merge_requests/<n>/discussions/<discussion id>?resolved=true" --method PUT
```

## Failures

On a failed post, show the exact error and ask before any retry. Report what was posted when a run fails part way: on GitLab, which drafts were created and whether `bulk_publish` ran; on either host, which threads were resolved after the review posted. When creating a GitLab draft fails, delete the drafts this run created before any retry, so a later publish cannot send them:

```bash
glab api projects/<url-encoded path>/merge_requests/<n>/draft_notes/<draft id> --method DELETE
```

 A GitLab fine-grained token needs the project permission Merge Request: Update to resolve a thread; without it the call returns 403 `insufficient_granular_scope`. Then name the threads for the user to resolve and ask them to add the permission.
