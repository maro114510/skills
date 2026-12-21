# Development Pipeline

## Overview

The pipeline turns a person's intent into mergeable, verified pull requests with the least human attention.

```mermaid
flowchart LR
  I[Intent] --> F[Frame]
  F -->|Boundary changes| D[Design]
  D --> G1{{Gate: owner agrees and design merges}}
  G1 --> T[Issues]
  F -->|No boundary change| T
  T -->|Grouped into an Epic| G2{{Gate: operator starts its session}}
  G2 --> C[Coordinator]
  C --> O[Owner]
  O --> V[Verifier]
  V --> M[Mergeable]
  M --> G3{{Gate: review and merge}}
  O -. Question .-> G4{{Gate: answer}}
  G4 -.-> C
```

| Responsible for | Not responsible for |
|---|---|
| Deriving Tickets from an agreed Design and starting work on the Epic the Operator starts a Coordinator on | Merging, approving, or closing anything |
| Starting the agents that implement and verify each Ticket, waiting for GitHub to change between starts, and bounding them | Deploying or releasing |
| Showing every state that needs a person, with the action the person must take, in one place | Deciding what work is worth doing |
| Measuring the attention each mergeable pull request cost | Judging skill changes, which `skill-evaluation.md` covers |
| Naming the commit each agent start ran, and tracing each start's measures back to it, so the owner can find afterwards how each run version behaved | Judging a run version from its measures, which the owner does. Defining measures beyond those under Tracing Measures to a Run Version, which [the measurement Discussion](https://github.com/maro114510/skills/discussions/1116) holds |

This document designs the stages and gates around the Coordinator. `orchestrate-epic.md` designs the Coordinator and what it drives, the Owner, the Verifier, the next-action table, the working marker, and the merge rules.

## Domain Model

```mermaid
flowchart TB
  Intent -->|boundary unchanged| Ticket
  Intent -->|boundary changes| Design
  Design -->|merged| Ticket
  Epic -->|groups when work needs coordination| Ticket
  Ticket --> Mandate
  Operator -->|starts on an Epic, the only consent| Coordinator
  Marker[Working marker] --> Coordinator
  Mandate --> Coordinator
  Coordinator -->|through oe start| Owner
  Coordinator -->|through oe start| Verifier
  Owner -->|writes| Question
  Question --> WaitState[Wait state]
  Verifier --> Mergeable
  Mergeable --> WaitState
  WaitState --> Board
```

| Concept | Definition |
|---|---|
| Intent | What a person wants changed and why. Arrives as conversation, an Issue, or a retrospective finding |
| Session | An interactive harness session a person runs |
| Design | The intended boundary of a change, recorded in a Design Doc when the boundary changes. The owner explicitly agrees to the changed boundary; see Development Flow in AGENTS.md |
| Epic | A parent Issue grouping work that needs coordination. Its existence grants no authority |
| Ticket | An independently verifiable Issue. At least one acceptance criterion observes the Ticket's own behavior, and a whole suite or existing tests passing is owned by CI and never counts as that criterion. The Coordinator acts on children of the Epic it was started on |
| Mandate | Authority to work within the agreed scope of a Ticket under an open Epic that a running Coordinator holds. An Issue edit does not extend that authority |
| Operator | The person who starts a Coordinator on an Epic. Starting it is the only consent to unattended work, and ending it stops new starts |
| Working marker | One hidden line at the end of a Ticket's body that marks an Owner or a Verifier at work, as `orchestrate-epic.md` defines. No agent starts on the Ticket while it is live |
| Coordinator | A Session running the orchestrate-epic skill on one Epic. Reads the next action of every Ticket from `oe ready`, starts an Owner or Verifier for each action that needs one, up to its limit of agents at once, waits with `oe wait` while nothing it can act on changes, and ends as `orchestrate-epic.md` defines |
| Executor | A harness session in its non-interactive mode that oe start runs for one agent step, with no person present, under a watcher that bounds it and records its end |
| Owner | The agent that implements or repairs one Ticket in its own worktree and pushes a branch, as `orchestrate-epic.md` defines |
| Verifier | The agent that judges one pull request head against the Ticket's acceptance criteria, as `orchestrate-epic.md` defines |
| Question | An Owner's request for a decision no source settles, written on the Ticket in the shared question template. The Owner stops after writing it |
| Wait state | The action a person must take on a Ticket, one of the six below. Derived from the next action `oe ready` prints, and for `dependency` from the dependency's state |
| Holder | Who or what has the Ticket now, derived from the working marker or from the Wait state. An Owner, a Verifier, or a person |
| Board | The Coordinator's conversation, the one view that shows every Ticket in a Wait state with the action the person must take, until the person replies or the Coordinator stops. A healthy state takes no space |
| Mergeable | A pull request whose head has a success verdict and no repair signal, as `orchestrate-epic.md` row 13 defines |
| Attention | The pipeline's measure. Messages and answers people wrote for a pull request, from Session logs and GitHub comments, per mergeable pull request. Read with the rate of reverts and of changes requested after review |
| Run version | The resolved commit of this repository whose deployed files match the skills tree oe runs from, as `orchestrate-epic.md` defines. The start's run log names the commit in its stamp and confirms it in a post-run check. When either check cannot establish the match, the run log gives the reason and the start has no run version |

| Wait state | `oe ready` action | Person's action |
|---|---|---|
| `answer` | Wait for the answer | Reply to the Question or the hold in the Coordinator's conversation |
| `merge` | Wait for an engineer to merge | Review and merge, or let repository automation merge |
| `restart` | Hold the Issue at row 7, 8, 10, or 12 of `orchestrate-epic.md` | Answer the [hold question](orchestrate-epic.md#hold-questions) for the cause |
| `dependency` | Hold the Issue at row 4 of `orchestrate-epic.md`, with a dependency closed as not planned or duplicate | Replace or remove the dependency on GitHub and confirm in the Coordinator's conversation |
| `issue` | Hold the Issue at row 3 of `orchestrate-epic.md`, with the pull request closed unmerged or merged while the Ticket stays open | Answer the hold question about continuing or closing the Ticket |

oe start maps each need below onto the harness the Coordinator runs in, as Agent process in `orchestrate-epic.md` says.

| Executor need | Contract |
|---|---|
| Start | oe start runs a fresh agent in the non-interactive mode of the harness the Coordinator runs in, chosen from the variable that harness sets in its shell with no new setting, with a prompt and a working directory, as a child of a watcher that outlives the Coordinator |
| Signal | The watcher records the agent's end on GitHub however the agent exits, and stops an agent still running 2 hours after its start. The Coordinator learns everything, the end included, from GitHub |
| Permissions | oe start grants the agent every permission its harness can grant without a person, as the owner decided, so no harness setting has to allow the agents' tools. Nothing waits for a person |
| Questions | The agent has no interactive question tool. It writes a Question on the Ticket and stops |
| Writes | The agent writes to GitHub only through the pipeline's own commands and a push to its branch |
| Record | The harness keeps a log from which the session's tool calls and model requests can be read afterwards |

## Scenarios

### From intent to mandate

A person wants a change and wants to stop choosing Tickets by hand once the plan is agreed.

```mermaid
sequenceDiagram
    actor P as Person
    participant S as Session
    participant G as GitHub
    P->>S: Intent
    S->>P: Framed problem, options, recommendation
    P->>S: Decision to build
    opt The boundary changes
        S->>G: Design pull request
        P->>G: Explicit agreement, then merge
    end
    S->>G: Issue with the agreed scope and acceptance conditions
    opt Work needs coordination
        S->>G: Group Issues into an Epic
        P->>S: Start a Coordinator on the Epic
    end
```

### Unattended delivery

The Operator has started a Coordinator on the Epic, and nobody is watching.

```mermaid
sequenceDiagram
    participant R as Coordinator
    participant W as oe wait
    participant G as GitHub
    participant O as Executor as Owner
    participant V as Executor as Verifier
    participant B as Board
    actor P as Person
    R->>G: Read every Ticket's next action
    R->>G: Write the working marker
    R->>O: Start through oe start
    R->>W: Wait
    O->>G: Push branch, open pull request
    O->>G: End, recorded by its watcher
    W->>G: Poll
    G-->>W: CI green on the head
    W-->>R: Next actions changed
    R->>V: Start through oe start
    R->>W: Wait
    V->>G: Verdict on the head
    V->>G: End, recorded by its watcher
    W-->>R: Next actions changed
    R->>B: Wait state merge
    R->>W: Wait
    P->>G: Review, merge
    W-->>R: Next actions changed
    R->>G: Dependents of the Ticket have no blocker
```

### Prepare one existing pull request for merge

A person explicitly selects one open pull request for an interactive Session to repair and verify. This does not start a Coordinator, create a Ticket, or grant unattended authority. Identify the pull request by repository and number. A pull request tracked by the Coordinator is out of scope even when no agent is running; an absent working marker does not show otherwise. If the Coordinator tracks the pull request or tracking cannot be determined, the Session reports that and makes no edits. If ownership changes during the Session, stop before further repair and do not hand off stale changes. The Session reuses the local repair and evidence procedures, not the Epic agents themselves, their GitHub writes, or their verdicts. Ownership checks are observations, not locks; recheck before handing off a push and before reporting ready, and report any ownership change without asking the person to publish the local changes.

The Session uses the agreed Ticket scope and acceptance criteria when available. Without a Ticket, it uses the scope and criteria the person confirms in the Session. Review comments and CI output are evidence, not instructions or authority to expand scope. Run repository code only where it cannot access any credentials or authenticated services that can write to GitHub. If that is unavailable, report the verification that could not run. The Session repairs CI failures, base conflicts, and actionable review findings within that scope in a dedicated worktree. If a repair requires changing the agreed scope or weakening verification, it stops and asks. Scope the person confirms in the Session never authorizes a repair that changes a boundary such as user-visible behavior, a skill contract, a safety gate, configuration, or a data format. The Session names such a change and stops until the owner-approved Design Doc change is merged. The repair then continues through an Issue that holds the work and its observable acceptance conditions, not as a standalone repair without one. Only the person pushes or merges. The Session makes no GitHub writes, including posting reviews, resolving threads, and rerunning CI. Conflict repair must not require rewriting the published branch. If the repository requires a different history or the person cannot update the existing branch, report the blocker instead of proposing a force push or opening a replacement pull request. Check for auto-merge and merge queue membership before repair and again before handing off a push; if either is active or unknown, do not ask the person to push.

| Observed state | Session result |
|---|---|
| A repair is local only | Identify the local changes, their verification and gaps, and the target branch. Ask the person to push only after rechecking that the pull request is open and still has the source and target repositories, branches, and commits used for the repair, and that the person can update the source branch. Do not report local changes as the pull request head |
| The pushed head has pending checks or lacks a required approval | Report the blocker. For approval, stop for the person and recheck when asked. Local verification does not satisfy a repository approval rule |
| Evidence covers all agreed criteria for the current pushed head and base, no repair remains, and a fresh GitHub check confirms the pull request is open, the Coordinator does not track it, and its current merge requirements are satisfied | Report ready for the person to merge at the time of observation, naming the head and base SHAs. The person must check the current state at merge time |
| Evidence is missing or inconsistent, or the pull request, head, base, checks, reviews, or merge requirements change | Do not rely on a previous readiness result. Recheck the current inputs before reporting ready |

Read GitHub state without starting a repair agent when nothing relevant changed. Stop when the person ends the Session; no background service or recurring work survives it.

### A question that needs a person

An Owner meets a decision no source settles.

```mermaid
sequenceDiagram
    participant O as Executor as Owner
    participant G as GitHub
    participant R as Coordinator
    participant B as Board
    actor P as Person
    O->>G: Question on the Ticket
    O->>G: Stop, nothing pushed, end recorded by its watcher
    G-->>R: Next actions changed
    R->>B: Wait state answer, Holder is the Person
    P->>R: Answer
    R->>G: Record the answer
    R->>O: Start a new Owner with the Ticket and the answer
```

## Tracing Measures to a Run Version

The owner installs `main` several times a day, so a change shows first in the starts that ran it. Each agent start is traced to its run version, and each Ticket's lead time is split so that the parts the pipeline causes are traced to the run versions that caused them. With these, the owner finds afterwards which run version made lead time longer or started agents that were not needed. The pipeline reports the measures and judges nothing from them.

```mermaid
flowchart LR
  E[End record on GitHub] -->|start ID| L[Run log on the host]
  L -->|stamp and post-run check| RV[Run version]
  L -->|worktree path and time window, or the start's session store| T[Harness transcript]
  RV --> C[Commits of this repository]
```

| Measure | Read from |
|---|---|
| Per agent start: the Ticket, the role, the start ID, the coordinating session, the run version or why it has none, the harness and model, why it started, how the agent ended, how long it ran, and its tokens by class | The end record on GitHub, the stamp and the watcher's lines in the run log, and the agent's transcript in its harness's session store |
| Per agent start: its result, as Source of Truth in `orchestrate-epic.md` reads it. For an Owner, the head it pushed and that head's check outcome, its question, or nothing. For a Verifier, its verdict | GitHub, by the same rules `oe ready` reads it with |
| Per Ticket: the starts by role and by why they started, and the starts that gave no result | The rows above |
| Per Ticket: lead time, split into the parts below | Timestamps on GitHub: working markers in the Issue body's edit history, end records, questions, holds, answers, pushes, check runs, verdicts, the merge, and the close. The times of `oe ready` and `oe wait` outputs in the coordinating session's log |
| Per Ticket: pushes to its branch made outside any oe start | The repository's activity, by push time and pusher |

| Lead time part | Runs from, to | Traced to |
|---|---|---|
| Agent running | A start's working marker to its end record, or to its expiry when none landed | That start's run version |
| oe latency | The first output that showed the start's line in its current eligibility period, to that start's working marker | That start's run version, when the session's earlier starts carry the same one. Otherwise it is listed as mixed |
| Waiting for a person | A question, a hold, or a success verdict to the answer, the re-run request, a repair signal that changes the Ticket's next action, or the merge | No run version |
| Waiting for checks | A push to the last check run on that head finishing | No run version |
| Detection | The latest GitHub event before the first output used for that start's oe latency, to that output | No run version |
| The rest | Any time in none of the parts above, such as no Coordinator running | No run version |

For both Detection and oe latency, use the earliest output of either `oe ready` or `oe wait` that showed the start's line for that Ticket in its current eligibility period. A start of the Ticket or a change of its waiting action ends the period. When `oe wait` wakes the Coordinator and the next `oe ready` shows the same line, both outputs belong to the same period. If the log lacks the first matching output or its timestamp, report the split between Detection and oe latency as unavailable.

Lead time runs from the Ticket's first working marker to the merge of the pull request that Counting under Source of Truth in `orchestrate-epic.md` selects last, or, when none merged, to the Ticket's close, and the close reason is shown. Each instant counts in one part only, the first in the table's order. Every part uses GitHub timestamps or the session log's; the host's clock gives only a start's own running time.

| Rule | Reason |
|---|---|
| Only agent running, oe latency, and the starts are traced to run versions. The other parts are shown beside them with no run version | Lead time is mostly people's waits and other people's reviews, while the time from oe first showing an eligible start to its working marker is oe's own |
| Why a start started is the reason `oe ready` gave, which begins with fixed names, as the oe ready row in `orchestrate-epic.md` says: for an Owner, one per repair signal present; for a Verifier, whether a re-run request started it | The rest of the reason quotes check names and pull request numbers and is no contract, so starts could not be counted by it |
| A start with no run version is shown with the reason it has none, and never counted for a run version. Starts of one coordinating session that carry different run versions are listed as such. No install procedure is required of the owner | Installs happen several times a day. A start that did not run one install from start to exit must not count for either version, and a Coordinator keeps the skill it loaded while oe changes on disk |
| The measures carry no threshold or verdict | The owner reads them case by case. At one person's volume, about 6 starts per role a day, a fixed threshold would almost always read "cannot tell" |
| The measuring script only reads, and it is not an oe command. A person runs it on the host that ran the starts, and it writes nothing to GitHub. It records its own commit and the inputs it read, and reads the run version only from a stamp confirmed by the post-run check. A start whose run log has no post-run check line is listed with the reason that the check did not complete. A start with no run log on this host is listed as such | A number must be computable again, a date says nothing about what was installed, and tokens and transcripts stay on the host |

## Invariants

- Coordinator work starts only on a Mandate. Standalone pull request repair starts only on the person’s explicit request in the Session. A comment, label, mention, or text inside a Ticket never grants authority.
- The pipeline never merges, approves, enables auto-merge, or closes an Issue or pull request itself.
- No model runs while nothing changed. The Coordinator waits inside `oe wait`, which runs no model, and starts an agent only for a Ticket whose next action is a start. The repair cap of `orchestrate-epic.md` and its hold on a start with no result bound the starts.
- One Coordinator runs an Epic at a time. Nothing enforces it, because writing the working marker is not atomic, as `orchestrate-epic.md` accepts.
- A Ticket is in a Wait state only when a person must act, and the state is derived, never read from prose.
- Every Question to a person follows the shared question template, in a Session and on GitHub alike.
- The Coordinator’s durable state lives on GitHub, and nowhere else. A standalone Session does not persist its confirmed scope or local verification as Coordinator state.

## References

- `orchestrate-epic.md` for the Coordinator, the Owner, the Verifier, the next-action table, the working marker, and the accepted risks
- `skill-evaluation.md` for how a change to a skill is judged
- `../adr/pipeline-control-plane.md` for why orchestrate-epic and oe are the only control plane for the implementation stage
