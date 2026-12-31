# Templates

For `en`, use the wording below. For `ja`, write natural Japanese, but take each heading, the confirmation tag, and the fixed lines exactly from this table, because `pr-verify` finds the verification section by its heading, and `feature-verify` the Expected behavior.

| `en` | `ja` |
|---|---|
| Background | 背景 |
| Purpose | 目的 |
| Scope | スコープ |
| Not included | 含まれないもの |
| Dependencies & Parallel Execution Plan | 依存関係と並列実行計画 |
| Requirements | 要件 |
| Specs | 仕様 |
| Dependencies | 依存関係 |
| Acceptance Criteria | 受け入れ条件 |
| Target State | 理想状態 |
| Verification | 検証方法 |
| What to do | やること |
| Expected behavior | 期待する動作 |
| [NEEDS CONFIRMATION] | [要確認] |
| CI passes on the change. | この変更のCIが通っている。 |
| The behavior of this Issue is verified after the merge. | このIssueの動作は、マージ後に検証する。 |

`T1`, `P1`, and `V1` are temporary IDs of an implementation, a person, and a Verification Issue. A body other than the Epic's names a dependency by its title, never by such an ID.

## Summary to approve

Show each of these, leaving out what does not apply:

- The Epic's title, background, target state, and verification, or that there is none and why
- Out of scope, each item with the source's wording that excludes it
- Each implementation Issue's title, what it depends on, background, requirements, specs, target state, and full verification
- The dependencies as the Epic will show them
- Each person Issue's title, the Issues it waits for, and what to do
- Each Verification Issue's title, the Issues it waits for, and its Expected behavior, with the line "Approving this summary approves this Expected behavior. It is your consent to verify it after the merge and to make at most two repairs."
- Proposed additions, `A1`, `A2`, and so on, each with where it goes and why, with the line "Additions are included only when your reply names them."

Issues that differ only in one value may share one entry with a table of their titles and values.

## Bodies

Every body ends with the line `<!-- created-by: create-github-issues -->`. Omit Scope or Specs when the source holds nothing for it.

| Issue | Sections, in order |
|---|---|
| Epic | `## Background`, `## Purpose`, `## Scope` with only **Not included:**, `## Dependencies & Parallel Execution Plan`, `## Acceptance Criteria` with `### Target State` and `### Verification` |
| Implementation Issue | `## Background`, `## Requirements`, `## Specs`, `## Dependencies`, `## Acceptance Criteria` with `### Target State` and `### Verification`, one list with no subheading |
| Implementation Issue with sub-issues | `## Background`, `## Dependencies & Parallel Execution Plan` of its own sub-issues only |
| Person Issue | `## Background`, `## What to do` |
| Verification Issue | `## Expected behavior`, a list and nothing else |

When a Verification Issue holds everything an implementation Issue requires, its Target State is only the line "CI passes on the change." and its Verification only the line "The behavior of this Issue is verified after the merge."

The dependency plan names every child once as a `{{T1}}` token, replaced with its real number after creation. It is a table past 12 children:

```mermaid
flowchart LR
  subgraph Wave1[Wave 1: can start in parallel]
    T1["{{T1}} <title, with a double quote written as #quot;>"]
  end
  subgraph Wave2[Wave 2: can start in parallel]
    T2["{{T2}} <title>"]
  end
  T1 --> T2
```
