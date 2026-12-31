# PR Creation Result

| Exit | Action |
|---|---|
| 0 | Continue to Finish |
| 3 `LINK_MISSING` | Rerun once as `bash <skill-dir>/scripts/create-linked-pr.sh --link <url>`. If still missing, ask the user to link it from the Development sidebar |
| 4 `NOT_PUSHED` | Rerun the 6.1 command once |
| Any other, or a second 4 | Stop: show the output verbatim, the cause, and the user's next step |

When creation is refused because the branch already has an open PR, update that PR and never close it to open another: `gh pr edit` replaces the whole body, so keep everything other writers put in it, such as the `created-by` line and each `oe:` block, then run `--link` once.

## Lines to Show

Each line of any run's output that starts with `REVIEW_REQUESTED`, `NOTICE:`, or `WARN:`, and each line of the last run's output that starts with `LINK_MISSING`.

## Finish

Show the PR URL, whether it is draft or ready, each issue as `Closes` or `Related`, and the Lines to Show.
When a `NOTICE` rewrote an issue to `Related` while a commit footer still says `Closes` for it, warn that merging would still close the issue through that footer unless the squash message is edited.
When a `NOTICE` left an issue unlinked, tell the user to run `create-linked-pr.sh --link <url>` once its cause is gone, the PR retargeted to the default branch or the rate limit reset.
