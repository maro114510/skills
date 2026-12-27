# Design Verification

## Intent

A design change to orchestrate-epic is checked by a model before any code implements it, so a defect in the design is found by a machine instead of by a careful reader or a run. The person who owns the design decides what must hold; the model only says whether the design written in `orchestrate-epic.md` makes it hold.

| Responsible for | Not responsible for |
|---|---|
| Whether the next-action table, the working marker, holds, answers, re-run requests, verdicts, and draft state of `orchestrate-epic.md` keep the properties below | Whether the properties are the right requirements, which the owner decides |
| Keeping the model and the Design Doc it checks in step | Whether `oe-ready.jq` implements the design |
| A counterexample a reviewer can read | An Issue's acceptance criteria, which CI and pr-verify observe by running |
| | Turning GitHub's response into facts, several Issues at once, two sessions, and concurrent edits of one Issue body |
| | A write to the draft state that fails, anything between oe verdict's head read, its status, and its mark ready, and a clone that opts out of the draft state |
| | The watcher, its time limit, and the run record that refuses a second start on the host |

When finding a defect conflicts with keeping the model small, finding the defect wins only for a defect of the kinds listed under Scope.

## Scope

The model holds one Issue. It keeps what the three known defects, the draft state's properties, and a merge that leaves the Issue open needed and nothing else:

| Kept | Because |
|---|---|
| A distinct identity for each agent start, and results that carry the start that produced them | A late verdict counted for a newer Verifier start |
| The order of events, with "newer than" read from that order and never from a flag set since a start | A re-run request stalled because an older working marker decided first |
| An answer that asks for no code change | An answer that changes no code led to a dead end |
| A clock that can differ between the host that writes a marker and GitHub | The marker's start time comes from the host, and `marker_grace` after an end is about the size of a skew |
| Whether the PR is ready for review, whether the person made its latest conversion to a draft, and a success that verified nothing | The draft state's properties read them. The person's only draft action is converting the PR to a draft to hold it |
| A merge whose closing reference leaves the Issue open, on a repository that deletes the branch on merge, whether the wait the person answers next is the hold for that merge, and an Owner that pushes after it | A merged PR whose branch GitHub deleted started an Owner on work that had merged |

An agent may outlive its marker and write a result after a later start, so the model lets any ended or outlived start emit its result. A stage below sets how many starts can still write at once; a later start drops the oldest, which then writes nothing, and the build prints this bound. A check can fail whatever the person's view, but only on the first commit an Owner pushes after a repair starts, and it can fail again after a rerun. oe reruns the failed check of a head once, and while the Issue waits on the person, they can rerun it too. A rerun that GitHub refuses reads as one that failed again.

The model keeps at most one unanswered merge that left the Issue open. A replacement PR can open and merge to close the Issue, but a second merge that leaves the Issue open while an earlier merge is unanswered is outside the search.

The model is searched in two stages. Each covers both views of the person, with and without clock skew:

| Stage | Starts that can still write at once | Search | What it says about a property that does not break |
|---|---|---|---|
| One writer | 1 | Every reachable state | It holds in the model |
| Two writers | 2 | The states nearest the start of the Issue, until 1,000,000 are found | No break was found in those states. A defect that needs two writers and appears only after a longer run of events is not found |

For "No dead end" and "Starts are bounded" the two-writer stage says less. Whether an Issue can still complete, or starts can go round for good, may depend on states past the bound, so the stage reports only a break it can prove within it.

## Properties

Each property names the Design Doc text it comes from. The owner approves the list, in their own language, before a model checks it, and approves each change to it.

| Property | Statement | From `orchestrate-epic.md` |
|---|---|---|
| No double start | No agent starts while the working marker is live | Invariants |
| A result belongs to its start | A push, a question, or a verdict gives a result, or ends a marker, only for the start that produced it | Working marker |
| A person's input takes effect | After an answer or a re-run request, the next read starts the agent it asks for, unless a fact newer than the input, or a fact about the Issue, its dependencies, the PR's state, or CI, decides first | Hold, Re-run request |
| No dead end | For each view the person can keep, every checked state of an open Issue has some sequence of agent results, CI results, time passing, and actions allowed by that view that ends with the Issue closed as completed. The person merges only a PR that oe marked ready for review. When answering the hold for a merge that left the Issue open, a person who sees no remaining work closes the Issue on GitHub, and a person who sees a defect asks to continue the work. At other waits, either person asks for code if none has been written. A person who sees a defect asks for a change. A person who sees none asks for a re-run where the Issue accepts one, and otherwise answers that no code changes, after which the Owner pushes nothing. While the Issue waits on them, either person can also rerun a failed check on the PR's head. States where the person deleted the branch, closed a PR without merging, or is holding a PR as a draft are outside this check | Purpose, Source of Truth |
| Starts are bounded | Between two inputs from the person, the number of agent starts is bounded | Repair signals, row 8 |
| Ready only when judged | oe marks a PR ready for review only on a head with a success verdict that verified something | Draft state |
| Not ready while repaired | From the start of an Owner until the next Verifier start, the PR is not ready for review by oe | Draft state |
| The person's draft holds | A PR whose latest conversion to a draft the person made is never marked ready by oe | Draft state |
| No redo after a merge | After a PR merges with the Issue open, no agent starts until the person answers the hold oe wrote for that merge, or a PR from the branch opens | Counting, row 3 |

A property is kept only with a change to the model that makes it fail, so a property that can never fail is not mistaken for one that holds. Each such change, and each known defect listed under Scope, is a switch in the model that restores it, and the build fails unless every switch breaks the property it names and every property has a switch. A property or a check weakened until it passes therefore fails the build, so the person states what must hold and the check, not a review, catches a regression.

## The Model

| Decision | Reason |
|---|---|
| Lean 4 without Mathlib, with a pinned toolchain | Its types reject a malformed model, and a rule of one table row can be proved over every state, not only the reachable ones |
| Written from `orchestrate-epic.md` alone, never from `oe-ready.jq`, and every rule cites the Design Doc text it encodes | A model copied from the code agrees with the code on every defect the two share |
| A term the Design Doc leaves undefined, such as which of two equal times is newer, is decided in the model and written back into the Design Doc in the same pull request | The model is where the ambiguity surfaces |
| Every property fails the build when it does not hold, and prints the shortest event path to the state that breaks it | A report that only prints passes CI |
| The build searches the reachable states as compiled code, in the two stages under Scope; a proof is optional | Trusting the compiler is far less of a risk than a model that misreads the design |
| With two writers the search stops at a bound instead of covering every state | It passes 5,000,000 states without an end, and a check no host finishes guards nothing. The design already keeps a replaced start from writing, so two writers arise only in the cases its Accepted Risks name |
| Each switch names the stage that can show its break: two writers for a late write that counts for a newer start, and one writer for the rest | The cheapest stage that shows a break keeps the check within minutes |
| A search that ends early for any reason other than the bound of the two-writer stage fails the build | A search that did not finish would otherwise read as a pass |
| Each state is kept as bytes that hold all of it, not as a hash | No two states can count as one, so no reviewer has to accept a chance of it |
| It lives under `formal/orchestrate-epic/`, outside `skills/` | A plugin install ships nothing of it |

## Operation

```mermaid
flowchart LR
  A["Design Doc PR changes a checked section"] --> B["Owner approves the property list"]
  B --> C["Model changed in the same PR, from the Design Doc only"]
  C --> D{"CI runs both stages of the model on the PR"}
  D -->|"A property fails"| E["The PR body shows the event path, and the Design Doc changes"]
  E --> C
  D -->|"All hold"| F["Merge the Design Doc"]
  F --> G["Implementation Issues start"]
```

| Rule | Detail |
|---|---|
| Checked sections | Every section of `orchestrate-epic.md` that a property cites: Purpose, Invariants, and Source of Truth |
| When the model runs | In CI, with `lake build` in `formal/orchestrate-epic/`, on every pull request that changes `orchestrate-epic.md`, this document, or `formal/`, because a change here can redefine a property without touching the model. The check on the pull request is the result, and a cancelled or missing run is no pass. No change needs a build by hand. One that changes the model's rules needs both stages to pass. One that changes under `formal/` at most the recorded hash needs the hash update described below, and CI repeats the search on the same rules |
| A Design Doc change that leaves the model alone | The model records a hash of the checked sections and of this document's Properties table, and the build fails when the hash differs, so a property weakened here does not pass on the old model. The search cannot replace this, because it never reads the documents. Updating it is a reviewed edit, and the pull request body says why the model still matches the changed text |
| Order | A child Issue that changes the next-action table starts only after the Design Doc change that defines it has merged with its model |
| Who writes the model | The agent that writes the Design Doc change. An implementation agent never edits the model to make its code pass |
| A defect the model finds | The pull request body quotes the event path and names the Design Doc change that removes it. The defect becomes a switch in the model, and the Issue that implements the fix replays the path as a test of the code |
| The toolchain | Changed only on purpose, in its own pull request |
| Checking the code against the model | Not yet. Once `oe-ready.jq` implements the current table, the model prints its decision for every reachable state and a bats test compares `next_action` with it |
| Removing the model | When three changes in a row to the checked sections find no counterexample, while a reader or a run still finds a defect there, the model is removed through a Discussion |

## Accepted Risks

- The model checks the properties it is given. A wrong or missing property passes, and only the owner's review of the list catches it
- The model is a translation of prose. A misreading in that translation passes unless a cited line shows it to a reviewer
- Until the code is checked against the model, `oe-ready.jq` can drift from a design the model has checked
- A hash change can be accepted without a real look at the model
- With two starts that can still write, only the first 1,000,000 states are searched. A late write by a replaced start that breaks a property only after a longer run of events passes the check, and so does an early dead end or endless round of starts that only states past the bound would prove. A switch shows only that the known late writes are still found

## References

- `orchestrate-epic.md` for the design the model checks
- `development-pipeline.md` for where a Design Doc change sits before an Epic
