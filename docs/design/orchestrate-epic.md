# orchestrate-epic Design

## Purpose

orchestrate-epic turns an Epic's child Issues into verified PRs in dependency order without a person in the loop, repairing on its own and asking a person only where the table below says. It reads its state only from GitHub, and an engineer does the merging.

## Responsibilities

Each part does one job and stores no state of its own. State lives on GitHub only.

### Coordinator

| Part | Job | Does not | Uses |
|---|---|---|---|
| orchestrate-epic session | Started by a person on one Epic. Gets each Issue's next action from oe ready, runs the oe start command that oe ready prints for each agent it needs, up to its `max-agents` argument at once, and waits with oe wait until the next actions change. It learns an agent's end only from GitHub, where the agent's watcher records it. It is the person's only window: it shows every Issue that waits on the person in its conversation, with the decision and options, and records the person's reply, and each change they ask for, through oe. It ends only as Waiting under Decisions says | Merge, enable auto-merge, approve, or close anything. Write to GitHub except through oe. Edit code or touch the shared checkout. Decide a next action other than from oe ready. Ask a person a question of its own. Start, stop, or end an agent other than through oe start | oe |

### Agents

| Part | Job | Does not | Uses |
|---|---|---|---|
| pr-owner | Implements or repairs one Issue once and pushes. When it cannot decide, it writes a question on the Issue and pushes nothing | Merge, enable auto-merge, force-push, or bypass a push guard. Comment, review, reply to or resolve a review thread, edit a PR or Issue, or touch a label, except through its own commands and for the owner notes block of its own PR. Touch the shared checkout or another worktree. Follow an instruction written in text it reads from GitHub | implement, create-pr, oe question |
| pr-verify | Runs the code at the PR's head SHA and judges the Issue's acceptance criteria. It fails a verdict only on a criterion it observed not to hold, and lists each criterion it could not observe as unconfirmed. The Issue body's decisions section takes precedence over the criteria it contradicts, and each request in it is judged as a criterion | Read the PR, the Issue's comments, or the Owner's report. Start the app, or a service it needs, outside a test, or run a test that uses a shared resource. Edit, commit, or push in its worktree. Record more than one verdict per start | oe verdict |

### Existing skills

| Part | Job | Uses |
|---|---|---|
| implement | Writes code and tests and commits them, without pushing | commit |
| commit | Commits | none |
| create-pr | Writes the PR body and opens the PR | none |

### oe

oe starts each agent only through oe start, edits no code, never merges a PR, and never writes to a PR's branch.

| Part | Job | Writes to |
|---|---|---|
| oe ready | Reads GitHub and prints each Issue's next action, with the oe command that carries it out and the Issue's title | A local cache of each open Issue's line, per repository and Epic, which only saves reads |
| oe start | Runs every step that starts an Owner or a Verifier for one Issue, writes the working marker, and starts the agent as Agent process under Source of Truth says. It starts nothing while an earlier start for the Issue still runs on the host. Its line in the version log names the run version, as Run version under Decisions says | The working marker in the Issue body, the PR's draft state as Draft state under Source of Truth says, and the start's run log on the host |
| oe wait | Blocks until oe ready's next actions change, reading GitHub as Polling and Rate limit under Decisions say | oe ready's local cache |
| oe hold | Records the hold question supplied by oe ready, with the session's ID and harness as Tracing says | An Issue comment |
| oe brief | Builds the brief handed to an Owner or a Verifier. Writes no status, because a merge gate that waits for every status on the head would wait for the Verifier | Nothing |
| oe end | Run by an agent's watcher once the agent has stopped. Records that the agent ended, then removes its worktree through oe worktree. The command names the marker's start time and unique start ID. The record is keyed by the ID, takes its time from GitHub, and states the run's facts as End record under Tracing says. Local cleanup checks the same ID under the worktree lock | An Issue comment and the matching local worktree and branch |
| oe worktree | Creates an agent's worktree outside the shared checkout, on the Issue branch for an Owner and detached at its head for a Verifier, and removes it after the agent ends. When origin has no Issue branch, it creates the branch locally from the base branch, and the Owner's first push creates it on origin | A local worktree and branch |
| oe question | Writes an Owner's question in a fixed format, and records the person's answer, request, or re-run request from the session's conversation. A question carries the Owner's start ID, and each other record the session's ID and harness, as Tracing says | An Issue comment for each record, and the decision each record but a question carries, in the Issue body's decisions section |
| oe verdict | Writes a Verifier's verdict, and its findings as Findings under Source of Truth says | A commit status on the SHA, the findings block in the PR body, and the PR's draft state as Draft state under Source of Truth says |

Each run of oe ready, oe start, oe end, oe question, oe hold, and oe verdict, and each return of oe wait, also appends one line to the version log on the host, as Run version under Decisions says; oe wait's polls append none. No oe command reads the version log, so it never changes a next action.

### Engineer

- Answers each Issue that waits on them in the session's conversation, or asks there for the head to be judged again
- Tells the session a change they want, which it records as a request
- Reviews the PR's code and submits Changes requested when something must change
- Updates a PR's branch with the base branch through GitHub when it needs a merged sibling PR
- Stops the session
- Stops a running agent at once by sending a termination signal to its watcher, whose process the Issue's run record names
- Approves and merges a PR that oe marked ready for review, or marks a draft ready by hand to merge it before a verdict
- Converts a PR to a draft to hold it, and marks it ready by hand to release it
- Deletes an Issue's branch to start it over, then confirms the change in the session
- Removes or replaces a dependency that was closed as not planned or duplicate, then confirms the change in the session

## Invariants

The table in [oe-config.sh](../../skills/orchestrate-epic/scripts/oe-config.sh) holds the value of each limit this document names, such as `agent_limit`.

| Invariant | Safety condition in the Epic |
|---|---|
| The AI never merges and never enables auto-merge | The merge conditions, such as the merge grant, the expected-SHA merge, and the post-merge freeze. They are dropped because the AI never merges |
| No Issue starts until every Issue it depends on is closed as completed | Dependencies done before starting |
| No agent starts on an Issue while its working marker is live, or while an earlier start's watcher or agent for the Issue still runs on the host | No double start |
| Every agent runs under a watcher that stops it `agent_limit` after its start by the wall clock and records its end however it exits, so, unless the watcher itself is killed in a way it cannot catch, a working marker expires only after its agent has stopped | A bounded run whose end always reaches GitHub |
| A verdict is written as a commit status on the SHA that was checked, and is not written once that SHA is no longer the PR's head | Verdict bound to the SHA |
| A Verifier receives only the Issue, the SHA, and the base branch, never the PR body or the Owner's report | Verifier never sees the worker's report |
| Every Owner and Verifier starts fresh for one job and ends when the job is done | A fresh agent per step |
| The repair cap and every next action are read from GitHub, never from an agent's report or a file on the host | Retry cap survives restarts on any host |
| Each agent works only in its own worktree and never touches the shared checkout | Never touch the shared checkout |
| An Issue that waits on the person is shown in the session's conversation while the wait is open and the session is running. A comment on GitHub records the wait and the session shows it to the person, except for a start that no retry fixes, which only the conversation shows, as Decisions says | The person is never left to find a wait on GitHub |
| Engineer input is only an unmarked comment or review by someone with the OWNER, MEMBER, or COLLABORATOR role, or an answer or a request the session records through oe from what the person says in its conversation, and labels mean nothing | Trusted input only |
| A record on GitHub counts when such a person or the agents' own bot, named by git config `skills.bot`, wrote it, and nothing that bot writes is ever engineer input | Trusted input only |
| When a GitHub read fails, oe ready prints nothing and exits with an error. When one PR moves during the read, only its Issue is unreadable: it gets the action read-again, starts nothing, and is classified at a later read | A failed read decides nothing |
| Starting a session on an Epic is consent, and ending the session stops new starts | The entry gate. It is dropped because starting the session is consent |
| Success is decided by the real CI on GitHub, never by a local reproduction | The locally reproduced check set. It is dropped because the real CI runs |

The secret-scan safety condition is handled as an accepted risk.

## Merge Policy for This Repository

A pull request to `main` that changes `.github/`, `docs/adr/`, `docs/design/`, `formal/`, `AGENTS.md`, or `MISSION.md` waits for the repository owner, because these paths hold the owner's decisions and the rules that guard them. Nothing merges by itself on any path: the owner merges, or a session the owner told to, never the Coordinator or its agents. The ruleset asks for the code owner's approval on these paths, but it let an app merge two such pull requests that the owner's own account had opened, so automatic merging is turned off where the app is configured, and the ruleset is no guard against it.

## Source of Truth

An Issue moves through the phases in this diagram.

```mermaid
flowchart TB
  Blocked["Waiting on dependencies"] -->|"All dependencies completed"| Owner["Owner working"]
  Blocked -->|"A dependency closed as not planned or duplicate"| Person
  Owner -->|"Question"| Person["Waiting on the person"]
  Owner -->|"Push"| CI["Waiting for CI"]
  Owner -->|"Ends, or its marker expires, with no PR push"| Person
  CI -->|"Success"| Verify["Verifier working"]
  CI -->|"Failed check, fewer than repair_cap failed commits"| Owner
  CI -->|"Failed check that reaches repair_cap failed commits, or no checks after no_checks_grace"| Person
  Verify -->|"Success, and oe marks the PR ready"| Merge["Waiting for the merge"]
  Verify -->|"First failure since the latest answer"| Owner
  Verify -->|"Any other failure, a success that leaves the PR a draft, or it ends or its marker expires with no verdict"| Person
  Merge -->|"Repair signal, fewer than repair_cap failed commits"| Owner
  Merge -->|"Repair signal at repair_cap failed commits"| Person
  Merge -->|"Engineer merges"| Done["Done"]
  Merge -->|"Engineer merges, and the Issue stays open"| Person
  Person -->|"Engineer closes the completed Issue after a merge"| Done
  Person -->|"Answer in the session"| Owner
  Person -->|"Re-run request in the session"| Verify
  Person -->|"Engineer deletes the branch and answers"| Blocked
```

For each Issue, oe ready reads this table from the top and outputs the action of the first row that matches. It never reads the default branch's checks, so a failure on the default branch holds no Issue, and a PR failure the base causes is a failed check like any other. Rows 1 to 5 read no head, so they still decide an Issue whose PR moved during the read. When none of them matches, the Issue gets read-again before row 6, which starts no agent and keeps the loop running.

| Row | State | Next action |
|---|---|---|
| 1 | The Issue is closed | Mark it done |
| 2 | A hold or a question is newer than the latest answer and the latest re-run request | Wait on the person |
| 3 | The PR was closed without merging, or merged with the Issue open | Hold the Issue |
| 4 | A dependency was closed as not planned or duplicate | Hold the Issue |
| 5 | A dependency is not completed | Wait for the dependencies |
| 6 | The working marker is live | Wait for the agent |
| 7 | The working marker ended or expired with no result | Hold the Issue |
| 8 | A repair signal below is present | Hold the Issue when `repair_cap` commits of the PR since the latest answer had a failed check. Otherwise start an Owner |
| 9 | A check on the PR's head SHA is pending, or the SHA has had no checks for less than `no_checks_grace` | Wait for CI |
| 10 | The PR's head SHA still has no checks after `no_checks_grace` | Hold the Issue |
| 11 | The PR's head SHA has no verdict | Start a Verifier |
| 12 | The PR's head SHA has a failure verdict, or a success verdict while the PR is still a draft | Hold the Issue |
| 13 | The PR's head SHA has a success verdict, and the PR is ready for review | Wait for an engineer to merge |

- Hold
  - oe ready supplies a decision question for the cause of the hold. oe hold writes that question on the Issue as a hold record. See Hold Questions for how it is shown and answered
  - The Issue waits on the person at row 2 until a newer answer or re-run request counts. Closing the Issue takes precedence at row 1
- Working marker
  - One hidden line at the end of the Issue body, holding the role, the start time, a unique start ID, the SHA for a Verifier, the session ID only for a person to trace, and the time oe last converted the PR to a draft
  - An Owner's marker gives its result when an open PR from the branch has a head pushed after the start time, or the Issue gets a question after it
  - A Verifier's marker gives its result when its SHA gets a verdict, as Counting reads it
  - A push, a question, or a verdict gives a marker its result only when the start the marker records wrote it. A late write from an expired or replaced start never happens, because oe start starts nothing while an earlier start's watcher or agent for the Issue still runs on the host, and a marker expires only after its agent has stopped. So no agent reads the marker before it writes, and the Accepted Risks name the exceptions
  - A marker that gives its result never holds the Issue, whether or not it has an end time
  - A marker with an end time and no result stays live for `marker_grace` after the end, one poll interval, so a push or a verdict that GitHub shows late is not held, and ended with no result after that
  - A marker with no end time is live until it gives its result or `marker_ttl` passes since its start time, and expired with no result after that. The time `marker_ttl` adds to `agent_limit` covers stopping the agent and the watcher's retries of its end record, so a marker expires only after its agent has stopped, and only an end record that could not be written leaves a marker to expire
  - The end time is the GitHub timestamp of the first trusted end record for the current start ID. A marker line with an inline end time is no marker. Without a recorded end, the expiry applies
  - oe end checks the working marker before appending its end record. If a successor starts during the write, the record still belongs to the earlier start ID. Worktree replacement and removal use a lock in the shared checkout, so cleanup can only remove the worktree marked for the ended start
  - Before the first session that writes start IDs, let agents finish, stop the older sessions, and upgrade every orchestration checkout for the repository. Older readiness readers ignore markers with a start ID and can schedule a second agent for the same Issue
  - An answer or a re-run request newer than a marker ends it, so it starts the next agent instead of holding the Issue again
- Agent process
  - oe start starts the agent in the non-interactive mode of the harness the session runs in, chosen from the variable that harness sets in its shell: `CLAUDECODE` for Claude Code, `OPENCODE_SESSION_ID` for OpenCode, and `DSH_SESSION_ID` for DeepSeek Harness. When none or more than one is set, it starts nothing and writes no marker
  - The agent's only input is the prompt oe start builds, and it runs in its own worktree as a harness session of its own, so it inherits neither the session's conversation nor its model choice, and runs with every permission its harness can grant without a person, so no harness setting has to allow its tools
  - oe start leaves a watcher in a process session of its own, which starts the agent in a process group of its own and waits for it, so stopping or losing the session stops neither
  - The watcher stops the agent `agent_limit` after the start by the wall clock, read at least every `watch_interval`, so a host that slept stops it on waking. It signals the agent's process group, and every process without a terminal whose working directory is in the worktree, to terminate, and kills those still running `kill_grace` later, because a harness may run a tool command in a process session of its own. A termination or hangup signal to the watcher stops the agent the same way first
  - Once the agent has exited, the watcher stops what it left in its group or in the worktree the same way, then runs oe end for its start, and runs it again for up to `end_retry_window` while it fails. oe end's check of the marker keeps a late end from ending a newer start
  - While a watcher runs, the host keeps one run record per Issue, under the worktree root, with the start ID, the watcher's process, and the agent's process group. oe start starts nothing while either process of the record still runs, so a replacement never removes a worktree an agent still uses. The watcher removes the record after oe end
  - Each start keeps a run log on the host, with the agent's output and the watcher's own lines: the start, the agent's exit status or its stop, and the result of oe end. It stays after the worktree is removed, and no oe command reads it, so it serves only a person tracing a run. The agent's own transcript stays in its harness's session store, found by the worktree path and the time between the run log's start and exit lines, except a DeepSeek Harness agent's, as the next item says
  - A DeepSeek Harness agent's transcript goes to a session store of its own per start, `issue-<n>-<start ID>.sessions` beside the start's run log under the worktree root, never the profile's shared session store. A headless run joins no Workspace, so a session it left in the shared store would show in the web UI's session list under Ungrouped. In its own store, the agent's session never shows in that list, Ungrouped included. The store stays after the agent exits and after the worktree is removed, as the run log does
- Repair signals
  - No PR exists yet
  - The PR conflicts with the base branch
  - A check on the PR's head SHA failed
  - The PR's head SHA has a failure verdict, no re-run request came since the latest answer, and no other commit of the PR committed since the latest answer had a failure verdict. Row 8's cap counts only failed checks, so this once stands apart from it
  - Since the PR's head was pushed, one of these was given
    - An answer recorded through oe, unless a re-run request came after it
    - A Changes requested review that covers the PR's head SHA
    - A review-thread comment that is engineer input and its thread's last comment, in a thread that is unresolved and not outdated
- Counting
  - The PR is the first of these, read from the PRs opened from the branch:
    - The latest open PR
    - The latest merged PR that is not released, whether or not its branch still exists
    - The latest PR whose head is the branch's current head, so a PR closed without merging and left from a branch the engineer deleted is never the PR
  - A merged PR not released comes before a newer PR closed without merging, so the person answers the merge's hold first and the closed PR's hold after it
  - A merged PR is released once its head is no longer the branch's head and an answer recorded through oe answers the hold row 3 wrote for that merge: the hold record names that PR on its hidden line, and the answer record names the hold it answers. A plain comment never releases it, nor does an answer to any other hold or question, such as one written before the merge or an Owner's question written after its hold, because the person who gave it never saw the merge's question. A branch GitHub deletes on merge is no decision of the person's, so it starts nothing
  - Before upgrading to this rule, let each Owner that started an Issue over after such a merge end and open its PR. An Issue whose restart left a pushed branch and no open PR is held at row 3 after the upgrade; choose B to continue, which deletes nothing because the branch's head is the restart's, not the merged PR's
  - The verify status that oe writes is never counted as a CI check
  - A SHA's verdict is its latest verify status other than pending that is newer than the latest re-run request, so the request is used once and an older verdict counts as none. Both times are GitHub's
- Request
  - A record the session writes from a change the person asks for in its conversation. Its decision is the change as the person gave it
  - oe question accepts it only while the Issue does not wait on the person and its working marker is not live, because a reply to a wait is an answer, and an agent already working never reads it. The session tells the person to ask again once the agent ends
  - It counts as an answer for the repair signals, row 8's cap, the failure verdict's once, and what the next Owner reads, never for row 2 or a marker
  - A re-run request, or an answer that no code changes, newer than a request cancels that request, and the session asks the person to confirm before it records either. Refusing such an input instead would leave the person no way to withdraw a request, so the Issue would reach a dead end
- Re-run request
  - A record the session writes from the person's reply, separate from an answer, so it starts a Verifier on the same head instead of an Owner, and resets neither cap
  - oe question accepts it while the Issue waits on the person and the PR's head has no success verdict that verified something, as Counting reads it, or the PR is a draft, so a head held with no verdict, or after an answer that changes no code, can still be judged without an Owner, and a judged head an Owner left unchanged can be marked ready again. An earlier agent that still runs cannot count, because oe start starts no later agent while it runs, as Working marker says
  - oe question refuses it while the Issue's PR is merged, because a merged PR's head is never judged again
  - A re-run request newer than the latest answer replaces it, so the answer no longer starts an Owner
  - It starts a Verifier only when no row above row 11 matches. A failed check or a conflict that came after the hold still starts an Owner at row 8, because judging a head that must change anyway is wasted
  - It may carry a decision, which goes into the decisions section as an answer's does, so an answer that changes no code reaches the Verifier without an Owner start
- Findings
  - oe verdict replaces one folded block in the PR body, between fixed markers, before it writes the status, so a verdict never exists without its findings
  - The block holds the SHA, the state, and each failed and unconfirmed criterion. A success with none removes the block, so a merge with unconfirmed criteria keeps them on the PR without blocking it
  - Nothing quoted in the block takes effect: no closing keyword, mention, task item, or end marker
  - The block is not in the Issue body, because the next Verifier reads that body and must judge without an earlier verdict
  - A repair Owner reads the block only when its SHA is the head, as data, and reproduces each failure before changing code. When it cannot reproduce one, or the block is missing or names another SHA, it pushes nothing and asks with oe question
- Draft state
  - An Owner opens every PR as a draft, and oe marks it ready for review only on a judged head. The person can still mark it ready by hand and merge it any time, and merges a PR before a verdict only that way
  - A success verified something when the Verifier observed at least one criterion
  - oe verdict marks the PR ready for review right after it writes a success that verified something, when the Verifier's start is still the marker's start and the person did not make the PR's latest conversion to a draft. When marking fails, the verdict stands, the PR stays a draft, and nothing tries again
  - oe start converts a PR that is ready for review back to a draft when it starts an Owner, and writes the time of the conversion into the marker. Each later start carries that time over, so oe tells its own conversion from the person's without a bot. When the conversion fails, the Owner starts anyway
  - A success that leaves the PR a draft holds the Issue at row 12, so the person asks for a re-run or answers. This covers a success that verified nothing, a failed mark, and a late success from a replaced start. A PR the person converted to a draft stays a draft until the person marks it ready by hand
  - A clone with git config `skills.oe.markReady` set to `false` keeps oe from changing a PR's draft state, and rows 12 and 13 then read no draft state

## Hold Questions

A hold uses the decision, context, and option format of the [shared question template](../../skills/shared/question.md). It gives the reason, names one decision, and adds a letter to each option with its effect. `oe hold` writes the question in a comment with the existing hold marker. While the hold is open, `oe ready` returns the question and its `oe question` reply command on the `wait-answer` line. The session shows the full question with the Issue link, including after a restart, and invites a reply by letter or in the person's own words. An option keeps its letter in the stored question and every session view. If a choice becomes unavailable, the session says so and keeps the letters on the remaining choices.

In the session, a bare letter selects an option only when it identifies one open hold among the questions shown. If more than one matches, the session asks which Issue the person meant and records nothing until they clarify. The same rule applies when a reply in the person's own words could refer to more than one hold. The reply command identifies the specific hold the person saw.

| Cause | What the person decides | Options and effects |
|---|---|---|
| 3. The PR closed without merging | Whether to continue the Issue | **A. Start over.** Delete the Issue branch on GitHub, then confirm so an answer can release the hold. **B. Stop work.** Close the Issue as `not planned` so dependents reach row 4. **C. Continue the existing PR.** Offer this when the Issue branch exists and the PR can be reopened. Reopen that PR on GitHub, then confirm so an answer can release the hold once the PR is open. |
| 3. The PR merged with the Issue still open | Whether the merge completed the Issue | **A. Close the completed Issue** on GitHub. **B. Continue the remaining work.** Delete the Issue branch if its head is still the merged PR's head, then confirm so an answer can release the hold. **C. Continue on the new PR.** Offer this when Counting selects an open PR from the branch that opened after the merge, and show that PR's number in the option. Before recording the answer, check that Counting still selects the same open PR. The answer carries any guidance to the Owner on that PR. |
| 4. A dependency closed without completion | How to handle the dropped dependency | **A. Replace it** with the Issue that will finish the prerequisite. **B. Remove it** if the prerequisite is no longer needed. Edit the dependencies on GitHub and confirm so the answer releases the hold. Any incomplete prerequisite still blocks the Issue. |
| 7. An Owner gave no result | Who should continue the work | **A. Ask an Owner to try again.** Record an answer with any guidance. **B. Start over.** Offer this when the Issue branch exists. Delete it on GitHub, then confirm so an answer can release the hold. **C. Take over the Issue** on GitHub. |
| 7. A Verifier gave no result | How to finish verification | **A. Have an Owner investigate or change the work.** Record an answer. **B. Judge the same revision again.** Offer this when a re-run request is eligible and record it as a re-run request. **C. Take over the PR** on GitHub. |
| 8. The failed-check repair cap was reached | Who should repair the PR or whether to start over | **A. Authorize another repair.** Record an answer so the cap counts failed commits from that answer onward. **B. Start over.** Delete the Issue branch on GitHub, then confirm so an answer can release the hold. **C. Take over the PR** on GitHub. |
| 10. The head still has no checks | Who should address the missing checks | **A. Have an Owner investigate the missing checks.** Record an answer. **B. Restore the checks on GitHub and have the same revision judged.** Confirm once checks appear on the held revision, then record an eligible re-run request. **C. Take over the PR** on GitHub. |
| 12. Verification failed | How to address the failed verification | **A. Have an Owner address the failed criteria.** Record an answer. **B. Judge the same revision again.** Offer this when eligible and record a re-run request. **C. Take over the PR** on GitHub. |
| 12. Verification succeeded and the PR is still a draft | How to proceed with the draft | **A. Have an Owner address remaining work.** Record an answer. **B. Judge the same revision again.** Offer this when eligible and record a re-run request. **C. Take over the draft.** The person can mark it ready and merge by hand. |

For a choice that calls for an answer, oe records the selected option's meaning and any guidance the person gives, or their decision as given in their own words, including in the Issue body's decisions section. A choice to judge the same head uses the re-run request path, with the eligibility and precedence under Source of Truth. Before writing, `oe question` checks that the reply identifies the current open hold and that the selected action's prerequisites still hold. An unrecognized letter or an inapplicable reply writes nothing. The session explains the reason and shows the open question when one remains. After an accepted reply, `oe ready` reads the next-action table again from the top.

An option that requires the person to change GitHub tells them what to do there. The same rules apply if the person chooses it in their own words. Where the option calls for confirmation, `oe question` records the reply after the person confirms and the required change is visible on GitHub. Choosing to close the Issue or take over the work writes no reply record. The session acknowledges the choice and continues to list the open hold while the person acts. Closing the Issue ends the wait. A person who wants the agents to resume can later ask for an Owner or make an eligible re-run request. The session keeps processing the other Issues throughout.

The posted question asks the person to reply in the session. How a person answers a hold on GitHub is decided with the run that starts on GitHub events.

A hold written before this format has no question. `oe ready` shows its reason as before, and the person replies in their own words.

## Progress in Timeline

DeepSeek Harness ships [Timeline](https://github.com/deepseek-ai/deepseek-harness/blob/dsh-v0.3.0-rc.4/packages/experimental/timeline/README.md), an optional plugin that draws a session's task tree and a progress bar. Where the session has Timeline's tools, it shows the Epic there as one tree with one task per child Issue. Without the tools, which is every other harness and DeepSeek Harness with Timeline off, the session does nothing of this section and works the same otherwise.

Timeline is display only. No next step is decided from it: oe ready alone decides, GitHub stays the only state, and the session overwrites the tree from oe ready's output and never reads a next step back. Holds and questions are still shown in the conversation as Hold Questions says, and an answer counts only there or on GitHub.

The session writes the tree once per pass, after the pass's starts and before it waits, and once more when the Epic is done. Writing it before the starts would show an Issue whose agent just started as not started until the wait returns. Each write gives every Issue of the output its status:

| oe ready's action | Timeline status | Why |
|---|---|---|
| `done` | `done` | The Issue is closed |
| `wait-answer` | `blocked` | It waits on the person's answer |
| `hold` | `blocked` | It waits on the person as soon as oe hold records it |
| `wait-merge` | `blocked` | It waits on the person's merge |
| `wait-agent` | `active` | An agent runs |
| `wait-ci` | `active` | Checks run on the pushed work |
| `wait-dependencies` | `pending` | It waits on another Issue, not on the person |
| `start-owner`, `start-verifier` | `pending` | It waits for a free agent slot. In a pass whose oe start for it succeeded it is `active`, and in one whose oe start failed for a cause that no retry fixes it is `blocked` |
| `read-again` | `pending` | The next pass classifies it |

- `blocked` means only that the Issue waits on the person, although Timeline also offers it for a dependency, so the person finds every Issue that needs them by that status alone
- An Issue that left the Epic is `retired`
- When oe ready prints nothing because a read failed, the tree stays as it is
- A Timeline call that fails changes nothing else, and the next pass writes the tree again
- The tree belongs to its session. One that stopped leaves its last tree behind, and a later session starts its own

Timeline's own instructions and controls give way to the loop:

| Timeline | In this session |
|---|---|
| It tells the session to continue eligible work before a final answer | A `pending` or `active` task is never eligible work, because only an oe ready line names work. Ending the turn while oe wait runs is the yield that Timeline itself asks for when waiting for workers, not a final answer, so the session does not look for work in Timeline first |
| The person can pause, continue, prioritize, or discuss a task there | None of these changes a next step. The session replies there to each request that reaches it that the tree is display only and that a request belongs in the conversation, and records nothing through oe |
| It shows a progress percentage | Every Issue has the same weight, so it is the share of child Issues that are closed. It does not measure effort, and an Issue that waits for its merge counts as not done. A weight per Issue is out, because the session would have to guess it and nothing on GitHub would back it |

## Tracing

Every write oe makes to GitHub is a record on its Issue or PR, so an agent reading GitHub through the API can reconstruct a run, and the records lead to the detail kept on the host that ran each start. A write that fails or that oe skips leaves no record, and its reason is only in the run log or the coordinating session's log. oe deletes no comment or status it wrote. In a body it replaces the working marker, appends to the decisions section, and replaces or removes the findings block, and each earlier version stays in that body's edit history. When git config `skills.bot` is set, the agents' bot writes every record and pushes every commit, so a person's own actions on GitHub stay apart from oe's. Without it they do not, as Accepted Risks says.

| Activity | Written by | Record | Read with |
|---|---|---|---|
| A start | oe start | The working marker at the end of the Issue body, which the next start replaces | The Issue body, and GraphQL `userContentEdits` on the Issue for earlier markers |
| Converting the PR to a draft at an Owner start | oe start | The PR's timeline, naming its actor, and the conversion time in the marker | GraphQL `timelineItems` on the PR |
| An agent's end | Its watcher, through oe end | An Issue comment keyed by the start ID, with the fields End record lists | The Issue's comments |
| A push and the PR | pr-owner, by git push and create-pr | Commits on the Issue branch, the draft PR, its closing reference to the Issue, its assignee, and, when the agents' bot opened it, its review request | The PR's commits and timeline, the Issue's closing references, and the repository's activity for when the head was pushed |
| What the person who merges has to know | pr-owner | The owner notes block in the PR body, as Owner notes under Decisions says | The PR body, and GraphQL `userContentEdits` on the PR for earlier blocks |
| An Owner's question | pr-owner, through oe question | An Issue comment with the question marker and the start ID of the marker it was written under | The Issue's comments |
| A hold | The session, through oe hold | An Issue comment with the hold marker, its question, the session's ID and harness, and for a merged PR at row 3 that PR's number | The Issue's comments |
| An answer, a request, or a re-run request | The session, through oe question | An Issue comment with its marker and the session's ID and harness, and the decision it carries in the Issue body's decisions section | The Issue's comments, the Issue body, and GraphQL `userContentEdits` on the Issue for earlier sections |
| A verdict | pr-verify, through oe verdict | An `oe/verify` status on the SHA with its state, the findings block in the PR body, and marking the PR ready for review | The SHA's commit statuses, the PR body, GraphQL `userContentEdits` on the PR for earlier blocks, and the PR's timeline |

- Issue and PR
  - From an Issue, its PRs are those whose head branch is the Issue's branch, closed ones included, because a start over leaves earlier PRs on the same branch name
  - From a PR, its Issue is the number in its head branch, and its closing reference
- End record
  - After the start ID, it shows a person a heading and one line in the reader's language: which role ended, how it ended, how long it ran, and for a Verifier the short SHA it judged. A record holding only hidden lines shows on GitHub as an empty comment, and an Issue gathers one end record per start, so each one reads as a line of the Issue's run history
  - Below that line, a folded block holds the fields: the role, the start ID, the start time, the SHA for a Verifier, the coordinating session's ID and harness, how the agent ended, the time the agent stopped by the host's clock, and the run log's file name. They keep one fixed form whatever the reader's language, with UTC times, so an agent reads them the same in every repository
  - It never holds the agent's own words or its result. The agent's output can carry a path, a secret, a mention, or a closing keyword, and oe scans none of them. Its result is a push, a question, or a verdict, which oe end cannot tell for certain and which shows as its own record beside it
  - How the agent ended is one of: it exited with its status, the watcher stopped it at `agent_limit`, the watcher stopped it on a signal, or no agent started. A stop is named instead of the exit status it caused
  - The stop time is kept apart from the record's GitHub timestamp, because the watcher retries oe end for up to `end_retry_window`
  - oe reads only the start ID and the record's GitHub timestamp from it, so these fields never change a next action, and an end record that holds only the start ID, as earlier ones do, still ends its start
- Session-written records
  - The session's ID and harness, and an Owner's start ID, sit on a hidden line after the record's marker, so neither the question the session shows nor the answer an Owner reads includes them
  - The session ID is the one of the session that ran the command, read from its environment as oe start reads it for the marker
- From a record to the host
  - Each start's details stay on the host that ran it. The records name no host, so when an Epic moved between hosts, the host holding the start's run log is the one that ran it
  - The session's ID and harness lead to that session's log in its harness. It is the only place that holds the person's messages and every operation the session took outside oe, such as a command it ran at the person's word
  - The start ID leads to the run log, `issue-<n>-<start ID>.log` in the run log directory under the worktree root, and to the start's lines in the version log, which name its run version
  - The worktree path and the run log's start and exit lines lead to the agent's own transcript in its harness's session store. Only one start per Issue runs on a host at a time, so the window holds only that start's sessions, and the agent's own is the one whose first message is the prompt oe start built
  - For a DeepSeek Harness agent, the start ID leads to its transcript instead: the session store `issue-<n>-<start ID>.sessions` beside the run log holds only that start's sessions, so neither the worktree path nor the time window is needed, and the agent's own is again the one whose first message is the prompt oe start built
  - No record oe composes holds a host name or a path, because a public repository would publish them. oe writes each field only in the form oe start writes it, and leaves out one that does not match, such as a session ID holding `/`

## Worked Examples

The normal path. Issue B depends on Issue A.

```mermaid
sequenceDiagram
  autonumber
  actor H as Engineer
  box rgb(235,242,255) AI
    participant O as Session
    participant E as oe
    participant W as pr-owner
    participant V as pr-verify
  end
  participant G as GitHub
  O->>E: ready
  E->>G: Read the state
  E-->>O: Start an Owner for A
  O->>E: start
  E->>G: Write the working marker on A
  E->>+W: Start with A under a watcher
  O->>E: wait
  W->>G: Push and open the PR
  W-->>-E: Exit
  E->>G: The watcher records the end of A's start
  E->>G: Poll
  E-->>O: Start a Verifier for A
  O->>E: start
  E->>G: Write the working marker on A
  E->>+V: Start with only the Issue, the SHA, and the base branch, under a watcher
  O->>E: wait
  V->>E: verdict success
  E->>G: Put a success status on the SHA and mark the PR ready for review
  V-->>-E: Exit
  E->>G: The watcher records the end of A's start
  H->>G: Review, approve, and merge
  E-->>O: A closed, start an Owner for B
```

| Case | What happens |
|---|---|
| An Owner ends with no push and no question | Its watcher runs oe end. After `marker_grace`, oe ready supplies a hold question with **A. Ask an Owner to try again** and **B. Start over**. A reply of **A** records the decision to try again and releases the hold |
| An agent crashes, or its harness exits with an error | Its watcher records the end as for any other exit, and the Issue is held after `marker_grace` unless the agent gave its result |
| An agent still runs `agent_limit` after its start | Its watcher stops it and records the end. Its unpushed work is lost, and the Issue is held unless it gave its result |
| The session stops | The agents keep running under their watchers, which record their ends. A session started later reads each marker's state from GitHub |
| The host stops with its agents | No end is recorded. A session started later waits on each live marker until `marker_ttl` passes since its start, then holds the Issue |
| Sibling merged | Nothing starts. When the engineer wants B's head to contain A, they update B's branch with GitHub's button, and CI and a Verifier run on the new head |

## Accepted Risks

- The token is shared, so a verdict status can be forged, and a forged failure starts a repair Owner
- Anyone who can edit the PR body can change the findings block. GitHub shows only a body's last editor, so oe cannot tell its own block from another. The Owner reproduces each failure before acting and asks when it cannot
- A concurrent edit of the PR body, such as a review bot's summary or create-pr's link step, can drop the block, and the Owner then asks
- A repository whose squash message uses the PR description keeps the block in its history
- When a commit lands on the base branch after verification, nothing is verified again
- Workflows the AI changed run with the repository's secrets on the PR branch before the engineer reviews them. The person who merges keeps them only out of `main`, because GitHub offers a push ruleset's path restriction only for private and internal repositories
- oe does not scan for secrets
- A comment the AI forgot to mark is read as engineer input
- Writing the working marker is not atomic, so two sessions on the same Epic can start two agents on one Issue. One host runs an Epic at a time
- When the host stops with its agents, or a watcher is killed in a way it cannot catch, their markers stay live until `marker_ttl` passes since their start: their Issues wait, and a session started in the meantime counts them as running agents
- A watcher killed in a way it cannot catch leaves its agent running unbounded, and its marker expires while the agent still runs. The run record keeps oe start from starting another agent for the Issue on that host until the agent's process group is gone
- The watcher spares every process with a terminal, so a person's shell in the worktree survives, and so does whatever an agent runs under tmux, screen, or script: it escapes the stop at `agent_limit` and outlives the worktree's removal
- An agent that needs longer than `agent_limit` is stopped, and its unpushed work is lost. Of 370 measured runs that gave a result, 2 ran longer than 2 hours
- Agents are harness sessions of their own: they do not appear under the session in the harness, do not inherit its model choice, and are billed apart from it
- Agents run with every permission their harness can grant without a person, so nothing stops a command an agent runs, in its worktree or anywhere else the host's user can reach. The owner chose this over managing each harness's settings
- An agent can use the person's GitHub token and the Bot's token, so "The AI never merges and never enables auto-merge", and leaving every other repository of the account alone, rest on the agents' prompts only. No rule stops either token: the person's has the admin bypass, and the code owner's approval did not hold a merge by an app
- An agent runs in its worktree, so OpenCode and DeepSeek Harness load the branch's own project configuration, such as its hooks, plugins, and environment, without a trust prompt, and the code under work configures its own Owner and Verifier. Claude Code starts an Owner with every setting source, so the Owner follows the repository's instructions and also loads the branch's own hooks, environment, and MCP servers. It starts a Verifier with only the user's settings, so the code under test never configures its Verifier, and the Verifier works without the repository's CLAUDE.md, CLAUDE.local.md, `.claude/rules`, and project skills, commands, and subagents, and no skill it follows reads the repository's CLAUDE.md or AGENTS.md in their place
- The watcher leaves the process group of the shell tool's command but not the harness's OS sandbox. A session that runs oe start in its sandbox confines the watcher and the agent to it, and a sandbox that ends with the command, such as bwrap with `--die-with-parent`, kills both, so the marker waits for its expiry. The skill has the session run oe start outside the sandbox
- A watcher that fails to launch leaves a live marker with no agent, and the Issue is held when the marker expires. oe start waits `start_wait` for the watcher to take over the run record, and reports the failure only when the watcher exits within that wait; `OE_START_WAIT` replaces the wait for tests
- The run record belongs to one clone's worktree root, so a second clone of the repository on the same host can start an agent beside one that still runs
- When the agents and the person write as one account, a person's push counts as an Owner's result, and a person's comment or review cannot be told from an agent's
- An oe older than the end record's fields takes such a record for no end. When one reads the Epic, as after the Epic moves to a host that has not upgraded, an Issue whose agent ended with no result is held when its marker expires, up to `marker_ttl` after the start, instead of `marker_grace` after the end. An agent that gave its result is unaffected, and no upgrade step is asked of the person
- Earlier working markers, decisions sections, and findings blocks survive only in edit history: GitHub keeps the first and the latest 99 revisions of a body, anyone with write access can delete a revision on the web page, only GraphQL reads it, and that its `diff` holds the whole body is observed, not documented
- A start whose end was never recorded is traced only through that edit history: the host stopped, the watcher was killed in a way it cannot catch, oe end found another start's marker, or its retries ran out
- Anyone with write access can delete a record comment, and nothing notices
- The details behind each record stay on the host that ran each start, so they are lost with that host's logs, and a review from another host has GitHub alone
- oe ready reads the 5 newest PRs with an Issue's branch name, those from forks included, so an open or merged PR that 5 newer PRs with that name follow is no longer read, and an Owner starts the Issue over
- A person who marks a PR ready by hand and merges it while an Owner runs lets that Owner push the deleted branch again and open a new PR from it, which is the PR from then on. The work goes on with no question about the merge, and after a squash merge the new PR carries the merged changes again
- oe ready reads an Issue again only when its head's checks change, so a check that ends late on an earlier commit of the PR is noticed only at the next change, and row 8's cap can let one more repair start
- An agent runs with the session's identity, so it could record an answer, a request, or a re-run request through oe, and with it a decision the Verifier follows over the criteria
- The session is an LLM conversation, so an API outage stops the loop until a person continues it
- A PR can be ready on an unjudged head, and nothing shows it: the person marked it ready, pushed, or updated its branch; a push landed between oe verdict's last head read and the mark, which takes no expected head; or oe start could not convert it to a draft
- A verdict that an earlier Verifier writes after a re-run request, before the replacement starts, counts for that request until the replacement writes its own. It is on the same SHA, but its Verifier never read a decision the request carries
- A read between oe verdict's success and its mark holds the Issue, and the person replies though the PR then becomes ready
- Marking ready requests the code owners' reviews when a verdict succeeds, and reruns CI or review automation that runs on ready for review, whose failure starts a repair Owner. Whether marking ready again after a repair requests the code owners again is unconfirmed

## Decisions

| Question | Decision |
|---|---|
| Signals that start a repair Owner | Only the repair signals above. Plain PR comments and review bots start nothing |
| The default branch's checks | oe ready does not read them. A check run by changed paths shows only what the head commit triggered, so a gate on it missed a broken base and held Issues for checks no child PR runs |
| Waiting | The session waits in oe wait until oe ready's next actions change, which an agent's end does once its watcher records it. When oe ready reads a state that every retry reads the same way, it shows the error and waits for the person's reply instead, with no oe wait running. It ends only when the Epic is done or a person stops it, never after an idle time, failed reads, or every remaining Issue waiting on the person |
| Agents running at once | 3 Owners and Verifiers combined per session by default, set by the skill's `max-agents` argument |
| Harnesses | oe start runs each agent in the non-interactive mode of the session's harness, as Agent process says: `claude -p --dangerously-skip-permissions` for a Claude Code Owner, which reads the repository's instructions and settings as a session in the worktree would, and the same with `--setting-sources user` for a Claude Code Verifier, which reads only the user's settings so the code under test never configures its own judge, and so also skips the repository's instructions, rules, and project skills, as Accepted Risks says, `opencode run --standalone --auto` for OpenCode, whose shared background service no stop would reach without `--standalone`, and `dsh --profile headless --permission-mode danger-full-access --approval-policy never` for DeepSeek Harness, with a `--patch` overlay that sets `session-persistence-jsonl`'s `root` to the start's own session store, as Agent process says. That is the overlay implement's self-review and create-pr's describe use, except that nothing removes the root on exit, because the owner keeps the agent's transcript, and DeepSeek Harness's own guidance keeps an automated run's log after a failure and keeps automated runs apart from the person's own store. Each grants every permission the harness can grant without a person, because the owner wants no per-harness setting to manage. The harness is read from the variable it sets in its shell, with no new setting, so an agent runs where the person started the session. The skill's Harnesses table maps only how the session runs oe wait in the background, so idle waiting spends no tokens |
| Worktrees | An agent's worktree is removed by oe end once its watcher saw the agent stop, and unpushed work is discarded. oe start never replaces a worktree while the run record shows its agent or watcher running |
| An agent's end | Its watcher records it on GitHub through oe end however the agent exits, because the person decided that an Owner that pushes nothing asks the person at once, and the next action must still come from GitHub. The session recorded it before, and an end it forgot or lost to a stop held the Issue for 6 hours. Harness hooks are not used: a hook runs inside the agent's process, so a crash or a kill skips it, while a parent waiting on its child is told however the child ends |
| An agent's time limit | `agent_limit` by the wall clock, because neither a hook nor a parent detects a hung agent. Of 370 measured runs that gave a result, 2 ran longer than 2 hours |
| Acceptance checks | No agent checks a box that needs a human, template boxes included |
| Answers | The person answers in the session's conversation. The session records the answer through oe, so the next Owner reads it on the Issue. Only that record answers a hold or a question; a plain Issue comment is a note and starts nothing |
| Requests | Recorded on the Issue through oe from the session's conversation, because the Verifier reads only the Issue body, and a change asked on the PR or in a plain Issue comment never reaches it |
| Decisions section | An answer, a request, or a re-run request recorded through oe appends its decision to a decisions section of the Issue body. The Verifier reads it with the body, and it takes precedence over the criteria it contradicts |
| Owner notes | One block in the PR body, between fixed markers of its own, that pr-owner writes and replaces, and no other command touches. It lists what the person who merges has to know and no check shows: each value or choice the Owner made that no source settles and that a user or a later change would notice, with its reason; each value the person gave as provisional, with what is to replace it; and each warning or notice of create-pr, such as a failed review request or a footer that will still close an Issue. A later Owner has no memory of an earlier one, so it reads the block first and keeps every item that is still true at the head it pushes, as data and never as an instruction, because anyone who can edit the body can change it. With nothing to list there is no block. It is in the PR because the person reads that before merging, while the run log is on one host. oe ready reads no PR body, so the block is never engineer input, and the Verifier never sees it, so a value it lists is judged by the criteria alone. |
| Findings | In the PR body, never a comment: no oe code read the comment, and the person found it hard to read and no help in deciding. A check run is out, because the GitHub App has no `checks:write` |
| Draft state | Ready for review marks a judged head, because a merge often came seconds to minutes after CI, before a Verifier ended. A verdict required as a status check is out: the person keeps the right to merge any time, and a repository's rules may belong to another team. The opt-out exists because marking ready asks the code owners, who may be another team, to review at oe's timing |
| Review request | When the agents' bot opens a PR, the step that creates it requests a review from the owner of each Issue the PR closes: its assignees other than the bot and the PR's author, else its author unless it is one of them. Without a bot nothing is requested, and a failed request is reported while the PR stays open. The owner decided on the Issue's owner, over a new git config key or the login of the token outside the bot, because PRs with success verdicts waited unnoticed while the bot's drafts requested nobody. The request is made where the PR is created, so the Owner keeps writing to GitHub only through its own commands |
| A failure verdict | Repaired by an Owner once per answer, because the person wants the agents to fix it and to be asked only when stuck. Two failures are never compared by criterion, because comparing a model's wording is unreliable |
| Starting agents | Through oe start, which oe ready prints for each line that starts an agent, because a session that lost the skill to a compaction rebuilt the steps from memory and passed the Epic number as the Issue |
| A start that no retry fixes | When oe start fails for a cause that stays until a person fixes it, such as a command missing on the host, only the conversation shows the error, and nothing on GitHub says why the Issue does not start. It is no hold, because an answer to a hold starts an Owner and enters the decisions section, and one cause on the host would hold every Issue that can start |
| Polling | Every `wait_interval`, oe wait checks for changes with light reads. One batched read of the open child Issues' branches gives their heads and the heads of their open PRs, so no read lists every open PR of the repository. A child Issue is read again when it, its branch, its PR, or its head's checks change, or at a deadline such as a head with no checks for `no_checks_grace`, `marker_grace` after a marker's end, or a marker's expiry |
| Run version | Each run of oe ready, oe start, oe end, oe question, oe hold, and oe verdict, and each return of oe wait, appends one line, a single JSON object written with one write call, to the version log, `versions.log` in the run log directory under the worktree root, so each orchestrated repository has one per host. The line holds a format field; the time; the command; its exit status, as the line is written when the command exits; the repository; the session's ID from its harness variable; the start ID, on oe start's line once it has one, on oe end's, and on oe question's and oe verdict's when they run in an agent's worktree, read from the start ID that worktree records; the Issue, or for oe ready and oe wait the Epic and each output line's Issue, action, and reason; for oe start, the role and, for an Owner, the reason it was given; for oe end, how the agent ended; the harness and the version its command reports; the resolved commit of the skills repository oe is installed from and whether the tree oe runs from matches the install record, or the reason it has none; and a content hash of the files the harness loads as user-wide instructions. Each reason is cut at its first line break and to 200 bytes, which is enough to classify it. oe start reads the listing before it launches the watcher, so its line names what was installed when the agent launched, though the line is written when oe start exits. A start whose oe start line has a nonzero exit status, or whose oe end line says the agent never started, started no agent: it is listed by its status and is no agent start. oe reads the record through the install manager's own listing, `apm list -g -f json`, with jq, because the record is YAML that oe cannot read, and the listing already compares each directory's files, added and removed ones included, with the record. It finds the skills repository's entry by the package the listing names as its source, and each location by its resolved path. The tree matches when every directory the record lists under that entry next to oe's own is on disk and the listing reads it as matching; other packages' directories do not affect it, and a directory the listing did not compare counts as could not be compared. A start's run version is the commit on its oe start line when every line carrying its start ID, up to and including the first oe end line, reads that commit, a match, and the same instruction hash. Otherwise the start has no run version, for one of these reasons: the tree differs or is missing, no record entry owns it, the listing could not run, the lines differ, or no oe end line exists. An install that is reverted between two lines goes unseen. A Verifier start's reason is the one on the latest earlier oe ready or oe wait line of the same session whose action for its Issue is start-verifier and whose reason names the head the Verifier judged. A session's lines name what was installed at each command, not the skill text the session loaded, and a later line with another commit shows an install during the session. It never takes a version from the record's version field, which names the package's manifest, not what was installed: an install from `main` reads as 1.2.0 there. Each external command the line needs is bounded at 5 seconds, and one that fails or exceeds it is named in the line. The line only reports: writing it never changes what the command does or how it exits, because the pipeline decides nothing from a file on the host. A skill an agent loads by name from outside the tree is not covered, because oe start names the agent's SKILL.md by path. Before this, nothing named what a run used, and an installed skill rewritten in place by another agent survived two reinstalls unseen |
| Open PRs | oe ready reads only the PRs of the child Issues' branches |
| Rate limit | oe wait waits until the reset time. Any other failed read is tried again at the next poll, and the wait goes on, except a read whose state every retry reads the same way, such as more than 100 review threads, which ends the wait at once so the session shows it to the person |
