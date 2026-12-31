# The skills' scripts stay in shell and jq

## Context

Skills are installed by copying files, with no build step, and run on the owner's Macs. Their scripts call `gh` and `git`, and decide what comes next from what GitHub answers. A Go version of `oe` was written and removed before it shipped. Whether another language fits better kept coming up, each time without a comparison.

## Decision

The scripts stay in bash and jq. Bash connects commands and checks their exit codes, and jq decides from data.

This is reconsidered when one of these happens:

- A wrong action in a real run is caused by a failed read that passed for an empty one, or by untyped text passed between two scripts.
- The owner decides that `oe` starts and watches agents as a resident process. That part is then written outside shell from the start.

## Rationale

| Alternative | Why it lost |
|---|---|
| Go | Needs a binary built and distributed for each release. The removed version grew to about 37,000 lines, more than half of them for features later dropped |
| Rust | Needs a binary as Go does, and no skill collection surveyed holds Rust in a skill |
| TypeScript run by Bun | Copies like shell and gives types, but adds a runtime to every Mac, and its types address few of the defects found here |
| A harness SDK | Ties the scripts to one harness, and Claude's asks for an API key instead of the subscription |

| Decisive reason |
|---|
| No wrong action seen in a real run was traced to shell semantics in a script |
| Of 47 past defects in how scripts handle data, a review judged that a strict type system would have stopped 5, none of them seen in a real run. Most were wrong rules for a case the author had considered |

## Consequences

- Installing stays a copy of files, and an agent can read and run each script as it is.
- Nothing but tests and review catches an exit code that is dropped, or wording that a writer and a reader must keep equal.
- Process control in `oe` needs perl, and stays the hardest part to change.
- [The Discussion on a TypeScript trial](https://github.com/maro114510/skills/discussions/1472) holds the evidence and its limits.
