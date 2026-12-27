---
name: tear-down
description: >
  Tear down the plan, design, or conclusion on the table instead of defending or polishing it: a blank-slate red-team pass that discards premises surviving only because "we already decided." Use to stress-test for fatal flaws, 「別コンテキストで敵対的にレビューして」「別セッションで批判的に見直して」. Not for why-man or pr-doc-review-pe.
argument-hint: "[optional: file path | PR number | issue URL]"
---

Tear down the design, plan, or conclusion just proposed instead of defending or polishing it. The only question that matters: would you arrive at this if you built it up again from scratch, using only what's actually true and actually required? Anything standing only because "that's what we already decided" gets discarded, not cleaned up.

If `$ARGUMENTS` points to a file, PR, or issue, read or `gh` it and tear that down instead of the live conversation; otherwise the target is whatever's currently on the table.

You reasoned your way to the current design, so you're anchored on it. A real blank slate can't come from inside your own context. Spawn a fresh general-purpose Agent that has never seen this conversation, hand it only the requirements and constraints, and let it derive an answer independently. Never use subagent_type: fork here — it inherits your conclusions and defeats the whole point of starting blank. Instruct it to justify every element of its answer against a requirement or constraint you gave it, and to name anything it can't justify that way as an assumption instead of building it in silently — that's how it surfaces rules the current design follows without anyone having stated them.

Before sending anything to that agent, separate fact from conclusion. A requirement only counts if you can point to where it actually came from: the user's own words, a file:line, a ticket. Anything you can't source is not ground truth, it's a premise the design is resting on — including a rationale stated in the design's own voice, like "because GDPR requires it." That phrasing explains why the design believes itself justified; it isn't evidence the claim is true. Treat unsourced items as suspect rather than handing them to the blank-slate agent as fact.

Compare what comes back against the current design. Sort every divergence into exactly one of three buckets, once: assumed but not actually required, required but dropped, or a tradeoff nobody checked. Verify each against real evidence — read the code, grep for it, pull the PR or issue — rather than taking either side's word for it or asking the user something you could have checked yourself. For a premise about how code, a tool, or the repository behaves, run a read-only command that can settle it when one exists before judging it. If you checked a premise only by reading, say so where you state the result. Then decide falls or stands and move on. Once a divergence is classified, don't reopen it — re-arguing a point you already settled in this same pass is not new scrutiny, it's stalling. What holds up under that scrutiny stands; what only survived because of inertia or an unverified premise falls, even if the rest of the design still leans on it.

If something that falls looks fatal — breaks correctness, is irreversible once shipped, contradicts a constraint someone stated earlier, or rests on a legal, security, or compliance claim nobody actually checked — stop and put it to the user directly with AskUserQuestion right then, not buried in a wall of text they might skim past.

Done when nothing is left standing only because no one re-checked it: every premise of the current design either holds up on its own, or has been named as one that doesn't. Say what falls and why; leave rebuilding the design to the user.
