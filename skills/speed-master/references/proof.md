# Proving the fast version is the same program

Passing tests are weak evidence here. Tests written for the slow version do not know about the fast path, the cache, or the index you added.
Pick the checks that fit what you changed. A local fix in one function needs only the first row under "After the change".

## Before the change

1. Keep the old program callable as the oracle. Capture what it does: output, order, errors, exit status, side effects. Do not write expected values by hand, and never compute them with the new code.
2. Where the old program cannot serve as the oracle, find out what the present tests would miss. Break the target function on purpose, one place at a time: flip a comparison, drop a branch, return early. Every break that no test notices is a hole to close first. A mutation testing tool does this for you.
3. Write a generator that is hostile to the shortcut you plan: empty, one, duplicates, ties, zero and boundary values, mixed types, input already sorted, a small view into a large backing.

## After the change

| Check | Why |
|---|---|
| Old and new agree on many small generated inputs and, when state is kept between runs, after a random sequence of edits | One edit tests one invalidation. A sequence finds state left behind |
| A counter or a forced mode shows the fast path ran | One speedup passed [264 comparisons with no difference](https://github.com/mizchi/idealis/blob/main/evals/iterations/0073-dead-binding-reuse.md) on inputs that never reached the new path. Review then found four defects |
| A planted fault makes the comparison fail | A check that has never failed has not been tested |
| Old and new share no helper that could be wrong in both | Shared code [hides its own faults](https://github.com/mizchi/idealis/blob/main/evals/iterations/0084-ralloy-incremental-symmetry.md) from a comparison |

For a change that is hard to undo or that keeps shared state, have a reviewer in a fresh context try to break it. Give them the contract and the change, not your argument that it is safe.

Compare exact bytes where the old program is deterministic.
Two traps that are general practice rather than his: floating point sums depend on the order of addition, and batching moves the moment at which an answer such as "stored" becomes true for the caller.

For `unsafe` code, add Miri or the language's equivalent. For a cache or a queue shared between services or threads, consider a model of the order of events in Quint or TLA+, and replay each counterexample against the real code: he found a [double writer](https://zenn.dev/mizchi/articles/quint-application-modeling) that way.

## Caches

Before writing one, list everything the result depends on: content, configuration, tool version, environment, flags, the set of files and not only their contents. Then:

- Compare a cached run with a clean run after an edit, a deletion, a rename, a configuration change, and a change of the tool.
- Leave one part out of the key at a time and check that a test fails. A part whose removal no test notices rests on reading alone. Lyren [tests its optimizer cache this way](https://github.com/ubugeeei-prod/lyren/blob/main/tests/compiler/coda/graph/remembered.md).
- Make a forgotten input fail at once, for example by running the step in a copy that holds only the [declared inputs](https://github.com/ubugeeei-prod/lyren/pull/5167).
- Size and modification time are a shortcut that can be fooled, by an edit of equal length within the clock's resolution or by a tool that restores times. Compare the change time as well, distrust stamps that are very recent, or hash the content. Decide this openly: his rule is ["A cheaper test that can be fooled is a way to lose an edit."](https://github.com/mizchi/newvcs/blob/main/AGENTS.md)
- Treat a damaged, partial, or foreign entry as a miss. Write entries so that a crash or a second process cannot leave half of one.
- Never store a result that timed out or is uncertain.
- Give the user a way to run without the cache, and say where it is stored.

## Mutation testing

Coverage says a line ran. A mutant that survives says no test noticed the line was wrong. It [measures the tests, not the code](https://zenn.dev/mizchi/articles/mutation-test-quality).

| Tool | Before the change, on the target file | After it, on the diff |
|---|---|---|
| [@mizchi/mutator](https://github.com/mizchi/mutator) for Vitest | `pnpm exec mutator --include src/target.ts` | `pnpm exec mutator --since main` |
| [cargo-mutants](https://mutants.rs) for Rust | `cargo mutants --file src/target.rs` | in the disposable copy, `git add -N .` so that new files count, `git diff main > pr.diff`, then `cargo mutants --in-diff pr.diff` |
| None for your language | Make the breaks by hand in a throwaway copy, and record each one | The same |

- Asked only to judge the tests, report the survivors and change nothing.
- A run that made no mutants is not a pass. It suits fast tests of pure logic and is a poor fit for tests that take seconds.
- Read the list of survivors, not the score. Each one is a missing input, a missing assertion, dead code, or an equivalent mutant with a written reason. He advises against 100% as a goal, except [where a missed fault is expensive](https://github.com/mizchi/mutator/blob/main/docs/coverage-and-mutation.md), such as permissions or money. His [mutation-test-loop skill](https://github.com/mizchi/mutator/blob/main/.claude/skills/mutation-test-loop/SKILL.md) runs the whole loop.
- A disabled fast path is an equivalent mutant to a test that looks only at values. Only the counter above catches it.
- One property test against a simple reference model closes many at once: [18 survivors to none](https://zenn.dev/mizchi/articles/rust-mutants-proptest-kani) in a ring buffer.
- Runs limited to the diff miss a test whose assertion was weakened. Run the whole set from time to time.
- Expected values come from the specification, a hand calculation, or an independent implementation. Do not assert internal details only to kill a mutant.

## Honest checks

His own rule for agents, [repeated across his skills](https://github.com/mizchi/skills/blob/main/rust/SKILL.md):

> Make a failing check pass by fixing what it checks. Do not skip, delete or weaken a test, loosen an assertion or threshold, silence a warning or lint, or accept a regenerated snapshot to get a pass, unless the user asked for that change.

Report a check that was skipped, ran out of time, or covered only part as exactly that.
