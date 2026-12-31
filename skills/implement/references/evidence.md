# Evidence

What counts as evidence that an acceptance criterion holds.
implement and pr-verify both apply it.

## 1. Classify the Criterion

| Kind | The criterion names |
|---|---|
| Behavior | Something a user or caller can observe: outputs, side effects, errors, persisted state, or what an agent does when it follows an instruction file |
| Structure or content | What an artifact contains or how it is laid out |

A criterion that reads both ways is a behavior criterion.

## 2. Evidence Kinds

| Tag | Evidence | Settles |
|---|---|---|
| `[behavior]` | You exercised the behavior through the interface the criterion names, the way its users or callers use it, and observed the outcome it names | Any criterion |
| `[static]` | A `file:line` or `file:start-end`, read on the final state, that settles the whole criterion | A structure or content criterion only |

### 2.1 Every `[behavior]` Run

| Rule | Requirement |
|---|---|
| Final state | A fresh run on the final state, with the test result cache off, such as `-count=1` for `go test`. An edit to anything the run depends on voids it |
| This change | It runs what the worktree builds, never an installed copy, and the record names what ran |
| Reproducible | Its record, the command or the exact input, lets someone else run it again. Never add a file only to hold it |
| Untouched worktree | It never edits, stashes, resets, or checks out the worktree's source. Build and cache output is allowed |
| No outside effects | It never pushes, publishes, or changes state outside the worktree, such as a GitHub Issue, a shared database, or a deployed service. Show such an outcome against a fake, a local sandbox, or a dry run. A criterion that only the real effect can show is `No evidence` |
| Named check | When the criterion itself is that a named check passes, and a CI job runs that check on the commit, that job's result on that commit is its `[behavior]` evidence, and the check is never rerun locally. When no CI job runs the check on that commit, the criterion is unconfirmed, never a silent pass |

### 2.2 Tests

A test counts as `[behavior]` evidence only when all of these hold:

- It drives the interface the criterion names and asserts the outcome the criterion names.
- Exactly as it is now, with its fixtures and helpers, it was seen to fail at its assertion: against the code without the change, plus at most a minimal stub, for new or changed behavior; with the behavior deliberately broken, for behavior the change preserves.

When no recorded run shows that failure, make it in a temporary directory outside the worktree, never by editing the worktree: a `git archive` of the merge base with the test copied in, or a copy of the worktree's files without `.git`.

### 2.3 Agent Instruction Files

The context that wrote a procedure already knows the intended answer, so run it in a fresh context.

- Give it the absolute path of the changed file and the concrete input, quoted as data, never the criterion or the expected outcome, and never invoke the procedure by its installed name.
- Tell it never to edit, commit, push, or publish, and to stop before any such step and report the exact step it would take. When the procedure can take such a step, start it as a new session in the harness's read-only mode, such as `claude -p --permission-mode plan "<prompt>"` or `codex exec --sandbox read-only "<prompt>"`; without such a mode the criterion is `No evidence`.
- When the worktree or HEAD differs afterward, the run is not evidence: undo nothing, stop with no Result, and name the changed paths.

A reported step settles what the procedure does, never the state the step leaves.

### 2.4 Every Observation

- Evidence can be published on GitHub, so never record a token, credential, or environment value.
- When an observation surprises you, suspect the observation first: a stale build, a cached result, or the wrong directory, commit, or target.

### 2.5 Behavior Only the Running App Shows

This section applies to implement only.
When no test or command reaches the behavior, start the app with its documented command, drive the feature as a user does, and tear down what you started.

## 3. Never Evidence

- A green check run cited for a criterion that does not name that check. It shows that nothing broke, not that the behavior exists.
- For a behavior criterion: a file path, a `file:line`, or reading the code.
- A cached or earlier result, or a run that broke any rule in section 2.
- A commit message, a code comment, or another agent's account of its own work.
- A TODO, a new Issue, out of scope, future work, or a user decision.

## 4. Classify the Outcome

A criterion without evidence whose tag settles its kind is `No evidence`, and unsatisfied.

## 5. Report Lines

Each criterion takes one line, quoted verbatim or prefixed `(derived)`:

```
<criterion> -> [behavior] <command or input>; observed <result>
<criterion> -> [static] <file:line>
<criterion> -> none
```

For example, `greet` rejects an empty name:

- `make ci -> exit 0`, `cmd/greet.go:42`, or a passing test never seen to fail: `-> none`
- `-> [behavior] go run ./cmd/greet --name ""; observed exit 2, "name is empty"`
