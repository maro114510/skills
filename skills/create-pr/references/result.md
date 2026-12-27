# PR Creation Result

create-pr's Step 6.2 reads this file in full after the Step 6.1 command exits.
Step numbers below are SKILL.md's.

## Handle the Exit

| Exit | Action |
|---|---|
| 0 | Continue to Finish |
| 3 | `LINK_MISSING`: rerun once as `bash <skill-dir>/scripts/create-linked-pr.sh --link <url>`, without the push. If still missing, ask the user to link it from the Development sidebar |
| 4 | `NOT_PUSHED`: rerun the 6.1 command once, which pushes again |
| Any other non-zero | Stop as SKILL.md Step 1 stops: the output verbatim, then the cause and the user's next step, unless creation was refused because the PR already exists |

When creation is refused because the branch already has an open PR, update that PR and never close it to open another: `gh pr edit` replaces the whole body, so keep everything other writers put in it, such as the `created-by` line and each `oe:` block, even one about an older commit, then run row 3's `--link` command once and act on its exit as this table says.

A rerun's own exit goes through this table again, except that a second 3 or 4 is not rerun: it takes that row's "if still missing" action, or for 4 stops as the last row says.

## Lines to Show

"The output" means every run's output from 6.1 and the reruns above together, on stdout and stderr, since a line printed before a rerun is not printed again.
The lines to show are each line of the output that starts with `REVIEW_REQUESTED`, `NOTICE:`, or `WARN:`, and each line of the last run's output that starts with `LINK_MISSING`, since a rerun reports every issue again and an earlier run's `LINK_MISSING` may since be linked. pr-owner's step 10 reads this section too, so only this list names the lines.

## Finish

Run nothing more except removing the description file: the output holds the PR URL and every link, and `--web` already opened it.
Show the PR URL, whether it is draft or ready, each issue as `Closes` and linked or `Related`, and each of the Lines to Show: a `REVIEW_REQUESTED` line as the reviewer it names, a `LINK_MISSING` line as the issue it names still unlinked after the rerun, and every other line verbatim.
If a `NOTICE` rewrote an issue to `Related` while a commit footer still says `Closes` for it, warn that merging would still close the issue through that footer, even with a squash merge under GitHub's default message; edit the squash message or reword the footer before merging.
If a `NOTICE` kept `Closes` unlinked on a non-default base, tell the user to run `create-linked-pr.sh --link <url>` once the PR is retargeted to the default branch.
If a `NOTICE` skipped linking because the GraphQL rate limit is exhausted, say the link was skipped and tell the user to run `create-linked-pr.sh --link <url>` once the limit resets; until then only the body's `Closes` line links the issue, which GitHub can take hours to do.
