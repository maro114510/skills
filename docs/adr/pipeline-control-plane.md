# orchestrate-epic and oe are the only control plane for the implementation stage

## Context

Two programs define what work is and when it may proceed. A pipeline with two such places lets the holder of the work also hold its definition, and the two disagree.

| Program | Model of work | State | Harness binding | Status |
|---|---|---|---|---|
| Intentline | Outcome, Grant, Evaluator, evidence records | Its own records | One harness's sandbox profiles | Development stopped |
| orchestrate-epic with `oe` | Ticket, claim, verdict | GitHub | Replaceable Executor | Shipped and running |

## Decision

orchestrate-epic and `oe` are the only control plane for the implementation stage in this repository. Intentline is a separate project that no skill, agent, script, or Design Doc here references or depends on. An idea from it is adopted only when an observed failure here calls for it, as a change to `oe` or to a skill.

## Rationale

| Alternative | Why it lost |
|---|---|
| Intentline as the control plane, orchestrate-epic as its GitHub delivery adapter | Reopens a stopped codebase, keeps the single-harness binding, discards a shipped loop |
| DeepSeek Harness dsh-superagent as the control plane | Developer preview that states breaking changes, runs with full operating-system access, binds the pipeline to one harness |
| Both programs for different scopes | The scopes overlap exactly. Both decide which Ticket starts next and what counts as done |

| Decisive reason |
|---|
| The Ticket, claim, and verdict model is the one the Tickets already use |
| A second definition of the same work costs more than porting the few intentline ideas with evidence behind them |

## Consequences

- Coordinator work has one definition: a Ticket under an approved Epic, read from GitHub by every stage. Interactive repair of an existing pull request, as defined in [Development Pipeline](../design/development-pipeline.md), does not enter that control plane or add another one.
- The separation of work acceptance from outcome acceptance is adopted, because Tickets kept ending with behavior nobody had observed. [Development Pipeline](../design/development-pipeline.md) defines it as the verification of a merged Feature, and its repairs are Tickets that `oe` runs, not a second control plane.
- Pullfrog, a hosted agent that `.github/workflows/pullfrog.yml` runs, is not a control plane: it starts no Ticket and, as `AGENTS.md` tells it, opens no pull request. It reviews pull requests, pushes a fix only to the pull request it was asked to fix, and merges what it approved, except on the paths that wait for the owner as code owner.
- The pipeline runs on the repository owner's token. A verdict can be forged, an Owner's unmarked comment reads as a person's and could answer its own Question, and a Ticket's Holder is a record rather than a separate identity. These remain the accepted risks of `orchestrate-epic.md`.
