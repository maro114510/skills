# Measuring a speedup

## Before believing a number

- **The work happened.** Look at the output once. A fast result is often an error exit, an empty input, or a cache hit.
- **The benchmark runs what users run.** One benchmark had measured [unoptimised code](https://github.com/ubugeeei-prod/lyren/pull/3812) all along. A rival's lead of 22 times came from a harness that [did not wait for the result](https://github.com/mizchi/luna.mbt/commit/ddc2a73).
- **The baseline is fair.** Same output, same options, a reasonable old version. A SIMD sum that wins 71 times against an iterator fold wins [about 5 times against a plain loop](https://github.com/mizchi/simd).
- **The denominator was measured.** A factor over what you expected the old version to cost is not a speedup.
- **The metric is the moment the user waits for.** The time until the screen stops changing is not the time until the text is readable. A faster part that leaves that moment where it was is not a result.
- **The copy does not invent work.** An isolated copy can redo one-time scans and rebuild caches keyed by path or inode. Let it settle, then confirm in the original that the work really happens there before blaming it.

## Method

1. Run old and new alternately in separate processes, and report the median and the spread.
2. Add a control that the change cannot affect. Its movement is your noise. A change smaller than that is no result.
3. Prefer counts that do not vary, such as instructions, allocations, calls, or bytes, to find and guard a cause. Report time as the result: fewer instructions, moves, and requests have each been slower in practice. One change ran fewer instructions and went [from 16.5 to 24.4 ms](https://github.com/mizchi/newvcs/blob/main/docs/performance.md) because threads fought over memory.
4. When a small gain matters, repeat with more samples before writing it down. A gain of 10.8% over 11 runs [became 1.8% over 21](https://github.com/mizchi/crater/blob/main/benchmarks/BASELINE.md).
5. On a loaded or shared machine say so, and lean on counts.

For command-line programs his [performance skill](https://github.com/mizchi/skills/tree/main/performance) holds a tested guide to hyperfine.

## Cases every table needs

| Case | What it catches |
|---|---|
| First run and repeated run, apart | A cache that hides a slower start |
| Smallest and ordinary input, not only the largest | Setup cost that the large input repays |
| The slow path and the input the shortcut cannot help | A new worst case |
| The whole operation as the user runs it | 104 times in a lookup was 2.83 times over HTTP |
| Every platform you ship | A win on one and a loss on another |
| Peak memory and disk | Time bought with space |

## Keeping it

- Add a check on a count when one exists: calls, comparisons, files read. It does not flake, and it fails for the right reason.
- With a time budget, keep a ceiling that is lowered when main improves and is raised only on purpose.
- Prefer a design in which the cause cannot return, such as a required argument in place of a default that scans everything.
