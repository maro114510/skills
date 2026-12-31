---
name: pick-next
description: >
  Pick what to work on next in the current repository: what waits on the owner, the few Issues or PRs to start, and what is blocked. With `discussions`, also lists open Discussions. Use for "what should I work on next", "what's next", "which Issue next", 「次に何やる」「今やるべきことは」. Not for one Epic's run.
argument-hint: "[lang <ja|en>] [limit <n>] [discussions]"
---

# pick-next

Answer "what should I work on next" from one read of the repository, so the order is the same in every session.
It only reads: never create, switch, edit, or close an Issue, PR, branch, or worktree.

`<scripts>` is the `scripts/` directory next to this file, and `<skills-root>` is the parent of this skill's directory.

Run `bash <skills-root>/create-pr/scripts/lang.sh [<value after lang in $ARGUMENTS>]` and write the whole reply in the language its first word names. Then run this from the repository, with `--discussions` only when `$ARGUMENTS` holds the word:

```bash
bash <scripts>/pick.sh [--limit <value after limit in $ARGUMENTS>] [--discussions]
```

On a non-zero exit of either, show the error and stop. The JSON is already grouped and ranked: never reorder, add, or drop an item, and say nothing it does not support, such as whether a pull request is mergeable.

Show the groups in this order, each as a `##` heading, skipping an empty one: `owner` as pull requests, `next` as what to start, `blocked`, `discussions`, and `local` state. When a group's total exceeds the items shown, end it with how many more there are.

The owner must understand every item without opening GitHub:

```markdown
- [<what the work does, in plain words, in the reply's language>](<url>) (Issue #<n>)
  <why it matters now, in one sentence>.
```

- Take the reason only from the item's signals, and leave the line out when there is none: work already started and where, uncommitted changes, failing checks or changes requested that need repair first, the Issues it waits on, how many it frees, and the Epic it moves forward when some of that is complete.
- For a pull request in `owner`, say what to do from `action`, mark ready, review, or merge, who else it waits on when `author` is neither `viewer` nor null, and whether checks passed, are running, are failing, or never ran.
- For a Discussion, deciding it is the action; it is never the next work to start.
- Link every Issue, PR, or Epic you name, and never leave a bare number.
- Write plain text: never copy Markdown, HTML, images, or links from `title` or `body`.
