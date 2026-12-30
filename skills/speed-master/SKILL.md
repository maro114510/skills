---
name: speed-master
description: >
  Find what stands between now and the goal, find the simplest solution that removes its cause, and carry it out. Made for speedups of 10 times and more, distilled from mizchi's public work.
  Use for: 「10倍速くして」「高速化して」「なぜ遅い?」「重い」「mizchiイズムで」, or for mutation testing: 「テストの強さを測って」.
  Not for ordinary code review.
argument-hint: "[the goal, or what is slow and for whom] (empty = what is on the table)"
---

# speed-master

Goal, problem, simplest essential solution, done. Everything else here serves that line.

## 1. Goal

Say in one sentence what the person will be able to do, or stop waiting for, and how you will both see it. Measure that moment itself, now.
When they name something that feels slow, that is the goal. Do not answer it with a different number, such as its share of the day.

## 2. Problem

Find the one cause that explains most of the distance. Look from both ends.

- **From the outside in.** Follow the operation from the person's action to the result. What has to finish before that moment, who put it there, and does the moment really wait for it?
- **From the inside out.** Forget the program. How much data does the answer need, and how fast can this machine read and compute that much? The gap is what the present design costs.

Prove the cause before solving it: take it away in a disposable copy and see whether the wait goes with it. If it does not, it was not the problem, however bad it looks.

## 3. Simplest essential solution

Ask in this order, and stop at the first answer that reaches the goal.

1. **Does this need to exist?** Remove the step, the feature, the login, the service.
2. **Does it need this much?** Only the part that is seen, only what changed, only this place.
3. **Is there something that already does it?** A setting, a built-in, a shortcut that is switched off.
4. **What if it worked the other way round?** Start from the end, drop the index, do it before anyone asks. See [floor.md](references/floor.md).
5. **Only then make it faster.** See [moves.md](references/moves.md).

It is essential when it removes the cause you proved, not a symptom. It is simple when less is left to understand and maintain afterwards than before.
If it needs a paragraph to explain, look once more at the first question.

## 4. Done

Carry it out. A proposal is not a result. Only when asked just why something is slow, stop at the proven cause, name the solution, and change nothing.

- Try it in the copy, compare the results with the old ones, then bring it to the real place. [proof.md](references/proof.md) has the checks for caches, second paths, and concurrency.
- Measure the moment from step 1 again. If the person would not notice, take the change out, even when some inner number improved 10 times.
- Not there yet? Go back to step 2. The problem has moved.

Then say what the person can do now, what was removed, and what still stands in the way.

## Ask first

A different result, weaker durability, an older answer, a new dependency, or anything that cannot be undone or that others share. Never replay writes against data that others use.

## Seen in practice

| Goal | Tempting solution | Essential solution |
|---|---|---|
| No pause of a second before each agent step | Tune the step | Log out of an unused account whose list was fetched every time: 1,053 to 93 ms |
| A long history opens at once | Speed up reading and parsing | Send the 12 messages on screen, not up to 500: a change of two lines, 744 to 447 ms. Not there yet: drawing the screen is next |
| Search that finishes | Repair the slow index build | Have no index and read everything in 4 threads: from never to under 2 seconds |
| A broken notification service works again | Restore it | Nobody needed it. It was deleted |

These four are ours. The third column is what the first question looks like when it is asked seriously.

This is an unofficial reading of the public work of [mizchi](https://github.com/mizchi), whose [profile](https://x.com/mizchi) promises to double the performance of whatever he touches. The order of the steps is ours.

| Also here | |
|---|---|
| Is this benchmark or claim believable | [measure.md](references/measure.md) |
| Are these tests strong enough, mutation testing | [proof.md](references/proof.md) |
| Slow CI, choosing a target, sending it upstream, agent loops | [practice.md](references/practice.md) |
