# From both ends: the ledger, the floor, and the bold design

A profile shows only the program that exists. It ranks today's costs and cannot say that most of them have no reason to exist.
So work from both ends, and let the difference between them choose the design.
This page is our own method. The linked cases are mizchi's.

## Outside in: the ledger

Follow one real operation from the user's action to the moment they can use the result. Write one row for each thing that must finish before that moment, in order, down to the function or plugin that owns it.

| Layer | What it does here | Time | Touched | Needed | Who else is running |
|---|---|---|---|---|---|

- Follow the longest chain of rows that wait for each other. Those rows add up to the measured wait, and two jobs of 10 seconds side by side are one wait of 10. A remainder is an unknown, so split it until it is small.
- `Touched` and `Needed` are items or bytes. Their ratio finds waste that a flat profile hides.
- Small rows count together. Fifteen plugins at 20 ms are a row of 300 ms with one cause: all of them start before the user can read.
- Ask of every row whether the user's moment waits for it. A row that does not is moved behind that moment, not optimized.

## Inside out: the floor

Now ignore the program. State the answer the user needs in bytes and items, then price it from the machine up.

1. Measure the primitives here instead of remembering them: read, decompress, parse, compare, one round trip, one process start, one layout of the visible part.
2. Multiply by what the answer needs, not by what the program touches.
3. Write the smallest throwaway program that gets the real answer from the raw data, and time it. This is the floor of that design. Another design can be lower: a program that reads all the raw data says nothing about a valid index that already exists.

| Now against the floor | What it means |
|---|---|
| Under 2 times | Stop if the target is met. Else try a faster way to write the throwaway program itself, then a design that differs in kind |
| 2 to 10 times | One or two rows of the ledger hold it. Remove them |
| Over 10 times | The design is wrong for this question. Unless a cheap fix already meets the target, draw a new one |

When the hot part is a plain loop near its floor, go below the language: how many bytes per second against what memory delivers, whether each step waits for the last one, whether the data is contiguous, how often it crosses a boundary, whether cores are idle.

## Bold designs

Write at least three designs that differ in kind before choosing, and make one of them abolish the mechanism that is slow. Price each against the floor on paper, then try the one that could reach the target with the least new state.

| Turn it around | Ask | Case |
|---|---|---|
| Direction | Can it start from the end the answer is at? | The last 12 messages of a session log came from the last frames of the file in 1.1 ms. Decoding the whole 4.8 MB took 59 ms |
| Existence | What if the index, cache, or daemon were gone, and every core simply read everything? | A search that always timed out at 30 s while building an index scanned all 2 GB of raw logs in about 1 s on 8 cores, with no index |
| Time | Can it be done before the question: when written, at build time, on the first sign of intent? | A compiler decides that nothing changed [from file stamps](https://github.com/mizchi/zust/blob/main/PERFORMANCE.md), before it reads a source |
| Shape | Would the answer be one read if the data were stored the way it is asked for? | Rules that each walked a syntax tree became [one walk](https://github.com/mizchi/astscan/blob/main/docs/performance.md) over a flat array |
| Execution model | Must it start, load, or rebuild once per item? | [Mutation testing](https://github.com/mizchi/mutator/blob/main/docs/design.md) compiles every mutant once and switches between them in memory |
| Substance | Is the thing being copied or sent empty, equal, or unseen? | Starting a worker became 12 times faster by [not writing pages that were already zero](https://github.com/ubugeeei-prod/lyren/pull/3286) |
| Owner | Would a narrow part of your own beat the general one, given your constraint? | He first tried to patch a tool, then [built his own](https://zenn.dev/mizchi/articles/introduce-mutator) because its model was the limit |

The first two cases are ours, measured on one Apple M1 with 2,300 session logs. The tail reader returned the same messages as a full decode in all 471 sessions compared, after a short session exposed an endless loop that the large ones never reached. The scan matched raw text, so a real search still has to filter what it finds.

A bold design earns its place in the same way as a small one: the same answers, a factor measured on the user's operation, and the cost of the new state named. Try it on the smallest inputs too: a new design has new edges.
