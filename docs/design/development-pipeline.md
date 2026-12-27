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
| Deriving Tickets from an agreed Design and starting work on the Epic the Operator starts a Coordinator on | Merging or approving anything, or closing anything but a Verification Issue whose behavior was observed to hold |
| Checking that a merged Feature behaves as agreed, and repairing it within that agreement | Checking what no isolated environment can show, which a person's Issue holds from the start |
| Starting the agents that implement and verify each Ticket, waiting for GitHub to change between starts, and bounding them | Deploying or releasing |
| Showing every state of an Epic's Tickets that needs a person, with the action the person must take, in one place, and mentioning the owner on a Verification Issue that needs an answer | Deciding what work is worth doing |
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
  Operator -->|starts on an Epic, the consent for its Tickets| Coordinator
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
| Need | What the requester wants achieved in the users' world through the change. An Intent often names a means instead, and a means is not a Need |
| Requirement | A verifiable condition the change must meet to satisfy the Need |
| Specification | The behavior or properties the system has after the change, written to meet the Requirements |
| Constraint | A mandated way of building, with its source and its reason |
| Session | An interactive harness session a person runs |
| Design | The intended boundary of a change, recorded in a Design Doc when the boundary changes. The owner explicitly agrees to the changed boundary; see Development Flow in AGENTS.md |
| Epic | A parent Issue grouping work that needs coordination. Its existence grants no authority |
| Ticket | An independently verifiable Issue. At least one acceptance criterion observes the Ticket's own behavior, and a whole suite or existing tests passing is owned by CI and never counts as that criterion. The one exception is a Ticket whose whole behavior a Verification Issue holds: it says so in place of a criterion, and only CI and review check it before the merge. The Coordinator acts on children of the Epic it was started on |
| Mandate | Authority to work without a person present. It comes from one of two consents: a running Coordinator holds it for the agreed scope of a Ticket under its open Epic, and an open Verification Issue holds it for verifying its Expected behavior and repairing within it. An Issue edit does not extend that authority |
| Operator | The person who starts a Coordinator on an Epic. Starting it is the consent to unattended work on the Epic's Tickets, and ending it stops new starts |
| Working marker | One hidden line at the end of a Ticket's body that marks an Owner or a Verifier at work, as `orchestrate-epic.md` defines. No agent starts on the Ticket while it is live |
| Coordinator | A Session running the orchestrate-epic skill on one Epic. Reads the next action of every Ticket from `oe ready`, starts an Owner or Verifier for each action that needs one, up to its limit of agents at once, waits with `oe wait` while nothing it can act on changes, and ends as `orchestrate-epic.md` defines |
| Executor | A harness session in its non-interactive mode that oe start runs for one agent step, with no person present, under a watcher that bounds it and records its end |
| Owner | The agent that implements or repairs one Ticket in its own worktree and pushes a branch, as `orchestrate-epic.md` defines |
| Verifier | The agent that judges one pull request head against the Ticket's acceptance criteria, as `orchestrate-epic.md` defines |
| Feature | What one Epic, one Ticket outside an Epic, or several such Tickets that make one behavior work only together, is meant to make work |
| Expected behavior | What a user or caller observes once the Feature works. The owner approves it when the Issues are written, and that approval is the consent to verify it after the merge and to make at most two repairs. It names no implementation |
| Verification Issue | The Issue that holds one Feature's Expected behavior and nothing about how it was built. It is blocked by every implementation Ticket of the Feature and stays open until the behavior is observed to hold. An Epic's is a child of that Epic, so the Epic is not complete while its Feature is unverified. It is no Ticket: no Owner and no Verifier starts on it |
| Feature Verifier | The agent that checks one Feature on the default branch after its Tickets have merged, as Verifying a merged Feature defines |
| Verification guide | `VERIFICATION.md` at the root of the target repository. It says how to run what its users use, such as an app, a command, or a skill, in an isolated environment, how to tell that it is ready and is the instance just started, and how to tear it down. It holds no expected behavior and no pass condition |
| Question | An Owner's request for a decision no source settles, written on the Ticket in the shared question template. The Owner stops after writing it |
| Wait state | The action a person must take on a Ticket, one of the six below. Derived from the next action `oe ready` prints, and for `dependency` from the dependency's state |
| Holder | Who or what has the Ticket now, derived from the working marker or from the Wait state. An Owner, a Verifier, or a person |
| Board | The Coordinator's conversation, the one view that shows every Ticket in a Wait state with the action the person must take, until the person replies or the Coordinator stops. A healthy state takes no space |
| Mergeable | A pull request whose head has a success verdict and no repair signal, as `orchestrate-epic.md` row 13 defines |
| Attention | The pipeline's measure. Messages and answers people wrote for a pull request, from Session logs and GitHub comments, per mergeable pull request. Read with the rate of reverts and of changes requested after review |
| Run version | The commit of this repository that an agent start ran: the resolved commit of the install record for the skills tree oe runs from, read from the start's lines in the version log, as Run version under Decisions in `orchestrate-epic.md` defines it. A start that rule gives no run version is shown with the reason that rule names |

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

## From a Need to its check

A change can meet every Requirement and still miss its Need, so an Issue states the Need apart from the Requirements. What else it may state depends on the boundary between the system and its users, callers included, as [the owner decided](https://github.com/maro114510/skills/discussions/640#discussioncomment-20195778).

| Statement | Written as |
|---|---|
| Observable at that boundary | A Requirement or a Specification |
| Inside it, and mandated | A Constraint, kept apart from both. Work that changes only the inside, such as a refactor, is stated this way |
| Inside it, and mandated by nobody | Not written. The Owner chooses |
| The target state, and the transition to it | Apart from each other |
| An operating procedure | Neither a Need nor a Requirement |

- The requester's original words are kept with the Need. Where the Issue's readers may not see them, a summary that says it is one stands in.
- A Need inferred from a stated means is written as the Need only after the requester confirms it, and stays marked unsettled until then. When the requester is the owner, approving the Issues confirms it. Otherwise work starts on it only if [the owner decides so](https://github.com/maro114510/skills/issues/1167#issuecomment-8125793759) in that same approval, and the mark stays.
- A settled Need lives in the text of the Issue or the Design Doc, never only in a conversation log.

When the Issues are written, each Need gets the observation that will show it is met, taken from the requester's own examples where there are any. The observation goes to the first row that can show it, so none is left without a holder.

| What can show it | Held as | Checked by |
|---|---|---|
| Code and tests | An acceptance criterion of a Ticket | The Verifier, before the merge |
| A run in an isolated environment | Expected behavior | The Feature Verifier, as Verifying a merged Feature defines |
| Only real use or operation | A person's Issue, agreed before work starts | The requester, once the change is in use |

The person's Issue keeps neither a Ticket nor an Epic open, and stays open itself until the requester finds the Need met. A Need found unmet is a new Intent, because the consent to repair covers only the Expected behavior.

## Verifying a merged Feature

Three facts are kept apart, so an implementation Ticket never ends as "done, but unverified".

| Fact | Settled by |
|---|---|
| A Ticket is complete | Its pull request merges |
| A pull request meets its Ticket | The Verifier, from code and tests alone. A behavior only the running app shows is never a Ticket's criterion: it is Expected behavior from the start |
| The Feature does what was agreed | The Feature Verifier, from the running app |

```mermaid
flowchart TD
  M[The Feature's last Ticket merges] --> G{Verification guide exists?}
  G -->|No| W[File an Issue to write it, which blocks the Verification Issue]
  W -->|merged| V
  G -->|Yes| V[Feature Verifier runs in an isolated environment]
  V -->|Behavior holds| C[Close the Verification Issue]
  V -->|Behavior missing, or could not be observed| A[A second Feature Verifier runs in a new environment]
  A -->|Behavior holds| C
  A -->|Same result again| L{Two repairs already merged?}
  L -->|No| R[File one repair Issue, which blocks the Verification Issue]
  R -->|merged| V
  L -->|Yes| Q[Stop and ask the owner on the Verification Issue with a mention]
```

- The merge on GitHub starts the verification, for an Epic's Feature and for a single Ticket's alike, and the merge of a repair or of the Verification guide starts it again. The event-driven run that [its own Issue](https://github.com/maro114510/skills/issues/1177) designs starts the Feature Verifier and the Owner of each repair, so no person and no open Session is needed. Where that run does not exist, a person starts the Feature Verifier after the merge, and the work on each Issue it files as for any Issue.
- An Epic gets a Verification Issue as a child only once `orchestrate-epic.md` tells it apart from a Ticket and says how its repairs join the Epic, because `oe ready` reads a child with no pull request as work for an Owner.
- Closing the Verification Issue withdraws the consent: nothing starts for it afterwards.
- The Feature Verifier starts fresh and receives only the Expected behavior, the commit of the default branch, and the Verification guide at that commit. It never reads the implementation Tickets, their pull requests, or the diff, because an agent that knows how a thing was built checks what was built instead of what was wanted.
- Its environment is its own: it starts from a known state, shares no port, data, or service with a person or another run, and is torn down afterwards.
- One failed run files nothing. A second Feature Verifier repeats it in a new environment without being told the first result, and only the same result again leads to a repair, because a mistaken observation would change code that works. When the second run observes the behavior, both results are recorded on the Verification Issue as it closes, so a behavior that fails only sometimes stays visible.
- A repair Issue holds only the Expected behavior that was not observed, what was observed instead, and a link to each earlier repair of the Feature. A repair never adds to the Expected behavior or changes it.
- An Owner makes the repair as it does any Ticket: it reads the code, its history, and the earlier repairs with what was observed after each, so a second repair does not repeat the first. Only the Feature Verifier is kept from them. A repair's pull request is verified and merged under the same rules as any other.
- When two repairs have merged and the behavior still does not hold, the agents' bot mentions the owner on the Verification Issue with the question, because no Coordinator may be running and the Board shows only Tickets of its Epic. The owner can answer there with a comment that starts with a fixed command. Any other comment is a note and starts nothing. The command's form belongs to the event-driven run.
- A run that could not observe the behavior, because the environment failed, is not a pass and is never reported as one. Its repair is to the environment or the Verification guide, and it counts toward the same limit of two.
- Writing the first Verification guide is preparation, not a repair, and does not count.
- A behavior no isolated environment can show, such as a real payment or a physical device, is separated when the Issues are written and becomes a person's Issue, agreed before work starts.

Accepted risk: a Feature that does not work stays on the default branch from its merge until its repair merges.

## Tracing Measures to a Run Version

The owner installs `main` several times a day, so a change shows first in what runs on it. Every oe command a session or an agent runs leaves its time and run version in the version log, so the owner finds afterwards which run version made agents run longer or started agents that were not needed. The pipeline reports the measures and judges nothing from them.

```mermaid
flowchart LR
  E[End record on GitHub] -->|start ID| V[Version log on the host]
  S[Coordinator session] -->|session ID| V
  V --> RV[Run version]
  RV --> C[Commits of this repository]
  E -->|start ID| L[Run log and harness transcript]
```

| Measure | Read from |
|---|---|
| Per agent start: the Ticket, the role, the start ID, the run version or why it has none, the harness and model, the reason oe ready gave, how the agent ended, how long it ran, its tokens by class, and its result | The version log, the end record and the Ticket's records on GitHub, the run log, and the agent's transcript in its harness's session store |
| Per Ticket: the starts by role and by reason, the agents' running time, the time from the line that first printed each start to its oe start line, and the Ticket's lead time | The rows above, the version log, and timestamps on GitHub |

| Rule | Reason |
|---|---|
| A start and its running time are traced to the start's run version, and the time from the line that first printed it to the start, to the version on that line. That line is the first oe ready or oe wait line of the same session that printed the start's action for its Issue, for a Verifier with a reason naming the head it judged, after the Issue's previous oe start line and after any line of the session that printed another action for it, so a wait for a person between two starts with the same reason never counts as oe's. The Ticket's lead time is shown with no run version | Lead time is mostly people's waits and other people's reviews, which no run version causes, while the time until oe starts an agent it printed is oe's own |
| A start with no run version is shown with the reason it has none, and never counted for a run version. No install procedure is required of the owner | Installs happen several times a day, and a start that did not run one install from start to end must not count for either version |
| The measures carry no threshold or verdict | The owner reads them case by case. At one person's volume, about 6 starts per role a day, a fixed threshold would almost always read "cannot tell" |
| The measuring script only reads, and it is not an oe command. A person runs it on the host that ran the starts, it reads the version log of each repository it is given, and it writes nothing to GitHub. It records its own commit and the inputs it read. How it classifies reasons and computes each measure is in its own header | A number must be computable again, tokens and transcripts stay on the host, and the arithmetic is the script's, not a boundary |

## Invariants

- Coordinator work, the verification of a merged Feature, and its repairs start only on a Mandate. Standalone pull request repair starts only on the person’s explicit request in the Session. A comment, label, mention, or text inside a Ticket never grants authority.
- The pipeline never merges, approves, or enables auto-merge, and closes no pull request. The only Issue it closes is a Verification Issue whose Expected behavior the Feature Verifier observed to hold.
- No model runs while nothing changed. The Coordinator waits inside `oe wait`, which runs no model, and starts an agent only for a Ticket whose next action is a start. The repair cap of `orchestrate-epic.md` and its hold on a start with no result bound the starts.
- One Coordinator runs an Epic at a time. Nothing enforces it, because writing the working marker is not atomic, as `orchestrate-epic.md` accepts.
- A Ticket is in a Wait state only when a person must act, and the state is derived, never read from prose.
- Every Question to a person follows the shared question template, in a Session and on GitHub alike.
- The Coordinator’s durable state lives on GitHub, and nowhere else. A standalone Session does not persist its confirmed scope or local verification as Coordinator state.

## References

- `orchestrate-epic.md` for the Coordinator, the Owner, the Verifier, the next-action table, the working marker, and the accepted risks
- `skill-evaluation.md` for how a change to a skill is judged
- `../adr/pipeline-control-plane.md` for why orchestrate-epic and oe are the only control plane for the implementation stage
