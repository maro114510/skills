---
name: commit
description: >
  Stage and commit the current working tree changes with a high-quality Conventional Commits message.
  Analyzes the diff to infer type, scope, and intent.
  It never asks: it resolves its own findings and reports what it did, excluded, or flagged.
  Called by create-pr and implement when they need to commit changes.
  Can also be invoked directly with phrases like "commit this" or "commit these changes."
argument-hint: "[optional hint, e.g. an issue number or message override]"
---

# commit

Commit this session's changes so that whoever later asks why a line changed finds the answer in the log. `<skills-root>` is the parent of this file's directory.

This skill never asks and never waits for an answer: it settles each finding itself and reports it.

## Limits

- If `git status --short` holds any change this session did not make itself, touch nothing, including your own changes, and end with `STOPPED: foreign changes` and the paths.
- Commit only what is staged when anything is. Otherwise stage each file with `git add -- <path>`, never `git add -A` or `git add .`.
- One concern per commit. Commit unrelated concerns separately, and leave a file that looks like a stray edit uncommitted.
- Never pass `--no-verify`. If a hook rejects a test-only commit because the test fails, commit it with the implementation files the caller names as one `feat:` or `fix:`; if none are named, leave the test staged and report back.

## Message

- A Conventional Commits subject, imperative, specific, under 70 characters, in the language most recent subjects use, or without commits the one `bash <skills-root>/create-pr/scripts/lang.sh` prints. Omit a scope that is not obvious, and use the type the caller gives; a failing test alone is `test:`.
- A body of at most 4 one-line bullets, each one reason the diff does not show. Never what changed, how, or how it was verified. Omit it when the change is trivial.
- `BREAKING CHANGE:` when an interface, config format, or behavior breaks, any `Removed-Test:` trailer verbatim as the last paragraph, and no AI attribution.
- When an issue number is known from the branch, `$ARGUMENTS`, or the conversation, its reference alone on a line, judged by whether merging the whole branch resolves the issue:
  - `Closes #NNN` by default. Work that happens after the merge, such as QA or a release, and work another issue will do never make it `Related`.
  - `Related #NNN` when `gh issue view NNN --json subIssuesSummary` shows open sub-issues, when the caller or user says required implementation is left undone, or when the issue is only cited in passing.
  - Keep a `Closes` an earlier commit of the branch carries, unless one of those holds.

Write the whole message with your file-writing tool into a temporary file outside the worktree, from `mktemp`, and remove it afterward. Never put it in shell command text, including a heredoc, because a line in it can end the command and run the rest:

```bash
git commit --cleanup=verbatim -F "<message file>"
```

## Report

Show each commit's hash and subject in one line, then each file left uncommitted and why, and each type chosen without confidence. With nothing to commit, say so.
