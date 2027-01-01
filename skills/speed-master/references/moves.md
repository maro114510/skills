# Moves, what they reached, and when they lost

Figures are from the linked pages, mostly mizchi's own, on the inputs named there. None was run again for this file.
Every large factor grows with the input size, so read it as "cost stopped growing", not as a constant.

Two counts of his pull requests set expectations. They are ours and take the best row of each one, so they flatter. The second leaves out feature work that also contains a speedup.

| Set | With a time figure | Median | 10 times or more | 100 times or more |
|---|---|---|---|---|
| Merged into MoonBit's official repositories | 56 | 3.85 | 16 | 5 |
| Other projects, all states | 67 | 1.9 | 7 | 2 |

## 1. Repair the shortcut that already exists

Look here first. The fix is small and the design was already accepted.

| Case | What was wrong | Result |
|---|---|---|
| [bit](https://github.com/bit-vcs/bit/pull/11) | One negation rule anywhere disabled pruning for every ignored directory | Directory walk 1,860 to 9 ms, whole command about 1,900 to 29 ms |
| [pkfire](https://github.com/mizchi/pkfire/commit/56c2e2c) | The cache key hashed a listing that contained the cache itself | 2,917 to 5 ms right after a build |
| [Lyren](https://github.com/ubugeeei-prod/lyren/pull/3876) | One unsupported import made the whole program skip the optimizer | Most of a gain of 15 times |
| [bit](https://github.com/bit-vcs/bit/pull/110) | The object holding the cache was rebuilt on every call | One index parse per command. The [same mistake](https://github.com/bit-vcs/bit/pull/111) was then found in a second backend by searching for the pattern |

Search for a coarse test such as "any X exists" that turns a skip off, a cache with no recorded hits, and a fallback path that nobody meant to be the usual one.

## 2. Do not do it

| Move | Case | When it lost |
|---|---|---|
| Narrow the scope | A default glob scanned every TypeScript file of a monorepo for one style tool. [Build 158 to 37 s](https://zenn.dev/mizchi/articles/next-ci-tuning-case-gixo). The argument became required so it cannot return | |
| Collect only what the query needs | Text search in a page: [18 ms of indexing and search to 0.6 ms](https://zenn.dev/mizchi/articles/fast-dom-text-search) in the simplest version | Queries not known in advance |
| Ask the small question | A prefix test ran a full search: [53 µs to 6 ns](https://github.com/moonbitlang/core/pull/3841) on a mismatch | The matching case gained 2.3 times |
| Leave out what is unused | Unused runtime dropped from each module: [1,187 to 12 ms](https://github.com/ubugeeei-prod/lyren/pull/6054) for 460 modules | |
| Stop at the first failure, likely ones first | [First failure 109 to 8 s](https://github.com/ubugeeei-prod/lyren/pull/5006), simulated | One of two passing jobs was not faster |

## 3. Reuse, resume, recompute only the change

| Case | Result | Limit he reports |
|---|---|---|
| [Incremental Markdown parse](https://github.com/mizchi/markdown.mbt/blob/main/docs/perf-10x-investigation.md) | Tuning the full parse had a ceiling of 2.4 times. Not parsing again gave 32.6 times at 100 paragraphs | Users first saw 6.7 to 9.1, because producing the output had become the cost. Patching the output too gave 33.9 for an edit at the end and 7.5 in the middle |
| [Compiler with nothing to do](https://github.com/mizchi/zust/blob/main/PERFORMANCE.md) | 84 to 2 ms by checking file stamps before reading anything | Stamps can lie: a file replaced by one of the same date and size looks unchanged |
| [Mutation testing](https://github.com/mizchi/mutator/blob/main/docs/comparison.md) | Unchanged rerun 3 to 6 times faster than StrykerJS | First runs are slower on four of five projects |
| [Test planner](https://github.com/mizchi/polyproctor/blob/main/docs/kpi.md) | Rerun after a failure 63.1 to 1.9 s | Little to resume when the first run stopped early |

- **Stop early when the output did not change.** A rebuilt stage with the same bytes ends the chain there, for each later stage whose other inputs are also the same and whose own output still exists.
- **What you leave out of a key matters as much as what you put in.** Names and positions that cannot affect the result cause needless misses.
- **A cache can cost more than the work.** Half the layout calls of one dashboard were repeats. A cache made such dashboards 6 to 7% faster and block pages 2.7 to 5.1% slower, and was rejected, because ["the cost is retention, not lookup"](https://github.com/mizchi/crater/blob/main/benchmarks/BASELINE.md).
- **Prefer pruning to caching when both work.** A bound that is computed fresh cannot go stale.

## 4. Fix how the cost grows

The square is usually hidden inside an innocent call: a slice, a concatenation, a listing, a linear `find`, a fallback scan, a count from the start of the line.

| Case | Result | At small or ordinary sizes |
|---|---|---|
| [Intersect 100 keys with 100,000 by scanning the small side](https://github.com/moonbitlang/core/pull/4369) | 830 to 1.24 µs | No change at 10,000 against 10,000 |
| [Router that joined strings per segment](https://github.com/moonbitlang/moonback/pull/4) | 14.4 µs to 138 ns at 128 segments | 2.83 times over HTTP, nothing on ordinary routes |
| [Notify subscribers](https://github.com/mizchi/luna.mbt/commit/ddc2a73) | 49 to 1.05 ms at 2,500 cells | |
| [One walk of a syntax tree instead of one per rule](https://github.com/mizchi/astscan/blob/main/docs/performance.md) | 2.6 to 14 times faster than ast-grep with 207 rules, depending on the code base | 2.1 times with 14 rules |
| [Index the keys of a JSON filter](https://github.com/moonbitlang/core/pull/4146) | 41 times on many properties, in a maintainer's measurement | 14 to 16 times slower on 3 to 5 properties. Not merged |

An index has a build cost. Measure few lookups against many keys before keeping one.

## 5. Stop waiting, stop crossing

- A CPU profile hides waiting. Boot work on one kernel gained from [an interrupt instead of polling](https://github.com/pithings/unkernel/pull/311) and [a wake-up instead of a retry timer](https://github.com/pithings/unkernel/pull/312), up to 2.6 times. One configuration of the second got 14% slower.
- Overlapping requests gains only where there is latency: [180 to 97 ms with an 80 ms delay, nothing in memory](https://github.com/pithings/unkernel/pull/186).
- Fewer requests is a guess about time. Batching cut requests [from 16 to 4 and the median rose](https://github.com/ubugeeei-prod/lyren/pull/3935) from 148 to 155 ms.
- Across a language or process boundary, move the whole loop. The same heap gained inside Wasm and [lost when called once per item](https://github.com/mizchi/jsimd/blob/main/experiments/simd-priority-queue/README.md).
- At a few milliseconds the process itself is the floor. Count start-up before promising more.

## 6. Tune what is left

| Move | Reached | Lost when |
|---|---|---|
| Existing bulk primitive | [52 times for a copy](https://github.com/moonbitlang/core/pull/3788) | |
| SIMD | [5 to 25 times where it applies](https://zenn.dev/mizchi/articles/optimize-moonbit-core), by his estimate | Short input, a likely early exit, a serial step, or data that must be copied in first. A full [JSON index gained 1.27 times](https://github.com/mizchi/simd) because one stage stayed serial |
| Hardware instruction | [SHA-256 9.4 times](https://github.com/bit-vcs/bit/pull/84) | |
| Fewer allocations | Median 2.1 over 19 MoonBit changes | One version that removed the top allocation was [13 to 18% slower](https://github.com/moonbitlang/core/pull/3639#issuecomment-4809407467) |
| Skipping bounds checks | Up to 6.1 | |
| Threads | Up to the number of cores, never past the longest single task | Small inputs, nested pools, memory freed by another thread |

- The same trick can win on one target and lose on another: word-at-a-time comparison was 3.3 to 4.6 times faster natively and [about 37 times slower in JavaScript](https://github.com/moonbitlang/core/pull/3713). Measure every target you ship.
- A guard added to a large function can stop it from being inlined, and [every call then pays](https://github.com/moonbitlang/core/pull/3777#issuecomment-5352307912). Put the guard in a small function of its own.
