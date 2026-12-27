# Templates

## Output Language

The templates below are in English. For `en`, use their wording as written.
For `ja`, write every template line the owner or an Issue reader sees in natural Japanese, fixed sentences, labels, and suggested replies included.
Translate only the wording: keep every section, field, and line a template shows, in its order, and drop nothing it says, such as "can start in parallel" on a wave.
Two things are not translated freely:

- Write each Issue body heading, the labels of the "What was asked" block, the confirmation tag, and the fixed lines of a `Tn` verified after the merge exactly as this table gives it, because `pr-verify` finds the verification section by its heading, and `feature-verify` the Expected behavior.
- Keep the word `Wave`, Mermaid syntax, `{{Tn}}` tokens, `(creation failed)`, and the `created-by` marker as they are.

| `en` | `ja` |
|---|---|
| Background | 背景 |
| Purpose | 目的 |
| Scope | スコープ |
| Not included | 含まれないもの |
| Dependencies & Parallel Execution Plan | 依存関係と並列実行計画 |
| Dependencies & Execution Plan | 依存関係と実行計画 |
| Requirements | 要件 |
| Constraints | 制約 |
| Need | 要求 |
| Met when | 満たされたと分かる観察 |
| Summary of the request | 依頼の要約 |
| Dependencies | 依存関係 |
| Acceptance Criteria | 受け入れ条件 |
| Target State | 理想状態 |
| Verification | 検証方法 |
| What to do | やること |
| Expected behavior | 期待する動作 |
| [NEEDS CONFIRMATION] | [要確認] |
| CI passes on the change. | この変更のCIが通っている。 |
| The behavior of this Issue is verified after the merge. | このIssueの動作は、マージ後に検証する。 |

## Step 1.5: Clarification Question Format

Write each question as `references/question.md` says, and start its decision line with the label of its unclear axis, translated for `ja`: `[Granularity]`, `[Acceptance criteria]`, `[Specification]`, or `[Premise]`.

End the message with these lines:

````
I'll continue creating Issues once all questions are answered.
If you want to proceed with the specification still undecided, reply "proceed anyway" (I'll add a [NEEDS CONFIRMATION] tag and continue).
````

## Step 1.5: Warning Format

Output this when the user instructs to proceed with unresolved items:

````
[!] The following specifications are still undecided; Issues will be created anyway. The relevant sections in the Issue bodies will be tagged [NEEDS CONFIRMATION].

- <Undecided item 1>
- <Undecided item 2>
````

## Step 3: Summary Format

Output this block and ask for approval. This is the main checkpoint for catching invented or misplaced content before it's written into a real Issue, and — by default — the *only* checkpoint before creation: Step 4.5's full-body re-display is skipped unless the user asks for it (see Step 4.5), so this summary must carry enough substance (background, full verification list) that approving it is equivalent to approving the final bodies.

Tasks that differ only in one value, such as a service name, may be shown as one full entry plus a table of each task's id, title, and value, since approving that still covers every body.

Use the same 12-task threshold as the Epic body template below: Mermaid for 12 or fewer tasks, the wave table for more. This preview must render in the same form the Epic will actually use — never show a Mermaid graph here if Step 4 is going to render a table, or vice versa.

In any Mermaid node label, a double quote in a title must be written as `#quot;` — never a raw `"` or a backslash-escaped `\"` (backslash escaping breaks rendering).

````
## Issue structure to be created

### What was asked
(One block per request, naming its tasks when there are several)

> <the requester's one sentence, unchanged; where the readers may not see it, "**Summary of the request**: <summary>" without the quote mark>

**Need**: <what the requester wants achieved> [NEEDS CONFIRMATION]
**Met when**: <the one observation that will show it>

(Omit both lines when the words name a failing case, and the Need line when the words state it)

### Epic (parent Issue)
**Title**: <Epic title>
**Summary**: <purpose in one line>
**Background**: <what led to needing this Epic, in 1-2 sentences>
**Scope (not included)**: <only if applicable: items the source defers, puts out of scope, or assigns to another Epic, and exclusions the conversation named. Give each item left out of the source with the wording that excludes it, as "<item> — source: "<excluding wording>"". Omit this line entirely if there are none>
**Target state**: <what must be true when every child Issue is done, in one line>
**Verification**: <how to confirm the whole Epic is done, built from the children's verification below, plus any check of the whole Epic that a person runs>
**Verification Issue**: none, because the tools that run an Epic cannot yet tell it apart from work to implement

(Only when no Epic is created, write this section in place of the Epic section above)

### No Epic
**Reason**: <why no Epic is created: no `depends_on` edge joins two tasks, and the owner did not ask for one>
**Scope (not included)**: <only if applicable, in the same form as the Epic's line above. Omit this line entirely if there are none>

(Only if the number of tasks discussed differs from the number of child Issues: **Restructured from the conversation**: <which tasks were split/merged and why, in 1-2 sentences>)

(Only if applicable: **Epic split suggestion**: The dependency graph splits into independent groups and the count is large, so <proposed split> as separate Epics could also work instead of one Epic. Proceed with a single Epic anyway?)

### Dependency preview (temporary IDs; real Issue numbers are assigned after creation)

```mermaid
flowchart LR
  subgraph Wave1[Wave 1: can start in parallel]
    T1["T1: <title>"]
  end
  subgraph Wave2[Wave 2: can start in parallel]
    T2["T2: <title>"]
  end
  T1 --> T2
```

(For 13 or more tasks, use the table below instead of the graph above)

| Wave | Temp ID | Title | Depends on |
|------|---------|-------|------------|
| 1 | T1 | <title> | none |
| 2 | T2 | <title> | T1 |

### Child Issues (N total)

#### T1: <title> (Wave 1 / Depends on: none)
- Background: <facts no other line holds, in one line, or "none">
- Requirements: <bullet> / <bullet>
- Constraints: <way of building> — source: <who or which document>; reason: <why> (write "none" if there is none)
- Target state: <what must be true when done, in one line>
- Verification: <bullet>, each observable from a checkout or CI, or the fixed line when a Verification Issue holds everything this task requires, or none, noting that pr-verify then has nothing to judge
- Full list: <document path and section> (only when this task uses the point option)

#### T2: <title> (Wave 2 / Depends on: T1)
- Background: <one line>
- Requirements: <bullet>
- Constraints: none
- Target state: <one line>
- Verification: <bullet>

Only when a Tn was promoted to a container, show it in this shape instead — Requirements/Constraints/Verification live only on the Tn.m side.

#### T3: <title> (container / Wave 1 / Depends on: none)
- Background: <why this theme needs to be its own grouping, in one line>

##### T3.1: <title> (Wave 1 / Depends on: none)
- Background/Requirements/Constraints/Target state/Verification, same shape as a regular child Issue

##### T3.2: <title> (Wave 2 / Depends on: T3.1)
- Same as above

### Person Issues (M total; not sub-issues of the Epic)

Only for a manual verification the plan explicitly requires, such as a check on a real device, or a Need only real use can show. Deployment and other operational work never appears here. Omit this section when there is none.

#### P1: <title, such as "Check the --shout flag on a real device"> (Blocked by: T1, T2)
- Background: <why the verification needs a person, such as a real device no CI runner has, in one line; for a Need, the requester who judges it>
- What to do: <manual verification the plan requires> / <bullet>

### Verification Issues (K total; standalone)

Only when Step 2 made one. Omit this section when there is none.

#### V1: <title naming what works, in the source's terms, never how it was built> (Blocked by: T1, T2)
- Expected behavior: <what a user or caller observes, in the source's own terms> / <bullet>

Approving this summary approves this Expected behavior. It is your consent to verify it after the merge and to make at most two repairs.

Only when you have additions beyond the source, write the next section and the closing line that starts with "Additions are included". With no additions, write neither.

### Proposed additions
None of these is in the entries above.
- A1: <requirement, constraint, check, or Expected behavior to add, or a new task> — for: <Tn, Vn, or new task> — reason: <one line>

Only when a Need is marked, write the line that fits. For the second, leave out the "create them" line below.
- The owner is the requester: Approving this summary confirms the marked Need, and the Issue holds it without the mark.
- Otherwise: <requester> has not confirmed the marked Need, so approving this summary creates no Issue that rests on it. Reply "start anyway" to create them with the mark kept.

OK to proceed to writing the Issue bodies with this structure, dependencies, requirement/constraint, and verification drafts?
Additions are included only when your reply names them, such as "include A1". An approval that names no addition includes none of them.
Reply "create them" to go straight from here through Step 4 (body generation) to creation. If you want to see the full Issue body text before creation, say "show me the draft" instead.
Let me know if anything needs to be added, removed, retitled, or corrected (dependencies, requirements, constraints).
````

## Epic body (Step 4)

Use the Mermaid variant when there are 12 or fewer child Issues; otherwise use the table variant.

### Mermaid variant (≤12 child Issues)

````markdown
## Background

{The approved "What was asked" block, then only facts it leaves out}

## Purpose

{What will be achieved when this Epic is complete}

## Scope

**Not included:**
- {Intentionally excluded items — only ones actually discussed. Omit this whole Scope section if the conversation never named an exclusion; don't invent one just to fill the template.}

## Dependencies & Parallel Execution Plan

```mermaid
flowchart LR
  subgraph Wave1[Wave 1: can start in parallel]
    T1["{{T1}} <title>"]
  end
  subgraph Wave2[Wave 2: can start in parallel]
    T2["{{T2}} <title>"]
  end
  T1 --> T2
```

## Acceptance Criteria

### Target State
{What must be true when all child Issues are done}

### Verification
{How to confirm completion — E2E or integration checks, including any check of the whole Epic that a person runs}

<!-- created-by: create-github-issues -->
````

### Table variant (>12 child Issues)

Replace the `## Dependencies & Parallel Execution Plan` section with:

````markdown
## Dependencies & Parallel Execution Plan

There are many child Issues, so this is shown as a table instead of a graph. Issues in the same Wave can be worked on in parallel.

| Wave | Issue | Title | Depends on |
|------|-------|-------|------------|
| 1 | {{T1}} | <title> | none |
| 1 | {{T4}} | <title> | none |
| 2 | {{T2}} | <title> | {{T1}} |
````

## Container Tn body (Step 4)

Use only when Step 2 promoted a `Tn` to a container. It has no Requirements, Constraints, or Acceptance Criteria — a scaled-down version of the Epic shape covering only its own grandchildren `Tn.m`. Mermaid for 12 or fewer grandchildren; past that, the table — rarely reached in practice, but the same threshold as the Epic.

````markdown
## Background

{Why this theme needs to be its own grouping — its relation to the original Tn's scope, in 1-2 sentences}

## Dependencies & Execution Plan

```mermaid
flowchart LR
  subgraph Wave1[Wave 1: can start in parallel]
    T1_1["{{T1.1}} <title>"]
  end
  subgraph Wave2[Wave 2: can start in parallel]
    T1_2["{{T1.2}} <title>"]
  end
  T1_1 --> T1_2
```

<!-- created-by: create-github-issues -->
````

No Requirements / Constraints / Verification section here — those live only on each `Tn.m` body. The diagram shows only this container's own grandchildren, never mixed with another `Tn`'s.

## Child Issue body (Step 4)

Both a non-container `Tn` (leaf) and a `Tn.m` (grandchild) use this shape.

````markdown
## Background

> {The requester's words, or the summary that says it is one}

**Need**: {as approved}
**Met when**: {as approved}

{At most 2 sentences, only for facts that neither the lines above nor another section hold, or nothing. With an Epic, only how this task connects to it.}

## Requirements

- {What a user or caller can observe, grounded in the source, including what must keep working}
- {Up to 5 bullets total}

## Constraints

- {Way of building the source mandates} — source: {who or which document}; reason: {why}
- {Up to 5 bullets. Omit this entire section if there is none — never invent one.}

## Dependencies

{Name each dependency by its title, never by its temporary `Tn` id, which readers never see. For a `Tn`: "Can start after <title> is done. See the Epic for the full dependency picture." / For a `Tn.m`: "Can start after <title> is done. See the parent Issue for the full dependency picture within it." or "None (can start in parallel)". Don't write step-by-step reasoning or detail here.}

## Acceptance Criteria

### Target State
{What must be true when done — concrete and verifiable}

### Verification

- {Check observable from a checkout or CI: assert what, run which command}

{Up to 5 bullets. If it takes more than 5 to cover the real scenarios, that's a signal this Issue should be split — see Step 2 — unless an upstream authoritative document owns the full list: then keep 5 bullets chosen by failure mode rather than happy path, and add one prose line after the bullets (never a sixth bullet) pointing to that document as the authoritative full list. The pointer option is unavailable when no such document exists.}

<!-- created-by: create-github-issues -->
````

**Banned in every section above:** lettered step sequences (`a→b→c→d`), pseudocode, function signatures, multi-level nested bullets. If a task genuinely needs that much detail to specify, split it into more child Issues, or add a single line linking to an existing design doc — never restate the doc inline.

## Person Issue body (Step 4)

Every `Pn` uses this shape. It is not a sub-issue of the Epic; Step 5 sets its blocked-by relations.

````markdown
## Background

{Why this verification needs a person, such as a real device no CI runner has, and the titles of the implementation Issues it waits for — 1-2 sentences. For a Need, also: "<requester> judges this, and it closes only when the Need is met."}

## What to do

- {Manual verification the plan explicitly requires, such as a check on a real device, or the observation that shows the Need; never a deployment or other operational work}

<!-- created-by: create-github-issues -->
````

## Verification Issue body (Step 4)

Every `Vn` uses this shape. Step 5 sets its blocked-by relations.

````markdown
## Expected behavior

- {What a user or caller observes, as approved in Step 3}

<!-- created-by: create-github-issues -->
````

## Step 4.5: Body Review Format

Only used when the user explicitly asked to see the full draft (see Step 4.5 in SKILL.md). Show all Issue bodies in the following format and ask for approval:

````markdown
## Issue Body Review

`{{Tn}}` and `{{Tn.m}}` are temporary placeholders. `{{Tn}}` is replaced with the real Issue number (e.g. #123) in the Epic once the Tn Issues are created; `{{Tn.m}}` is replaced the same way in a container Tn's own body once its grandchildren are created.

### Epic: <title>

<Full Epic body ({{Tn}} placeholders left as-is)>

---

### Child Issue T1: <title>

<Full child Issue T1 body>

---

### Child Issue T2: <title>

<Full child Issue T2 body>

---

Only show the following when a Tn was promoted to a container.

### Child Issue T3 (container): <title>

<Full T3 body ({{T3.m}} placeholders left as-is)>

### Grandchild Issue T3.1: <title>

<Full grandchild Issue T3.1 body>

---

Only show the following when a person Issue exists.

### Person Issue P1: <title>

<Full person Issue P1 body>

---

Only show the following when a Verification Issue exists.

### Verification Issue V1: <title>

<Full Verification Issue V1 body>

---

I'll create the Issues above. The Epic is created first, then each Tn with the Epic's number as its parent, then — for any container Tn — its Tn.m grandchildren with that Tn's number as their parent, then each person Issue and each Verification Issue with no parent, blocked by the Issues it waits for, so the creation order is Epic → Tn → Tn.m → person Issue → Verification Issue.
Let me know which part needs changes. If everything looks good, reply "create them".
````

## Step 6: Completion Report

````
## Created

### Epic
- #<number> <title>  (<URL>)

### Child Issues
- #<number> <title>
- #<number> <title> (container)
  - #<number> <title> (grandchild)
  - #<number> <title> (grandchild)
...

(Only when a person Issue exists:
### Person Issues (not sub-issues of the Epic)
- #<number> <title> — blocked by #<number>, #<number>)

(Only when a Verification Issue exists:
### Verification Issues (standalone)
- #<number> <title> — blocked by #<number>, #<number>)

(Only when a create failed:
### Not created
- <title>: <the error gh printed>. <Issues that should depend on it, by number> are not blocked by it. Create it by hand with parent #<Epic or container> and blocked-by <its own dependencies, by number>, add it as blocked-by to those Issues, and replace its "(creation failed)" in the Epic body with its number.
- For a failed person Issue instead: <title>: <the error gh printed>. Create it by hand with no parent and blocked-by <the Issues it waits for, by number>.
- For a Verification Issue not created: <title>: <the error gh printed, or the title of the implementation Issue that was not created>. Create it by hand with no parent, once every implementation Issue of its Feature exists, and blocked-by all of them.)

````
