# Choosing targets, going upstream, and running agents

## Choosing a target

- Start from what you use every day and what makes other work wait: builds, tests, CI, editors. Slow code makes its own tests slow, so the cost is paid on every change.
- To order targets nobody has complained about, multiply the saving by how often it runs. A wait someone named needs no such proof. A correct change of 2.7 times was [declined because it saved under 0.01% of a core](https://github.com/pithings/unkernel/pull/190#issuecomment-7427949438).
- When your profile ends inside a library, look there. He moved from tuning his own packages to the standard library because it was [faster and helped everyone](https://zenn.dev/mizchi/articles/optimize-moonbit-core).
- Look for work larger than the question, without waiting for a profile. A profile of a typical load hides lopsided inputs.
- Write a new tool only when the execution model is the limit and a patch cannot change it. He first tried to improve StrykerJS with patches, then [built his own](https://zenn.dev/mizchi/articles/introduce-mutator) to run mutants in memory. If you lack a profiler for the platform, build that first.
- For CI, start from the job that ends last and work backwards. The ideal run [does nothing when nothing changed](https://speakerdeck.com/mizchi/cd-gai-shan-nokan-suo).

## Sending a speedup to someone else's project

A speedup that keeps the interface is one of the easier changes to accept, and [sending what you do not understand is out of the question](https://zenn.dev/mizchi/articles/optimize-moonbit-core).

1. Search open and closed Issues and pull requests for the idea. Check whether a primitive exists, whether the compiler team plans to handle it, and whether the slow form is deliberate.
2. Read the project's policy on AI-written changes and follow it. One pull request of 2.3 times was [closed as suspected automation](https://github.com/pithings/wland/pull/9#issuecomment-7612033379) without a technical review.
3. Send one idea per pull request, with no new public interface. A bundle hides which half [costs and which half gains](https://github.com/moonbitlang/core/pull/3712#issuecomment-5377468100).
4. Show who meets this in real use, the cause, a table for every backend with the slower rows, the commands to repeat it, and a test that fails without the change.
5. The user sends it. An agent [opened one on its own](https://github.com/rolldown/rolldown/pull/10677#issuecomment-5293327769) and he had to apologise.

Objections raised on changes that were merged: unsafe builders made public, memory traded for time, short inputs not measured, and a new worst case.
Closed does not mean lost. Of 25 closed performance changes to MoonBit's repositories, 17 landed through another pull request, often a stronger form of the same idea.

## Running an agent on a metric

Points without a link are our reading of [how he describes his loop](https://zenn.dev/mizchi/articles/ai-coding-loop-formal).

- The person supplies the first design, the metric, and the test harness. The loop does the rest.
- Good metrics are numbers a machine decides: a benchmark count, peak memory, lint warnings, survivors with a verdict. If it needs taste, the person is called every time.
- State in the goal what ends it, what may be merged, and what must not change. A day of unattended work once [produced pull requests and merged none](https://x.com/mizchi/status/2133557229857194123). The goal, as he quotes it, asked only for pull requests.
- Fix the acceptance rule before seeing results. Do not reuse the inputs you tuned on to confirm the gain.
- Reject a change that also weakens a test, a threshold, or the oracle. Adding a case is welcome.
- Watch for a proxy that improves alone. Supporting the 300 most popular packages [hid how much of the standard library was missing](https://x.com/mizchi/status/2135034672891724145).
