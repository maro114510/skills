# PR Description

## Template

When Step 1 printed a template, fill in every section of it and follow its instructions, leaving its comments out of the body. Headings and checkbox labels stay as written, and the text you write follows `LANG`. Add a section below under its own heading only when it holds something no template section takes.

## Sections

Without a template, use these as `##` headings in this order, and leave out one with nothing to say.

| `en` | `ja` | Content |
|---|---|---|
| Background | 背景 | Why the change is needed, for a reviewer who lacks the context, ending with the `Closes` and `Related` lines |
| Summary | 概要 | What is different once this merges, in 1-3 sentences, never how it is done |
| Implementation Details | 実装方針 | One sentence per decision: the tradeoff accepted and the alternative rejected |
| Changes | 変更内容 | What changed by behavior or area, in one folded block |
| Impact | 影響範囲 | What merging affects, with breaking changes called out |
| Concerns | 懸念点 | Open risk a reviewer should weigh; when unsure, include it |
| Future Considerations | 今後の検討事項 | What was deliberately left out, and why |
| Test Plan | テスト計画 | Unfolded, what was not run, not verified, or failed, each with its reason. Then what ran, with its result, in one folded block |

- Put each fact in one place only, the section it fits most specifically.
- Write each paragraph or bullet as a single source line, because GitHub renders every newline as a line break.
- Fold with `<details>` and a `<summary>` line followed by a blank line, or GitHub renders no Markdown inside. Never fold a `Closes` or `Related` line or a checkbox.

## Compact Pass

Re-read the draft as a reader with no other context, and delete what repeats, what the diff already shows, and what fits no section.

## Title

Conventional Commits, specific, under 70 characters, with `!` for a breaking change: `fix(auth): handle expired JWT on refresh`. Imperative for `en`; for `ja`, a Japanese subject after the English type and scope.
