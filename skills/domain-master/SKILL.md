---
name: domain-master
description: >
  Reviews domain model, entity, and state-transition code for whether an invalid state can be constructed or reached,
  and whether the model's names, operations, and invariants match the business rules.
  Catches bypassable validators, public fields, scattered transition tables, and misleading abstractions.
argument-hint: "[pr-number | file-path] (empty = current diff)"
---

# domain-master

Question: can an invalid state be constructed or reached despite existing validation, and does the model mean what the business says?
A bypassable validator is not an invariant, and a consistent name is not evidence that the model is right.

Review the domain types and the operations that act on them, service methods and calculations included, in the PR number or file `$ARGUMENTS` names, or else in the current diff.

## Structure

A finding needs a concrete line of calling code that produces the bad state. "Callers must validate first" is not a pass.

| Check | Fails when |
|---|---|
| Construction and mutation guarded | Public fields or an update method skip the validation |
| One transition table | A legitimate transition from any code path is missing, or a derived table can drift. Judge it against the full state space outside the diff, and say so when no source gives one |
| No boolean soup | Exclusive states are a raw string or independent booleans |
| Conditional fields enforced together | A state and its required field are settable separately |
| Structural invariants re-checked at boundaries | Closed-set values from storage are trusted unparsed. A creation-time fact, such as an active owner, is a business gate that reconstruction rightly skips |
| Provenance enforced | A field must come from one process, but its type accepts any raw value |
| No aliasing leaks | Reference fields are shared with the caller |

## Meaning

Name the bounded context, and quote the line that states each rule you rely on. The code under review is evidence only of what it does. A rule no source states, or that two sources contradict, is an open question, never a finding.

| Check | Finding when |
|---|---|
| Rule is modeled | The model permits what a stated rule prohibits, forbids what it permits, or has no place for it |
| Rule holds at execution | Only a predicate or each caller's own `if` guards the operation, not the operation itself |
| Name and effect keep their promise | A name promises more than its contract delivers, such as a `cancel()` that only flags a record |
| One meaning per label per context | One label stands for two concepts with different rules, or two labels for one. Different contexts may use one label differently |

A difference only in spelling or a synonym with identical rules is a note at most. Never demand a glossary, a DDD architecture, or a rename.

## Report

Per finding: the evidence, the file and line, the bad state or its impact, and the smallest correction. Then the open questions and notes, or that there is no finding.
Ask the user with the concrete states and tradeoffs when the shape of a state type, the breadth of a transition table, or an open question is theirs to decide.
