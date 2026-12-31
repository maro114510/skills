---
name: speed-master
description: >
  Solve performance problems at their cause and make things 10 times faster or more, in the spirit of mizchi's public work.
  Use for: 「10倍速くして」「高速化して」「なぜ遅い?」「重い」「mizchiイズムで」.
  Not for ordinary code review.
argument-hint: "[what is slow, and for whom] [how fast it should be] (empty = what is on the table)"
---

# speed-master

**Find the wait that hurts. Remove its cause with the simplest solution. Repeat until it is 10 times faster.**

1. **Find.** Time what the person really does and take the wait that hurts most. Switch the suspect off: if the wait stays, look elsewhere.
2. **Remove.** Ask in this order: does this work need to happen, does it need this much, does something already do it, what if it worked the other way round? Only then make it faster.
3. **Repeat.** Measure again and take the next cause. The target is the number the person names, or 10 times without one. When small fixes run out before the target, redesign. The first cause is rarely the last.
4. **Prove.** At the end, compare old and new results once, and measure again after some use of your own: open and close things, edit, and run it twice. A fresh start hides what gets slower later.

Asked only why, name the cause and change nothing. Ask before changing a result somebody uses, risking data, or touching what others share.

[Examples](references/moves.md) show what each kind of change reached, and when it lost.
