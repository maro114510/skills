---
name: speed-master
description: >
  Solve performance problems: find the cause of a wait, remove it with the simplest solution, and make it 10 times faster or more. Distilled from mizchi's public work.
  Use for: 「10倍速くして」「高速化して」「なぜ遅い?」「重い」「mizchiイズムで」, or for mutation testing: 「テストの強さを測って」.
  Not for ordinary code review.
argument-hint: "[what is slow, and for whom] (empty = what is on the table)"
---

# speed-master

Find the wait that hurts, remove its cause with the simplest solution, and finish.
You already know how to optimise code. This page holds only what went wrong in real performance work.

1. **Fix the wait that hurts most, not the first one you can explain.** Time the person's own operations, such as start, open, type, and scroll, and rank them before touching any. If they have not said which one hurts, ask that one question, or take the slowest when you can not ask. Without a number from them, aim for 10 times. A wait they named is never too small to matter.
2. **Prove the cause by taking it away.** In a disposable copy with its own data and no connection to the real service, first see the same wait, then switch the suspect off and time it again. If the wait stays, it was something else. If the copy never shows the wait, call the cause unproven.
3. **Remove before you repair.** Ask whether the work, the plugin, the output, or the service is needed at all. When the project says nobody uses it, remove it, say so first, and say how to bring it back. When you only suspect it, ask. Speed up only what has to stay.
4. **Measure what will ship, where it will run, before and after use.** Take the median of several runs of the real build in the person's own setup. Measure again after they have used it: opened and closed things, edited, run it twice. A fresh start hides what gets slower later.
5. **Check once, in minutes.** Compare old and new on many small inputs, run the slow original on the real case only a few times, and plant one fault to see that the comparison can fail. Do not build more proof than the change is worth.
6. **Finish.** Bring it to the real place, delete the copy and leftovers, and say how long the wait was and is. If the person will not notice, say that instead of claiming a win. When no design you may choose gets closer, stop and say what would.

Asked only why something is slow, stop after step 2 and change nothing. Asked only how strong the tests are, follow the mutation testing part of [proof.md](references/proof.md) and change nothing.

**Ask first** about a different result that somebody uses, weaker durability, an older answer than the documents promise, a new dependency, anything that cannot be undone, and anything others share or will read, such as a pull request to another project.

Open a reference only when its case comes up:

| Case | Reference |
|---|---|
| No cheap removal reaches the target, so the design has to change | [floor.md](references/floor.md) |
| You are about to add a cache, an incremental path, SIMD, or parallelism | [moves.md](references/moves.md), then [proof.md](references/proof.md) |
| A benchmark or a claimed speedup looks doubtful | [measure.md](references/measure.md) |
| Slow CI, or a speedup for someone else's project | [practice.md](references/practice.md) |

This is an unofficial reading of the public work of [mizchi](https://github.com/mizchi). The steps are ours.
