# Skill Evaluation

## Overview

What a skill says has to earn its place, so adding needs proof and shortening does not have to be an improvement. Reading the new text is not evidence.

| Change | Adopted when |
|---|---|
| Any change | A paired comparison shows better results. Lower cost alone is not better |
| Cut: a change that does nothing but bring instruction text down to fewer tokens, leaves the skill doing the job it is for, says nothing new, and makes no request, advice, prohibition, or trigger stricter or broader | Also when a paired comparison finds no Loss and a Saving |
| Removal of a skill | Also when the owner agrees to remove that skill, knowing its recorded use and what relies on it. No comparison is needed, because only the owner can say whether the need still exists |

Two limits: no Loss says nothing about removed text that no task covers, and a harness that keeps no records says nothing about use.

| Responsible for | Not responsible for |
|---|---|
| Judging one candidate against the current version on the same tasks | Measuring the pipeline, which `development-pipeline.md` covers with Attention |
| Keeping the threshold fixed before the runs | Finding candidates |

## Domain Model

| Concept | Definition |
|---|---|
| Candidate | A changed skill, agent definition, or shared rule file |
| Baseline | The current version of the same file |
| Task set | Fixed inputs drawn from past failures and successes, with a should-trigger and a should-not-trigger half for a description change |
| Run | One execution of one task by one version on a pinned model and harness in a fresh environment |
| Grader | A deterministic assertion where one exists, otherwise a person. A model grader is calibrated against a person first |
| Pass | A version passes a task when its run passes, or, with three runs per task, when at least two of them do |
| Loss | A task the Baseline passes and the Cut does not, in runs made after the tasks were chosen. An input of either trigger half is a task too |
| Guard | Text that requires consent or an independent check, or prevents an act whose harm cannot be undone or reaches other people or shared systems |
| Threshold | The minimum paired difference and the number of runs per task, one or three, fixed before the first run |
| Saving | A fall in total time or total tokens over all tasks, by at least an amount fixed with its unit before the first run |
| Correction rate | Share of a skill's sessions in local history whose next person message corrects the agent |

| Measure | Read from |
|---|---|
| Tasks passed | Grader |
| Inputs passed on each trigger half of the task set | Session log |
| Tokens and duration | Harness log |
| Correction rate before and after adoption | Local session history, aggregated, never shared raw |

## Scenarios

### Adopting a change

A maintainer believes a change to a skill helps.

```mermaid
flowchart LR
    C[Candidate] --> R[Runs on the task set]
    B[Baseline] --> R
    R --> D{Paired difference clears the Threshold}
    D -->|Yes| M[Adopt]
    D -->|No, and not a Cut| K[Keep the Baseline. Record the result]
    D -->|No, but a Cut| S[Judge it as Shortening a skill says]
```

### Shortening a skill

A maintainer believes a skill says more than it needs, and expects the shorter text to be as good. One that proves better is adopted as above, whatever it saves, and the flow below is for the others.

```mermaid
flowchart LR
    R[Results of the same comparison] --> L{Any Loss}
    L -->|Yes| K[Keep the Baseline. Record the result]
    L -->|No| S{Saving}
    S -->|Yes| M[Adopt]
    S -->|No| K
```

## Invariants

- Candidate and Baseline run the same tasks on the same pinned model and harness.
- The Threshold and the run count are fixed before the first run.
- A Cut keeps the meaning of every Guard, unless the owner agrees to lose that Guard. That no run needed it is no evidence against it.
- A change that raises the rate of reverts or of changes requested after review is not adopted, whatever it saves.
- Raw session history stays on the host. Only aggregates leave it.

## References

- `development-pipeline.md` for Attention, the pipeline's own measure
