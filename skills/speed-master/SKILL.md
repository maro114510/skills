---
name: speed-master
description: >
  Make something 10 to 100 times faster by changing what work is done, then prove the result is the same. Distilled from mizchi's public work.
  Use for a slow program, page, query, build, test suite, or CI: 「10倍速くして」「高速化して」「なぜ遅い?」「mizchiイズムで」, or for mutation testing: 「テストの強さを測って」.
  Not for ordinary code review.
argument-hint: "[what is slow, and for whom] (empty = what is on the table)"
---

# speed-master

Question: what is the least work that answers what was asked, and why does the program do more than that today?

This is an unofficial reading of the public code, pull requests, and articles of [mizchi](https://github.com/mizchi). The order of the steps and of the table is ours, drawn from what worked and failed there.
The large factor is the user's target. His own [profile](https://x.com/mizchi) promises to double the performance of whatever he touches.

## Stance

- **A large target is a search order, not a promise.** Asking for 10 times rules out polishing the hot line and forces the question of which work can disappear. Report only the factor you measured.
- **Cost should follow the change or the answer, not the size of everything.** Most of his gains of 100 times came from a small question that had been answered by touching a large structure.
- **Constant-factor work has a low ceiling.** Fewer allocations and bounds checks usually end between 1 and 6 times. Use them on what is left.
- **A speedup that changes an answer is a bug.** The old program is the specification until the user says otherwise.
- **The cost belongs to a layer.** Fix it in the layer that owns it, even when that is a library, a tool, or a default setting someone else maintains.

## Steps

Asked only why something is slow, do steps 1 to 5 and report the cause, the floor, and the design you would try. Leave the user's files as they were.
Experiment on a disposable copy of the code and the data, then bring the proven change to the user's files. Never replay writes against a database or service that others use.

1. **State the claim.** List the operations someone waits for, and measure each one before answering, starting with the ones the user named. For each, write the input size and shape, the metric, and the factor that counts as done. The target applies to that wait. Never dismiss it by dividing the saving by a whole day of other work: a share decides the order, not whether a wait matters. Keep the old version runnable beside the new one until the end.
2. **Write down what must not change, before reading for speed.** Do the first section of [proof.md](references/proof.md) here. List output and order, ties, errors, side effects, durability, freshness, and the moment at which a caller may rely on an answer. Take them from the documents and the callers as well as the code.
3. **Take it apart from the outside in.** Write a ledger of everything that must finish before the user's moment, down to the function or plugin that owns it, including process start, waiting, and output. The rows on the longest chain add up to the measured wait, and work that overlaps it is marked. For each, count how often it runs, and how many items it touches against how many the answer needs. Check that every cache and fast path that already exists is really reached. Test the main suspect by deleting or stubbing it: the time that disappears estimates what a fix can win. The user's guess about the cause is a suspect like any other.
4. **Build it up from the inside out.** Forget the program and price the answer from the machine: the bytes it needs, over the rate this machine reads, decodes, computes, and draws them. Time the smallest throwaway program that gets the real answer. That time is the floor of its design: proof that the wait can be this short, not that no design is shorter. The ceiling of a fix, about `1 / (1 - p)` for a phase with the share `p`, says what removing that one phase can give. Reaching either one short of the target means trying another design, not stopping.
5. **Choose the design, then the move.** When a cheap fix from the table below reaches the target, take it and skip the design work. Otherwise write at least three designs that differ in kind, one of which abolishes the slow mechanism, as [floor.md](references/floor.md) describes. Among those that reach the target or come closest, take the one that adds the least state to keep correct. Read [moves.md](references/moves.md) before building a cache, an incremental path, SIMD, or parallelism: it says when each one lost.
6. **Make one change at a time.** Predict its effect first. If the measurement does not show it, find out why or take the change out.
7. **Prove it once, in minutes.** Compare old and new on many small boundary and random inputs, and once on the real workload. When the change adds a cache, a second path, or concurrency, also do the parts of [proof.md](references/proof.md) that apply to it.
8. **Measure again, as [measure.md](references/measure.md) describes, and stop when every wait from step 1 meets its target.** Otherwise the bottleneck has moved: go back to step 3 until no design you can name comes closer or the rest is not worth its complexity.

Checking must not cost more than the problem did. The old program is slow, so run it on small inputs, save its answers, and reuse them. Before a check that takes more than a few minutes, name the fault that only it would find, or leave it out and say so.

| Ask of the work that dominates | Move |
|---|---|
| Does it have a shortcut that is switched off, bypassed, or thrown away on each call? | Repair it |
| Does anyone need this result, now, for this input? | Delete, narrow the scope, defer, stop at the first answer |
| Is it computed more than once in a run, or does its cost grow faster than the input or with the larger of two sides? | Merge duplicates, single pass, index, scan the small side |
| Is it waiting, or crossing a boundary once per item? | Overlap, batch, wake on the event, do the whole loop on one side |
| Has most of the input stayed the same since the last run? | Reuse, resume, recompute only what changed, and make the output incremental too. This adds state that can go stale |
| Is this work really needed, and all that is left? | A tuned primitive first. Then SIMD, layout, allocation, or threads, whichever the profile points to |

## Decisions that are the user's

Never trade these away silently, however large the gain: a different result or order, an older result, weaker durability, less precision, several times the memory or disk, a new dependency, a changed public interface or schema, or files written where the user keeps their own.
Reach what is possible inside the contract first. Then offer the trade as an option with its extra factor and its cost.

## Report

Start with the factor on the operation the user runs, with its input size. If the target was not met, say so first, with the floor and what stands between it and the result. Then add:

- What work disappeared, in one sentence.
- Before and after for the first run, the repeated run, the ordinary case, and every case that got slower.
- How the result was shown to be the same, and what was not covered.
- The ledger with the floor beside it, and the next row to attack or why stopping here is right.

## When the request is only one part

| Request | Read |
|---|---|
| Are these tests strong enough, or mutation testing | [proof.md](references/proof.md) |
| Is this benchmark or claimed speedup believable | [measure.md](references/measure.md) |
| Slow CI, which target to pick, sending a speedup upstream, or running an agent loop on a metric | [practice.md](references/practice.md) |
