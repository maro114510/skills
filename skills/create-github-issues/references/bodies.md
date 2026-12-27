# Step 4 and Step 4.6: Body Rules and Pre-Creation Checks

SKILL.md Step 4 reads this file in full before it writes any body, and Step 4.6 runs every check under Pre-Creation Checks.

## Leaf Issues

Every non-container `Tn`, and every `Tn.m`:

- Background section: the approved "What was asked" block, then at most 2 sentences for facts no other line of the body holds. With an Epic, the block goes in the Epic's Background instead.
- Requirements section: the approved requirement bullets, verbatim in substance (may be copy-edited for clarity, not expanded).
- Constraints section: the approved constraint bullets, each with its source and reason. Omit this section entirely when there is none.
- Dependencies section: one line referencing the sibling it depends on, or the template's "none" phrasing. Which parent it points to differs by level:
  - `Tn`: points to the Epic for the full dependency picture.
  - `Tn.m`: points to its parent `Tn`'s body instead — the Epic never shows grandchildren, per the dependency-scope rule in `references/structure.md`.
  Don't restate the full dependency chain here; that lives only in the parent.
- Acceptance Criteria section: concrete, verifiable statements equivalent to "Given X, When Y, Then Z", not vague phrases like "works correctly". Cap the Verification subsection at 5 items. If the real scenarios don't fit in 5, the Step 2 options apply. **Split** (the default): go back to Step 2, split this task into more siblings or grandchildren, and re-run Step 3 approval before writing bodies again. **Compress**: rejected — never silently drop or squeeze items to fit the cap, since that discards the plan's analysis. **Point** (only when an upstream authoritative document — typically a merged, already-reviewed implementation plan — owns the full list): keep 5 items chosen by failure mode rather than happy path, one per distinct kind of failure before a second of the same kind, and write a single prose line after the bullets — never as a sixth bullet — pointing to that document as the authoritative full list, consistent with the existing rule to add a single line linking to an existing design doc and never restate the doc inline. Without such a document, point is unavailable and split remains the default.
- Verification is one list with no subheading, and every item in it is observable from a checkout of the repository or from CI, without a human's credentials. A manual verification the plan explicitly requires that needs anything else goes where `references/structure.md` § Person Issues and § Verification Issues say, never an item here, and deployment and other operational work is neither. Move a check there only when no check from a checkout or CI can show it. When a task's Verification is empty after that move, say so under it in Step 3, since pr-verify would then have nothing to judge.

## Person Issue body

Every `Pn`, as `references/structure.md` § Person Issues defines it:

- Background section: why the verification needs a person and which implementation Issues it waits for, named by title. For a Need, also that the requester, named there, judges it, and that the Issue closes only when the Need is met.
- What to do section: the moved manual verifications, verbatim in substance.

## Verification Issue body

Every `Vn`, as `references/structure.md` § Verification Issues defines it, holds only the approved Expected behavior as a list, verbatim in substance. It has no Background and names no implementation Issue, because whoever verifies the behavior must not learn how it was built.

## Container `Tn` body

Only when Step 2 promoted it:

- No Requirements, Constraints, or Acceptance Criteria section — those live only on its `Tn.m` leaves.
- Background section: why this theme is its own grouping. No Scope section, because the dependency section already names every `Tn.m`.
- The template's dependency section: a small Mermaid `flowchart` grouping its own `Tn.m` children by wave, using `{{Tn.m}}` tokens. Past 12 grandchildren, use the wave table instead — same threshold as the Epic, rarely reached in practice. Scoped to this container only: never another `Tn`'s children, and the Epic's own diagram still shows this `Tn` as a single node, exactly like a leaf.

## Epic

- Scope section: only the excluded items the conversation named, and no list of the included Issues, because the dependency section names every `Tn`. Omit the section when no exclusion was named.
- Verification may hold checks of the whole Epic that a person runs, besides checks built from the children's Verification.
- Dependencies & Parallel Execution Plan section: a Mermaid `flowchart` grouping child Issues into `subgraph` blocks per wave, using `{{Tn}}` tokens (double curly braces) everywhere a real Issue number will later be substituted — both in node labels and in any prose. **If there are more than 12 child Issues, replace the flowchart with the compact wave table** in `references/templates.md` instead — a graph that large stops being readable.
  - **Escaping in node labels:** if a title contains a double quote, write it as the entity code `#quot;` inside the `["..."]` label — never a raw `"` (it terminates the label) and never a backslash-escaped `\"` (Mermaid does not support backslash escaping and the diagram fails to render). Same rule applies to the Step 3 dependency preview.
- This diagram is a rendering of the same `depends_on`/wave data that Step 5 also uses to set native GitHub blocked-by/blocking relations on each child Issue. Both are generated once, from the same approved data, in the same run — the diagram is a human-readable view, not a hand-maintained duplicate that can drift from the real relations after creation.

## Marker

Every body this skill creates, the Epic, a container `Tn`, a leaf, a person Issue, and a Verification Issue, is created with the line `<!-- created-by: create-github-issues -->` at its end. orchestrate-epic may append after it later, so a reader looks for it anywhere in the body. It goes last, never first, because a reader of the body's opening characters, such as pick-next, would spend them on it, and orchestrate-epic reads lines that start with `<!-- oe:` as its own records.

## Tokens

Do not use any `{{Tn}}` or `{{Tn.m}}` token in a leaf body (a non-container `Tn`, or any `Tn.m`) — leaves name a dependency by its title, never `{{T1}}` or `T1`, and are never rewritten after creation. Only the Epic body (`{{Tn}}` tokens) and a container `Tn`'s own body (`{{Tn.m}}` tokens for its own children only) get a substitution pass, both in Step 5.

## Pre-Creation Checks

Check the generated bodies mechanically, by re-reading each one against every check below, since no command but `gh` is allowed; there is no need to show them to the user unless a check fails:

- Every leaf Issue's (non-container `Tn`, or any `Tn.m`) Requirements / Constraints / Verification bullet lists stay within the 5-item cap. The three Step 2 options — split (default), compress (rejected), point (doc-owned) — agree here: an Issue using point still passes this check, because the pointer is a prose line after the bullets, not a bullet, so the Verification list stays at 5 items.
- Every leaf Issue's Verification is one list with no subheading, and no item in it needs a person, another machine, a real device, or an environment, or is a deployment or other operational step.
- No leaf Issue's Target State or Verification holds Expected behavior. Each Verification Issue's body holds only the heading, the approved list, and the marker, and its `blocked_by` names every implementation Issue of its Feature. With an Epic, there is no Verification Issue.
- Every leaf Issue's Verification has at least one item that observes the behavior or content that its own Requirements or Constraints ask for. A regression-only item, such as "existing tests pass" or "CI passes", does not count toward this, because it shows only that nothing broke. Such an item that came from the source stays in the list. When a leaf fails, stop as Step 4.6 says: the missing item is an addition, so it goes back to Step 3 for approval, never written in at Step 4. The one exception is a leaf whose every requirement a Verification Issue holds: its Target State and its Verification are exactly the fixed lines of `references/structure.md` § Verification Issues, with no list.
- No Mermaid node label (Step 3 preview, Epic body, or a container `Tn` body) contains a raw `"` — a title with a quote must use `#quot;` instead.
- Leaf bodies never contain a `{{Tn}}` or `{{Tn.m}}` token — that substitution syntax is container-body-only (the Epic for its `Tn` tokens, a container `Tn` for its own `Tn.m` tokens).
- Collect every `{{Tn}}` token appearing anywhere in the Epic body (diagram/table node labels, dependency-column references, prose) and confirm that set of ids exactly matches the set of `Tn` (leaf and container alike) about to be created — none missing, none referring to a `Tn` that doesn't exist. The diagram or table is the only place the Epic names each `Tn`, so a `Tn` with no dependency in either direction still needs its own node or row. Separately, for each container `Tn`, collect every `{{Tn.m}}` token in its own body and confirm that set exactly matches the set of its own `Tn.m` grandchildren — none missing, none referring to a different container's child. A given id may legitimately appear more than once within its own scope (e.g. once as its own row, again in another row's dependency column), so check set membership, not occurrence count.
