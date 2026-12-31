# Shell tests

How a shell test in this repository is written, and which layer it belongs to.
Each script's suite is `test-<script>.bats` beside it, and the suites of the repository's own scripts are in this directory.
`tests/run-bats.sh` runs them all, here and in CI.

## Principles

A test fails whenever behavior someone relies on breaks, passes whenever it does not, and is fast enough to run at every change.

1. Protect behavior seen from outside: the exit code, standard output and error, what was written, and what must not be done.
2. Shell connects parts. Keep decisions in a part that only turns input into output, and test the two apart.
3. Test one thing once, in the lowest layer that can show it.
4. Hide no failure. Discard no exit code, and never read a failed probe as absence.
5. Give the same result alone, in any order, and beside other tests. Touch no personal setting, credential, or process.
6. Wait for a fact, never for time to pass. Let a test replace the clock.
7. Prefer the real thing, such as `git` and files. A fake stands only at the edge of an external service, and is checked against the real one.
8. Judge a test by whether it notices a deliberate fault, not by a count or a coverage figure.

## Layers

What a test starts and touches decides its layer. There is no quota: ask which lowest layer can catch the fault.

| Layer | May touch | Shows | Amount | Example |
|---|---|---|---|---|
| Base: decisions | One start of `jq` or a function. No network, no `git` | Rule tables, conversions, boundary values, malformed input | Most examples, batched in one start | The first test of [test-oe-ready.bats](../skills/orchestrate-epic/scripts/test-oe-ready.bats), with its cases in [ready-decisions.jq](../skills/orchestrate-epic/scripts/testdata/ready-decisions.jq) |
| Middle: one command | The whole script, real `git`, a temporary directory, a fake external service | Arguments, exit codes, writes, failed reads, interruption and cleanup | Representative cases of the command's contract | [test-lock.bats](../skills/implement/scripts/test-lock.bats), [test-oe-watch-process.bats](../skills/orchestrate-epic/scripts/test-oe-watch-process.bats) |
| Top: connections | Several commands, or the real external service | The parts work together, and the fake matches the real service | Very few | [test-oe-flow.bats](../skills/orchestrate-epic/scripts/test-oe-flow.bats), [github-shapes.sh](github-shapes.sh) |

## Practices

| Practice | Because |
|---|---|
| In a base test, wrap the production rules unmodified | A copy keeps passing when the rules change |
| Collect all output of a rule, and compare it as a list | A rule that prints nothing otherwise drops its case, and the table still passes |
| Set `GIT_CONFIG_GLOBAL` and `GIT_CONFIG_NOSYSTEM` before any `git` | A personal commit hook ran on every sandbox commit |
| Keep a fake command as a tracked executable in `testdata`, and put its directory or a link to it on `PATH` | macOS scans a newly written executable at its first start, 0.4 to 1.9 seconds each |
| Build a sandbox once in `setup_file`, and copy it for each case | Building it again for each case costs far more than the case |
| Show several facts with one run of a script | One run starts dozens of processes |
| Put a fake `sleep` or `date` on `PATH`, or wait until a file or a process shows the event | A real limit of seconds fails on a busy machine |
| End a `[[ ]]` or a `!` that is not the last line of a case with `\|\| false`, or use `[ ]` or `run !` | Bats passes over its failure, always for `!`, and under Bash 3.2 for `[[ ]]` |
| Name the case or the row in the output before a check in a loop | A failure must say which one it is |

## Changing tests

- A case may go when a remaining test catches the same faults. Break the behavior it protected and see that test fail, then name both in a `Removed-Test` line, as the [test policy](../skills/implement/references/test-policy.md) says.
- A green run does not show that a rewritten test still notices faults.
