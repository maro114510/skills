---
name: discussion
description: >
  Post, comment on, rewrite, record a decision on, or close a GitHub Discussion of maro114510/skills only, with its one template and the `gh` commands. Use for "open a Discussion", "close this Discussion", "record the decision", 「Discussionを立てて」「Discussionを閉じて」「決定を記録して」.
argument-hint: "[post | comment | rewrite | decide | close] [Discussion number or topic]"
---

# discussion

Hold the template and the steps for a Discussion's lifecycle.
The rules, such as categories, what a post may carry, and the close reasons, are in the Discussions section of AGENTS.md; read it first and follow it, because this file never restates it.

## Structure

| Part | Holds | Written |
|---|---|---|
| Body | The current brief, rewritten in place | At post, and again as evidence or options change |
| Comment, evidence | A new observation | Appended |
| Comment, decision | The question and the owner's answer, quoted | Appended once per decision, never edited |
| Comment, close | The reason, and what would reopen it or where the work went | Appended before the close |

- A body rewrite never removes a decision, because decisions live only in comments.
- One Discussion decides one thing. Split a post that bundles several.
- Rewrite an existing Discussion into the template when it is taken up, not before.

## Template

Required in every body: Observation, Options, Question, Unresolved. An observation-only post may write "none yet" under Options and, under Question, what would decide whether to act.

````markdown
## Observation
What happened, with evidence a public reader can check.
## Goal and non-goals
The goal, and which part of it the observation breaks.
## Options
| Option | Removes | Loses | Wins when |
|---|---|---|---|
| Do nothing | | | |
## Recommendation
Proposed disposition: an Issue, a Design Doc, decline, or hold, and why.
## Question
The one question the owner answers now.
## Unresolved
- Before the decision:
- During implementation:
## What it would let us remove
What in the repository it would remove, or none.
````

"Wins when" is the condition under which that option is the right choice.

## Commands

`<skill-dir>` is this file's directory. Every write goes to the public repository `maro114510/skills`, where a post cannot be taken back.

```bash
bash <skill-dir>/scripts/discussion.sh search '<words>'
bash <skill-dir>/scripts/discussion.sh read <number>    # its ID, body, state, and every comment and reply
bash <skill-dir>/scripts/discussion.sh post <Ideas|General> '<title>' <body-file>
bash <skill-dir>/scripts/discussion.sh comment <discussion-id> <comment-file>
bash <skill-dir>/scripts/discussion.sh rewrite <discussion-id> <body-file>
bash <skill-dir>/scripts/discussion.sh close <discussion-id> <RESOLVED|OUTDATED|DUPLICATE> <comment-file>
```

When the script refuses because the current directory is not a clone of that repository, say that this skill serves only it, stop, and never write another way.

## Steps

### Post

1. Search as AGENTS.md says.
2. Write the body from the template into a file, and post it.

### Comment

1. Read the Discussion, so the comment adds what is new.
2. Write the observation, with its evidence, into a file and add it as a comment.
3. When it changes the options or the recommendation, rewrite the body too.

### Rewrite the body

1. Read the Discussion with its comments, and keep the template's section names.
2. Write the new body into a file that holds the current brief only: no history, and no restated decision. Link a decision comment instead.
3. Update the body.

### Record a decision

1. Do this only after the owner answers the question explicitly, as AGENTS.md says an agreement is recorded.
2. Add a comment that holds the date, a note that the owner decided it in conversation, and a table of the question and the owner's answer, each quoted. Never edit it afterward; a later change of mind is a new decision comment.
3. Rewrite the body so it no longer asks the answered question, and link the decision comment.

### Close

1. Read the Discussion, and pick the close reason as AGENTS.md defines them. Link the Issue, Design Doc pull request, or other Discussion on it first, when the reason has one; a Discussion the owner declined may have none. For Duplicate, summarize in a sentence what this one held instead of copying it; the original stays readable.
2. Write the closing comment, which states the reason AGENTS.md requires, into a file, and close with it and that reason.
