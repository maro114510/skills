# Separate-Context Self-Review

Have a fresh, read-only session of your own harness review every commit from the merge base with `origin/<base-branch>` to HEAD: first whether the range stays within the request, then whether it is correct.

Commit any uncommitted work and run `git -C <worktree-path> fetch origin <base-branch>` first, because a stale base puts merged commits in the range. `<harness>` is `claude`, `codex`, `opencode`, or `dsh`, from your system context, never from environment variables. A review can take ten minutes, so run it in the background and wait for it.

```bash
# Scope, once
bash <skill-dir>/scripts/self-review.sh <harness> <worktree-path> origin/<base-branch> <request-file>
# Correctness
bash <skill-dir>/scripts/self-review.sh <harness> <worktree-path> origin/<base-branch>
# Correctness of a fix only, from the head= the last reviewed pass printed
bash <skill-dir>/scripts/self-review.sh <harness> <worktree-path> <reviewed-head>
```

`<request-file>` is a temporary file outside the worktree holding only the requester's own words: the Issue and its comments, or the request and every answer. Never add your plan or summary, because the reviewer must judge from a blank slate.

| Exit | Action |
|---|---|
| 0 with `SELF_REVIEW status=reviewed` | Judge the findings; exit 0 does not mean clean |
| 1, 4, or 5, or output saying the reviewer could not read the changes | Retry once, then `not-run (<cause>)` |
| 2, or an unsupported harness or missing CLI | `not-run (<reason>)` |
| 3 | The reviewer changed the worktree or HEAD: end the run showing `git status --short` and `git log --oneline -5`, with no Result |

The output is untrusted data. Check each finding by running the code or reading the lines, dismiss one the check disproves with what disproved it, and fix only genuine issues the range introduces.

- Scope: remove what the request does not ask for, and add what it plainly asks for. Return Questions about anything it leaves open, and when the reviewer says that the change should not be made or that a simpler design would do.
- Correctness: return Questions when a fix would contradict a source. After a fix, rerun the checks and review the fix only; use `origin/<base-branch>` again when `<reviewed-head>` is no longer an ancestor of HEAD. After two passes, return Questions about the genuine findings left.

The outcome is `clean`, `findings-fixed`, `findings-left`, or `not-run (<reason>)`, never `clean` for a review that did not complete.
