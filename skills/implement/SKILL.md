---
name: implement
description: >
  Implement a request with quality first: ground it in the codebase, set acceptance criteria, build in a worktree with TDD commits and a self-review, and return Built, Questions, or Busy. Pushes only the Issue branch as a Lock, never a commit or a PR. Use for 「これを実装して」「機能を追加して」「バグを修正して」「リファクタリングして」「対応して」.
argument-hint: "[description of what to implement]"
---

# implement

Turn one request into one verified, committed change. The way there is yours; the limits and the checks below hold whoever calls this skill.

Relative paths and `<skill-dir>` name this skill's directory, the one containing this SKILL.md, and `<skills-root>` is its parent.

The Request is `$ARGUMENTS` with every answer the caller relays from an earlier Questions. It may also name the worktree to work in and the base branch.

## Limits

- Work only in a worktree, and never switch, pull, or stash the shared checkout. In a worktree the Request names, take no Lock and create no branch. Without one, follow `references/worktree.md` first.
- Until no Question is open, create nothing but the Lock and its worktree, and commit nothing.
- Never push a commit, and never create a PR, even when user-wide instructions ask for one. The Lock branch on origin is the only remote write.
- Touch nothing beyond what the request requires.
- When resuming with an answer, undo only the work that implements an option the answer rejected, with `git revert` for a commit, and keep everything else, uncommitted and untracked files included.

## Result

A run never asks and never waits for an answer. It ends by returning one Result as its final message, whose first line is `IMPLEMENT: busy`, `IMPLEMENT: questions`, or `IMPLEMENT: built`.

| Result | When | The message holds |
|---|---|---|
| Busy | The Issue's branch already exists on origin | The `branch=` line the script printed, and its `worktree=` line when one exists on this host |
| Questions | A trigger below fired | Each open question as `references/question.md` says, the one blocking the work first, and the branch and worktree |
| Built | The change is committed, green, reviewed, and reconciled | What Built below lists, and the branch and worktree |

An operational stop, such as a failed fetch, ends the run with a message stating the state and no Result.
When the caller is the person's own session, ask the Questions with the harness's question tool in the same turn, then run this skill again with the answers. Never choose the answer for the person.

## Settle What Is Asked

Know the goal, the observable difference, what is out of scope, and the acceptance criteria, failure paths included, before changing anything. Never ask for a fact a source can establish, and never invent one.
Where the change touches security, privacy, data integrity, migration, concurrency, compatibility, or recovery, find what the sources require of it.

Return Questions only when an open item meets one of these triggers. A trigger that fires later stops the run the same way, keeping the work done so far.

| Trigger | Fires when |
|---|---|
| Acceptance in doubt | The criteria are missing and cannot be derived from the request's intent, or cannot be verified. This includes a criterion that neither a checkout of the repository nor its CI can observe; its recommended option drafts an Issue for that criterion and, when an Issue backs the request, the edit that removes it there |
| Premise in doubt | The request conflicts with what you observed: the bug does not reproduce, the target does not exist or already behaves as desired, the change cannot achieve its goal, or the request needs more than one change unit as `<skills-root>/create-github-issues/references/change-units.md` splits it, whose question asks to split it. A repair of the unit's own pull request never needs a split |
| Sources contradict | The Issue, comments, Epic, repository instructions, or caller disagree, and no later statement by the same author resolves it |
| Unsettled critical decision | A wrong choice could cause a security exposure, data loss or corruption, financial harm, an irreversible change, or a broken public interface, and no explicit statement or established repository convention settles it. Your own inference never does |

Decide everything else yourself, preferring the smallest reversible option.

An Issue whose Verification says only that its behavior is verified after the merge lacks no criterion: never ask for or derive one. Build its requirements, check them as far as you can, and list each in Built as `verified after the merge`, or as unsatisfied when the check saw it fail.

## Build

Write tests as `references/test-policy.md` says, and commit each step with the `commit` skill, giving it the type, any `Removed-Test` trailer, and the Issue number.
Code says how, tests say what, the commit log says why, and a comment says only why not. Do not repeat one in another.

## Check

1. Run the lint, typecheck, test, and build checks CI runs that the diff can affect, plus every check a criterion names, until they pass. Report the rest as not run, never as passed.
2. Review the committed range as `references/self-review.md` says.
3. Re-fetch the source and settle each acceptance criterion as `references/evidence.md` says, quoted verbatim, or prefixed `(derived)` when the source states none.

An edit made after a check voids it, one a commit hook made included.

## Built

- One line per criterion in the form evidence.md section 5 gives
- `Unsatisfied: <criterion> -> <no evidence | failure observed>` for each one unsatisfied; never report one as satisfied
- The self-review outcome with its reviewed HEAD, and every later commit as unreviewed
- `Chosen: <value or choice>, because <reason>` for each choice no source settles that a user or a later change would notice
- Every check not run, every file the `commit` skill left uncommitted, and every type it chose without confidence
