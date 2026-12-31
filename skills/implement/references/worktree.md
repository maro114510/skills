# Worktree

How a run whose Request names no worktree gets one.

Resolve the base branch from an explicit choice or `refs/remotes/origin/HEAD`, never by assuming `main`. When it cannot be resolved, or a fetch or `git wt` fails, end the run with the state and no Result.

## For an Issue: the Lock

Take it before anything else, so a second session handed the same Issue returns Busy before duplicating work.
The Lock is the branch `feat/issue-<N>` on origin, the name orchestrate-epic also uses. Only one run creates it; nothing releases it, because the branch is how a caller finds the work again.

```bash
bash <skill-dir>/scripts/lock.sh <N> <base-branch>
```

| Exit | Meaning | Action |
|---|---|---|
| 0 | This run created the branch | Run `git fetch origin feat/issue-<N>`, then `git wt feat/issue-<N>`, with no start-point because `git wt` rejects one for an existing remote branch |
| 10 | The branch exists, its pull request is merged, and the Issue is still open | Return Questions with the printed `branch=` line and the merged pull request, recommending to split the rest into a new Issue or to delete the merged branch on origin |
| 20 | The branch exists | Return Busy with the printed lines. Never reuse that worktree or branch |
| 2 | Error, such as `origin` unreachable | End the run with the error and no Result |

## Without an Issue

Once no Question is open, branch from the fetched base:

```bash
git fetch origin <base-branch>
git wt <branch-name> origin/<base-branch>
```

Run every later command in the path `git wt` prints. When the fetched base changed a premise, settle what is asked again.
