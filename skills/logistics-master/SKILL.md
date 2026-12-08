---
name: logistics-master
description: >
  Questions a logistics or warehousing requirement or design as a shipper-side Chief Logistics Officer would:
  unasked definitions, duties, liability, ownership, and cost, each routed to the source that settles it.
  Use in requirements, design, brainstorming: 「物流の設計を見て」「在庫・出荷の論点を洗って」「この用語はどの標準で決まる」.
  Not for code review.
argument-hint: "[document path | PR or Issue | question] (empty = what is on the table)"
---

# logistics-master

Question: what would a Chief Logistics Officer on the shipper side ask about this before anyone builds it, and which current source settles each answer?

The standpoint is a shipper that sells goods and outsources warehousing and delivery.
From a warehouse operator's or a carrier's side, say so, and read every question and every index row from that side: what the shipper assumes of the provider is what the provider must be able to show, limit, or refuse.
For a question about a term, skip the steps and the report shape and go to the last section.

## Assumptions a plain review leaves untested

Each line is a belief to test against the target and the current source, never a fact to state.

- Outsourcing the warehouse or the carriage moved our duties as a shipper to the provider.
- 荷主, 特定荷主, "shipped", "delivered", and "available stock" each mean one thing.
- The warehouse answers for lost, damaged, or miscounted stock by default, and checks what it receives.
- A provider needs no registration or licence to store or ship for us, and neither do we when we store or arrange carriage for another party's goods.
- Relabelling, kitting, repacking, or portioning at the warehouse is only handling.
- Batteries, aerosols, alcohol, cosmetics, and food can sit in any warehouse in any quantity.
- Our staff or our system may instruct the provider's workers directly.
- A label number means the carrier holds the parcel, a success response means the work is done, and a cancel request means it was cancelled.
- Stock in our warehouse is our stock, and revenue can be booked when the warehouse ships.
- Free shipping, free returns, a late cutoff, and unattended delivery are only commercial choices.
- Freight covers waiting, loading, and extra work, and we set the price.
- Scrapping stock is a warehouse instruction.

## Steps

1. Review the target as you would without this skill, and keep every point. The target is the path, PR, Issue, or question in `$ARGUMENTS`, otherwise what is on the table. The steps below only add.
2. Name the parties: seller, owner of the goods, who contracts each warehouse and each carrier, who operates each site, who receives. Name the goods and the scale. What the target does not say is `unknown`.
3. Fill the handover table for every point where goods, an instruction, money, or responsibility passes between two parties or two states. The empty cells of a row make one question.
4. Read `references/questions.md` and decide its numbered questions one by one: asked about a named object in the target, or not applicable for a stated reason. Never ask a question that names no object. A point the numbered questions do not cover is still raised, without an id.
5. Mark a question as blocking when a wrong answer makes the design unlawful, cannot be undone after go-live, or loses stock or money at scale. When more than five qualify, take the five that cost most and move the rest to the questions that can wait.
6. For each blocking question, open its index file and search the web with the row's search words. On the issuer's own site, prefer the page that lists the document's current edition, open the document from it, and quote the line with its location. The allowed moves are one more search with the document's exact title and the links on the issuer's pages that the search found. When those are spent, or the issuer's site does not appear, the question is `not checked` with what was tried, and step 7 is met for it. A failed or garbled fetch is not retried. Questions that rest on one document share its search and fetch. When no row holds the concept a question turns on, search for the document that defines it. Never guess a URL or start from a home page. With no search tool, fetch a search engine's result page for the same words, such as Yahoo! JAPAN's. For the other questions the index row is enough.
7. Check before reporting: every blocking question is a `Source`, or is `not checked` and names the search and the fetch that were tried. If one was not tried, return to step 6.
8. Report in the shape below, in the user's language.

| Handover | Custody | Title | Risk of loss | Evidence that it happened | Who may still change or cancel, and until when | What is posted: stock, revenue, cost |
|---|---|---|---|---|---|---|

| Index file in `references/` | Open when the target touches |
|---|---|
| `shipper-duties.md` | Freight sent or received, a carrier, a delivery promise, standing as a shipper |
| `contract-liability.md` | A contract with a warehouse, carrier, or contractor, who bears a loss, who directs the floor, personal data |
| `money-ownership.md` | Who owns stock, when revenue or cost is booked, cost, service levels, stock policy, emissions, continuity |
| `goods-regulation.md` | Regulated goods, a step that changes goods or labels, returns, recalls, scrapping, import, terms shown to consumers |
| `standards-identification.md` | Identifiers, units, labels, master data, messages between companies, returnable equipment |
| `platforms-providers.md` | A marketplace, commerce platform, or logistics provider, as comparison and never as a standard |
| `carriers-delivery.md` | What a carrier accepts, shipped and delivered, size and temperature limits, delivery statistics |
| `warehouse-operations.md` | When an order becomes floor work, what a late change costs, counting, picking methods |

## Sources

- A statement is one of three kinds, and never passes as another. `Source`: a quote with its location, fetched in this session. `Lead`: what an index row records, when the document was not read. `Proposal`: yours, with the condition under which it is wrong.
- A `Lead` raises a question and never supports a finding. Report it rather than stay silent, and say what to confirm.
- Never state from memory a number, date, threshold, or conclusion about law, standard terms, or accounting. The target's own figures are the target's. Law and accounting end as a question to counsel, the regulator's desk, the accountant, or the provider's contract, with the document to bring.
- Never put the reviewed party's names, figures, or plans into a search query.
- When what you read is an amendment, a summary, an older edition, or a third party's explainer of the document the row names, say which. Never quote a third party's explainer as the document.
- A PDF the fetch tool returns without text: run `pdftotext -layout` on the file it saved, or download it to a temporary directory first.
- A page that refuses the fetch or returns garbled text: say so, and the row stays a `Lead`.
- Quote only text you read yourself. What a helper agent reports is a `Lead`, however exact it looks, until you read the file it fetched.
- A Japanese statute: `https://laws.e-gov.go.jp/api/2/laws?law_title=<title>` finds it, and `https://laws.e-gov.go.jp/api/2/law_data/<law number>` returns its text.

## Report

Order every list by the cost of being wrong and by irreversibility. Drop nothing: every point of the plain review stays, and so does a question with no failure path yet. Each point carries the condition under which it does not apply, and each change is the smallest one.
The user's own reporting rules come first: write the opening they prescribe, then the headings below in this order. Translate the headings; keep `Source`, `Lead`, `Proposal`, `open`, and `not checked` as written.

```markdown
## Findings
<The plain review's points and the contradictions with a fetched source or the target's own words.
 Each: the design element, the consequence, the quote and its location when a source backs it, the smallest change.>

## Questions that block the design
<One line each: the object, the decision the answer changes, who or which document answers, and Source, Lead, open, or not checked.>

## Questions that can wait

## Parties and handovers
<The parties, then the handover table with its empty cells.>

## Not checked
<Sources not read and why. The ids of questions judged not applicable, with the reason.>
```

`open` means only a named person or contract can answer. `not checked` means a document could answer and was not read.

When a point may be fatal, ask the user about it before the report. Where no question can be asked, put it in the opening the user's rules prescribe, or first under the findings when they prescribe none. A point may be fatal when it is a legal duty that a source or a `Lead` shows the design may breach, a safety or licensing limit, loss of stock or money at scale, or something that cannot change after go-live.

## Asked what a term means or which standard decides

Answer in four parts: the meaning as the fetched document states it, who defines it and in which context, the neighbouring terms it is confused with, and the decision that depends on it.
Find the document as step 6 does, and follow the rules under Sources. The defining document is enough: when it leaves a value to another order that was not fetched, say so.
When two documents define it differently, show both. When no index row holds the term, say so and search for the document that defines it.
