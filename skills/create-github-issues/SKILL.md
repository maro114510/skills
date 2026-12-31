---
name: create-github-issues
description: >
  Create GitHub Issues from a conversation, plan, or TODO list: one Issue per task with background, requirements, specs, dependency, and acceptance criteria, under an Epic only when tasks depend on each other or the owner asks for one. Use when the user asks to track tasks with an Epic, turn TODOs or a plan into Issues, or extract action items from a review or investigation.
argument-hint: "[repo <owner/repo>] [lang <ja|en>] [project <n>]"
---

# create-github-issues

Turn what the owner decided into GitHub Issues an agent can carry to a verified pull request without asking again.

Paths below are relative to this skill's directory, and `<skills-root>` is its parent.

## Limits

- **An Issue body contains only source items and the additions the owner named.** Source is only the documents the owner named, the owner's own words, and the owner's answers; your own analysis is not source. Anything else, safety or correctness items included, is an addition: list it apart with its reason, and an approval that names no addition includes none.
- Create nothing until the owner approves the summary, which holds everything the bodies will say. End your response there and wait. On requested changes, show it again.
- When someone other than the owner made the request and you had to infer what they want, tag the guess with the confirmation tag. A plain approval then creates no Issue; only a reply that says to start anyway does, with the tag kept.
- An item the source defers, excludes, or assigns elsewhere appears only on the summary's out-of-scope line. So does an item that would add to `REPO`'s root `AGENTS.md` something the criterion that file states for its own content excludes.
- When an answer changes a merged Design Doc or implementation plan that the Issues cite, create no Issue: say which document must change first, and stop.

## Clarify

Run `bash <skills-root>/create-pr/scripts/lang.sh [<value after lang in $ARGUMENTS>]`; on a non-zero exit show its output and stop. Write everything in the language its first word names, as `references/templates.md` says. `REPO` is `repo <owner/repo>` from `$ARGUMENTS`, or else the current repository.

Ask only what the sources leave open and what changes a requirement, a dependency, or a verification outcome, a claim the plan rests on that nobody checked included. Write each question as `references/question.md` says and wait for the answers. When the user proceeds with an item unresolved, tag it with the confirmation tag; never decide it later.

## Structure

- One Issue is one change unit as `references/change-units.md` defines it, verifiable on its own. More than 5 requirements, specs, or verification items is a sign to split, never to drop items. When a merged document owns a longer verification list, keep the 5 that fail in different ways and point to it.
- Create an Epic only when one task depends on another or the owner asks for one. Give a task sub-issues of its own only when the owner asks.
- A dependency is one the source states or clearly implies, never inferred. Ask about a cycle, and flag a check that needs what another task delivers.
- Requirements say what must be true. Never write a procedure, pseudocode, or function-level detail; link the design document instead.
- An implementation Issue's Verification holds only what a checkout or CI can show without a person's credentials, with at least one item that observes the Issue's own behavior rather than that nothing broke. Deployment and other operational work goes into no Issue.
- A check the plan requires that needs a person, such as a real device, or the check of a reported failure no test can reproduce, becomes a person Issue, blocked by the Issues it waits for and under no parent.
- Behavior only a run of the product in an isolated environment shows becomes, without an Epic, one Verification Issue per feature, blocked by every implementation Issue of that feature and under no parent. It holds only the Expected behavior in the source's terms and never how it was built. The implementing Issue keeps the behavior as a requirement and leaves it out of its Target State and Verification; when nothing else is left there, use the two fixed lines of the templates.
- With an Epic, create no Verification Issue, because `oe ready` cannot tell it apart from work for an Owner. Put that behavior into the Epic's Verification and say so in the summary.

## Create

Write the bodies from the approved summary without adding, softening, or elaborating. Show them first only when the user asked to see the draft, and then wait for approval again.
Create them as `references/commands.md` says, confirm on GitHub that every parent and blocked-by relation matches the approved one, and report every created Issue with its link, every failed create, and every relation left out because of one.
