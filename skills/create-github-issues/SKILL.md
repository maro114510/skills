---
name: create-github-issues
description: >
  Create GitHub Issues from a conversation, plan, or TODO list: one Issue per task with background, requirements, constraints, dependency, and acceptance criteria, under an Epic only when tasks depend on each other or the owner asks for one. Use when the user asks to track tasks with an Epic, turn TODOs or a plan into Issues, or extract action items from a review or investigation.
argument-hint: "[repo <owner/repo>] [lang <ja|en>] [project <n>]"
---

# create-github-issues

Create GitHub Issues, and an Epic only when needed, from conversation context, with length-capped bodies, explicit dependencies, native `gh` hierarchy and dependency links, and a dependency graph in the Epic.

**Core rule for every step: an Issue body contains only source items and the additions the owner named in Step 3. Step 4 is formatting, not authoring — never introduce a new requirement, constraint, or dependency while writing a body.** If a body needs something new, go back to Step 3 and get it approved there first.
Source is only the documents the owner named, the owner's own words, and Step 1.5 answers; your own analysis is not source unless the owner approved that item by name. Anything else, safety or correctness items included, is an addition, and an approval that names no addition includes none. An item the source defers or excludes appears only on Step 3's out-of-scope line, never in a Tn, not even as an exclusion.

**The Need is what the requester wants achieved in the users' world, never a means they name.** The requester is whoever asked for the work: the owner, unless the conversation names someone else.

- Quote the requester's words unchanged: only the sentences that name the failing case or, when nothing fails, that say what is wanted. The outcome they expect instead of a failure goes in the Requirements alone. Where the Issue's readers may not see them, such as words that name private work in a public `REPO`, write a summary that says it is one, and show or write nowhere what they may not see.
- Words that name a failing case are the Need and its check: write no other, and always give that case its check: a Verification item when a test can show it, Expected behavior when only a run of the product can, or a person Issue when neither can. Otherwise add the one observation that will show the Need is met, and the Need itself only when the words do not state it.
- Such an inferred Need takes the confirmation tag. Never ask about it in Step 1.5, and never list a Need, its observation, or the check of a failing case as an addition.

Paths below are relative to this skill's directory. Read each reference file when its step says so.

## Step 0: Determine Output Language

Before anything else, run `bash <skills-root>/create-pr/scripts/lang.sh [<value after lang in $ARGUMENTS>]`, where `<skills-root>` is the parent of this skill's directory, and on a non-zero exit show its output and stop.
Otherwise show `Language: ` and its whole output line, such as `Language: en (git config)`, then write everything in this run in its first word, `LANG`, as `references/templates.md` § Output Language says.

## Step 1: Identify Repository

Run `gh repo view [<owner/repo>] --json nameWithOwner,visibility`, with the `repo` value from `$ARGUMENTS` if given, and store the name as `REPO`.
Store `project <number>` from `$ARGUMENTS`, if given, as `PROJECT_NUM`; Step 5 links to it after creation.

## Step 1.5: Specification Clarification

Judge whether the context is clear on each axis:

| Axis | Criterion |
|------|-----------|
| Granularity | Can each task be implemented and merged as an independent PR? |
| Acceptance criteria | Can completion be confirmed with numbered verification steps? |
| Specification | Are there implementation choices that could be interpreted more than one way, where the reading changes a requirement, a dependency, or a verification outcome? |
| Premise | Was every claim the plan rests on checked? A claim about how a tool, file, or system behaves, or about a count or usage, is unclear when the context gives no measurement, reproduction, source reference, or observed data for it |

Judge each axis on its own: a checked premise does not make any other axis clear.

- All clear: go to Step 2 without asking.
- Any unclear: read `references/question.md` in full, then ask with **AskUserQuestion** in the "Step 1.5: Clarification Question Format" of `references/templates.md`, one question per unclear item on the unclear axes only, in one call of up to 4 questions, in the order `references/question.md` sets. **Stop after calling AskUserQuestion; do not proceed to Step 2 until the user responds.**
- The user says to proceed with items unresolved: output the "Step 1.5: Warning Format" and mark those sections with its confirmation tag.
- An answer changes a merged Design Doc or implementation plan that the Issues cite: create no Issue. Say which document and change must merge first, then stop; the owner runs this skill again after it has.

Anything still unresolved is never decided later: it gets the confirmation tag or stays out of the Issue.

## Step 2: Structure Tasks and Dependencies

Read `references/structure.md` in full first, and follow it.
Create an Epic only when a `depends_on` edge joins two tasks or the owner asked for one; otherwise every task is a standalone Issue.
From the context, extract the Epic, if any (title, purpose, scope), and child tasks `T1`, `T2`, ... with title, role, at most 5 requirement bullets for what a user or caller can observe, at most 5 constraint bullets for a way of building the source mandates, each with its source and reason, and `depends_on` taken only from what the conversation stated or clearly implied. Move each manual verification the plan explicitly requires, and each Need that only real use can show, into a person Issue `P1`, `P2`, ..., and keep deployment and other operational work out of every Issue, as its § Person Issues says. Move behavior that only a run of the product shows into a Verification Issue `V1`, `V2`, ..., as its § Verification Issues says. Compute waves by topological order. On a dependency cycle, ask with **AskUserQuestion** instead of breaking it.

## Step 3: Show Summary and Get Approval

Use the "Step 3: Summary Format" in `references/templates.md`. Open with each request exactly as the Issue will show it: the words, and the Need and its observation as above. Per task, or once for tasks that differ only in one value as the template allows, show its `Tn` id, title, wave/dependency, one-line background, requirement bullets, constraint bullets, one-line target state, the full verification list, and any point-option pointer; for the Epic, if any, its background, any out-of-scope items, target state, and verification; each person Issue with its title, the Issues it waits for, and its What to do items; each Verification Issue with its title, the Issues it waits for, its Expected behavior, and the template's consent lines; and, with an Epic, a dependency preview keyed by `Tn`; with no Epic, say so and why, and show no preview — Mermaid for 12 or fewer tasks, the wave table for more, the same form Step 4 renders. Step 4.5 is skipped by default, so approving this summary must be equivalent to approving the final bodies.

**End your response here and wait for the user's reply. Do not proceed to Step 4 until approval is received.**
When the owner is the requester, a plain approval confirms an inferred Need, and the Issue holds it without the mark. Otherwise a plain approval creates no Issue that rests on it: say so and wait. Only a reply that says to start anyway creates them, with the mark kept.
On requested changes, update the summary, including the graph and waves, and show it again.

## Step 4: Generate Issue Bodies

Read `references/bodies.md` in full first. Write the Epic, child, person Issue, and Verification Issue bodies from the templates in `references/templates.md`, using only the content approved in Step 3, without adding, softening, or elaborating it.

## Step 4.5: Full Draft Review (only if requested)

Skip by default. Run only when the user explicitly asked to see the full draft (e.g. "ドラフト見せて", "本文を確認したい", "show me the draft"), in their Step 3 reply or earlier.
Then display the Epic, every child, every person Issue, and every Verification Issue in the "Step 4.5: Body Review Format", noting that `{{Tn}}` tokens become real numbers (`#123`) after creation. **Stop after presenting; do not proceed to Step 4.6 until the user explicitly approves.** Apply requested changes and display again.

## Step 4.6: Automated Pre-Creation Validation

Always run every check in `references/bodies.md` § Pre-Creation Checks. If any check fails, stop, report the problem and its location to the user, and fix it before proceeding. Never silently patch it and never create Issues with a body known to be broken.

## Step 5: Create Issues

Follow `references/commands.md`, including its failure rules. Every command starts with `gh`; read its "Tool permission contract" before adding or changing one.

- Create the Epic first if there is one, then every `Tn` in wave order with `--parent <Epic>`, omitted without an Epic, and `--blocked-by` for created dependencies, then each container's `Tn.m` with `--parent <that Tn>` and `--blocked-by` limited to its siblings, then each person Issue and each Verification Issue with `--blocked-by` and no `--parent`. Never pass a number that does not exist.
- Substitute bottom-up: each container's `{{Tn.m}}` first, then the Epic's `{{Tn}}`; a failed create becomes "creation failed", and a failed `Tn` gets no grandchildren.
- Verify the sub-issue and blocked-by relations against GitHub before Step 6, and stop on a mismatch.
- Only when `PROJECT_NUM` is set, run 5.7. Never map Wave numbers onto a `Stage` or `Wave` project field.

## Step 6: Report Completion

Use the "Step 6: Completion Report" template in `references/templates.md`, including every person Issue, every Verification Issue, failed creates, and dropped edges.
