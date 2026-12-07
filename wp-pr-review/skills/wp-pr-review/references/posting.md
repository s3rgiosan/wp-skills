# Posting

The verdict sets the review event on both hosts. Changes requested (any Blocker, Major, or Minor) posts as Request changes. Passed with comments (only Nits) and Passed post as Approve, with the Nit comments attached. On the user's own PR, every verdict posts as Comment, because the hosts reject Approve and Request changes from the author.

Post only after the user approves the exact text, the target PR, and the event in this run. Any change to the text, target, or event after approval needs a new approval. Post from the doc as it is on disk now: its **Summary comment**, **Inline comments**, and **Thread replies** sections, never the Reviewer notes. Post the replies after the review, one call each. Then resolve each own thread whose previous finding is **Fixed** in the doc and that is still unresolved (`isResolved` on GitHub, `resolved` on GitLab, from Step 2). The Step 9 approval names these threads. Leave Still open and Outdated threads, new comments, and threads started by others unresolved.

## GitHub

One review with inline comments. Write the payload with the Write tool, then post it alone in one Bash call:

```bash
gh api repos/<owner>/<repo>/pulls/<n>/reviews --method POST --input "$WT/review.json"
```

`review.json`:

```json
{
  "commit_id": "<headRefOid>",
  "event": "COMMENT | REQUEST_CHANGES | APPROVE",
  "body": "<summary comment>",
  "comments": [
    { "path": "<path>", "line": 12, "side": "RIGHT", "body": "<comment, including any suggestion block>" },
    { "path": "<path>", "start_line": 10, "start_side": "RIGHT", "line": 14, "side": "RIGHT", "body": "<multi-line comment>" },
    { "path": "<path>", "line": 30, "side": "LEFT", "body": "<comment on a removed line>" }
  ]
}
```

A comment whose line is not in the diff moves into `body` under its heading. GitHub rejects Approve and Request changes on the author's own PR.

Thread reply, using the first comment's `databaseId`:

```bash
gh api repos/<owner>/<repo>/pulls/<n>/comments/<comment id>/replies --method POST -f body='<reply>'
```

Resolve a thread, using the thread `id` from the `reviewThreads` query:

```bash
gh api graphql -f query='mutation($id:ID!){resolveReviewThread(input:{threadId:$id}){thread{isResolved}}}' -f id=<thread id>
```

## GitLab

Post the review as one GitLab review: create each inline comment as a draft note, then publish all drafts with the summary. For Changes requested, publish with `reviewer_state: "requested_changes"`. For Passed with comments and Passed, publish without `reviewer_state`, then approve.

```bash
glab api projects/<url-encoded path>/merge_requests/<n>/draft_notes --method POST --input "$WT/draft-<i>.json"
glab api projects/<url-encoded path>/merge_requests/<n>/draft_notes/bulk_publish --method POST --input "$WT/publish.json"
glab api projects/<url-encoded path>/merge_requests/<n>/approve --method POST
```

Each draft carries `note` and `position`: `position_type: "text"`, `base_sha`, `start_sha`, and `head_sha` from `diff_refs`, `new_path` and `new_line` (or `old_path` and `old_line` for a removed line). A comment whose line is not in the diff moves into the summary under its heading. `publish.json` carries `note` (the summary comment) and, for Changes requested, `reviewer_state: "requested_changes"`.

After a Changes requested post, read your reviewer state back:

```bash
glab api projects/<url-encoded path>/merge_requests/<n>/reviewers
```

GitLab sets `reviewed` in place of `requested_changes` when the user cannot request changes, and an older GitLab ignores `reviewer_state`. When your entry is missing or its `state` is not `requested_changes`, tell the user at once, and post a note that opens with `**Changes requested**` so the outcome is still on the MR.

Thread reply:

```bash
glab api projects/<url-encoded path>/merge_requests/<n>/discussions/<discussion id>/notes --method POST -f body='<reply>'
```

Resolve a thread:

```bash
glab api "projects/<url-encoded path>/merge_requests/<n>/discussions/<discussion id>?resolved=true" --method PUT
```

## Failures

On a failed post, show the exact error and ask before any retry. Report what was posted when a run fails part way: which GitLab comments, or on either host which threads were resolved after the review posted. A GitLab fine-grained token needs the project permission Merge Request: Update to resolve a thread; without it the call returns 403 `insufficient_granular_scope`. Then name the threads for the user to resolve and ask them to add the permission.
