---
name: diagram-conventions
description: >
  Create or review a diagram: pick the diagram type that fits what the reader must understand,
  follow that type's established notation, and keep the source's meaning exact. Outputs Mermaid.
  Use for "draw this as a diagram", "make a flowchart", "review this diagram",
  "図にして", "フローチャートを書いて", "シーケンス図にして", "この図をレビューして".
argument-hint: "[source text | file path | diagram to review] [type <diagram-type>]"
---

# diagram-conventions

Create or review exactly one diagram whose meaning matches its source, and show the reader how it is organized.

## Principles

| Principle | Rule |
|---|---|
| Correctness | Never add an element or relation absent from the source, and never drop an important one present in it, including conditions, branches, and exceptions |
| Conformance | Follow the symbols and semantics of the chosen diagram type |
| Clarity | Granularity and layout leave no way to misread the meaning |

When a principle conflicts with looking complete or tidy, the principle wins.

## Limits

- Choose the type by what the reader must understand, and keep a type the user names when it fits. Draw it in the closest Mermaid diagram, and say where a Mermaid element only stands in for the notation.
- Where the notation or Mermaid needs something the source does not state, such as a start symbol, a duration, or a multiplicity, use a form that needs none and list it as not stated. When none exists, ask before drawing; list a value or order the layout forces as an assumption.
- When one diagram cannot hold the source without breaking Clarity, say so and ask how to split it.
- In a review, list each defect with the principle it breaks and its evidence, most severe first, then give the fixed diagram. Never report a style preference as a defect. Without a source, say that Correctness was not checked.

## Validate

Write the Mermaid source with your file-writing tool into a temporary file outside the repository, from `mktemp`, and never into shell command text, including a heredoc, because a line in it can end the command and run the rest. Remove it afterward. Without `mmdc`, run it as `npx -y -p @mermaid-js/mermaid-cli@12 mmdc`; install nothing.

```bash
mmdc -q -i "<Mermaid source file>" -o - -e svg >/dev/null
```

Fix a syntax error and render again. When the tool itself fails, keep the diagram and say it is unvalidated and why. Validated means the exact output diagram rendered with exit 0.

## Output

Reply in the user's language: in a review the defects first, then the diagram, the question it answers and why this type, how it is organized, what was not drawn, not stated, or assumed, and whether it was validated.
