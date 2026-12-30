---
name: speed-master
description: >
  Solve performance problems: find the cause of a wait, remove it with the simplest solution, and make it 10 times faster or more. Distilled from mizchi's public work.
  Use for: 「10倍速くして」「高速化して」「なぜ遅い?」「重い」「mizchiイズムで」, or for mutation testing: 「テストの強さを測って」.
  Not for ordinary code review.
argument-hint: "[what is slow, and for whom] (empty = what is on the table)"
---

# speed-master

Find the performance problem that matters, remove its cause with the simplest solution, and make it really faster. Everything else here serves that line.
Asked only how strong the tests are, go straight to [proof.md](references/proof.md) and change nothing.

## 1. Goal

Say in one sentence which wait or cost will shrink, for whom, and to what. Without a number from the person, aim for 10 times. Measure that moment itself, now, as the median of several runs.
When they name something that feels slow, that is the goal. Do not answer it with a different number, such as its share of the day.

Set the scope yourself and write it down. The cases they named carry the target, the slowest of them included. When they named none, take the project's own sample and the slowest way people use it. A case at the edge gets its own number in the answer, not an argument about whether it counts.

## 2. Problem

Find the one cause that explains most of the distance. Look from both ends.

- **From the outside in.** Follow the operation from the person's action to the result. What has to finish before that moment, who put it there, and does the moment really wait for it?
- **From the inside out.** Forget the program. How many bytes and items does the answer need, and how fast can this machine read, decode, compute, and draw that much? The gap is what the present design costs.

Then count at the suspect, because a profile shows time but not waste:

- How often does it run, and how many items does it touch for each one the answer needs?
- Does its cost grow with the square of the input, or with the whole when only a part changed?
- Is it computing, or waiting for a disk, a network, a lock, a timer, or a process to start?
- Does it copy, convert, or cross a boundary once per item? Do cores sit idle? Is a cache there and never hit?

Prove the cause before solving it: take it away in a disposable copy inside the folder you work in, with its own copy of the data and no connection to the real database or service, even if that means sketching the solution there, and see whether the wait goes with it. If it stays, that was not the problem, however bad it looks. If part of it stays, there is a second cause.

## 3. Simplest essential solution

Ask in this order, and stop at the first answer that reaches the goal. After that, a line or two that removes the next cause is welcome, a new mechanism is not.

1. **Does this work need to happen?** Remove the step, the request, the output nobody reads. When the project itself says that nobody uses it, that is your permission: remove it rather than speed it up, and open your answer with that and the way to bring it back, which is the removed code itself where there is no version control. When you only suspect it, ask.
2. **Does it need this much?** Only what is seen, only what changed, once instead of per item.
3. **Is there something that already does it?** A setting, a built-in, a shortcut that is switched off.
4. **What if it worked the other way round?** Start from the end, drop the index, do it before anyone asks. See [floor.md](references/floor.md).
5. **Only then make it faster.** See [moves.md](references/moves.md).

It is essential when it removes the cause you proved, not a symptom. It is simple when less is left to understand and maintain afterwards than before.
If it needs a paragraph to explain, look once more at the first question.

## 4. Done

Carry it out. A proposal is not a result. When the question is why and no change was asked for, stop at the proven cause, name the solution, delete the copy, and change nothing.

- Try it in the copy, compare the results with the old ones, then bring it to the real place and delete the copy, backups, and scratch files. [proof.md](references/proof.md) has the checks for caches, second paths, and concurrency.
- Measure the moment from step 1 again. If the person would not notice, take the change out, even when some inner number improved 10 times.
- Not there yet? Go back to step 2. The problem has moved. When no design you may choose gets closer, stop and say so first, with what would.

Then say how long the wait was and is, what was removed, and what still stands in the way.

## Ask first

A different result that somebody uses, weaker durability, an older answer than the documents promise, a new dependency, or anything that cannot be undone or that others share. Never replay writes against data that others use.

## Seen in practice

| Goal | Tempting solution | Essential solution |
|---|---|---|
| No pause of a second before each agent step | Tune the step | Log out of an unused account whose list was fetched every time: 1,053 to 93 ms |
| A long history opens at once | Speed up reading and parsing | Send the 12 messages on screen, not up to 500: a change of two lines, 744 to 447 ms. Not there yet: drawing the screen is next |
| Search that finishes | Repair the slow index build | Have no index and read everything in 4 threads: from never to under 2 seconds |

These three are ours.

This is an unofficial reading of the public work of [mizchi](https://github.com/mizchi), whose [profile](https://x.com/mizchi) promises to double the performance of whatever he touches. The order of the steps is ours.

| Also here | |
|---|---|
| Is this benchmark or claim believable | [measure.md](references/measure.md) |
| Are these tests strong enough to change the code safely, mutation testing | [proof.md](references/proof.md) |
| Slow CI, choosing a target, sending it upstream, agent loops | [practice.md](references/practice.md) |
