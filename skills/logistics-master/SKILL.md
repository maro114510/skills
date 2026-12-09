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
2. Name the seller, the owner of the goods, who contracts each warehouse and carrier, who operates each site, and who receives the goods. Record the goods, scale, and where each warehouse and transport leg operates. Establish the jurisdiction relevant to each legal question before choosing a legal source. What the target does not say is `unknown`. If a fact needed to establish jurisdiction is missing, leave applicability `open` and name who can confirm the fact.
3. Fill the handover table for every point where goods, an instruction, money, or responsibility passes between two parties or two states. The empty cells of a row make one question.
4. Read `references/questions.md` and decide its numbered questions one by one: asked about a named object in the target, or not applicable for a stated reason. Never ask a question that names no object. A point the numbered questions do not cover is still raised, without an id.
5. Mark every question as blocking when a wrong answer makes the design unlawful, cannot be undone after go-live, or loses stock or money at scale. Include every blocker in the blocking questions section. If the report opens with a summary, list at most five blockers there, ordered by cost and irreversibility.
6. For each blocking question, use whoever or whatever can settle it.
   - If the target or a supplied document answers it, cite the relevant text. If an agreement or person must supply a missing term or fact, mark it `open` and name the agreement or responsible person and the answer needed.
   - If a public document can answer it, open the index file and search with the row's search words. On the issuer's own site, prefer the listing that identifies the applicable edition and variant. Open that document and quote the line with its location. The allowed moves are one more search with the document's exact title and the links on the issuer's pages that the search found. Once those are spent, mark the question `not checked` if you have not read the applicable text. Record the searches and any fetches tried. A failed or garbled fetch is not retried. Questions that rest on one document share its search and fetch. When no row holds the concept, search for the document that defines it. Never guess a URL or start from a home page. With no search tool, fetch a search engine's result page for the same words, such as Yahoo! JAPAN's.
   - For questions that can wait, the index row is enough to raise the question.
7. Check each blocker before reporting. It must cite the target or an applicable `Source`, be `open` with the agreement or responsible person and answer needed, or be `not checked` with the searches and any fetches tried for the public source. Return to step 6 for any blocker missing this information.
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

- A statement is one of three kinds, and never passes as another. `Source` quotes the applicable text read in this session and gives its location. Confirm the edition, variant, and effective date where they affect the claim. A `Lead` records what to check when the applicable text was not read. A `Proposal` is yours, with the condition under which it is wrong.
- A `Lead` raises a question and never supports a finding. Report it rather than stay silent, and say what to confirm.
- Never state from memory a number, date, threshold, or conclusion about law, standard terms, or accounting. The target's own figures are the target's. Law and accounting end as a question to counsel, the regulator's desk, the accountant, or the provider's contract, with the document to bring.
- Never put the reviewed party's names, figures, or plans into a search query.
- Identify an amendment, summary, older edition, wrong variant, or third-party explainer for what it is. If the search finds only material that does not establish the applicable text, leave the claim `not checked`.
- A PDF the fetch tool returns without text: run `pdftotext -layout` on the file it saved, or download it to a temporary directory first.
- A page that refuses the fetch or returns garbled text: say so, and the row stays a `Lead`.
- Quote only text you read yourself. What a helper agent reports is a `Lead`, however exact it looks, until you read the file it fetched.
- A Japanese statute: `https://laws.e-gov.go.jp/api/2/laws?law_title=<title>` finds it, and `https://laws.e-gov.go.jp/api/2/law_data/<law number>` returns its text.

## Report

Order every list by the cost of being wrong and by irreversibility. Drop nothing: every point of the plain review stays, and so does a question with no failure path yet. Each point carries the condition under which it does not apply, and each change is the smallest one.
The user's own reporting rules come first: write the opening they prescribe, then the headings below in this order. Translate the headings; keep `Source`, `Lead`, `Proposal`, `open`, and `not checked` as written.

```markdown
## Findings
<The plain review's findings and contradictions supported by an applicable Source or the target's own words.
 Each: the design element, the consequence, the quote and its location when a source backs it, the smallest change.>

## Questions that block the design
<One line each with the object, the decision the answer changes, and who or which document answers.
 Cite the target or an applicable Source, or give the status and details from step 7.>

## Questions that can wait

## Parties and handovers
<The parties, sites, transport legs, and relevant jurisdictions, then the handover table with its empty cells.>

## Not checked
<Applicable sources not read and why. The ids of questions judged not applicable, with the reason.>
```

`open` means the answer needs a named agreement or a person identified by name or role. `not checked` means a public document could answer and its applicable text was not read.

When a point may be fatal, ask the user about it before the report. Where no question can be asked, surface it in the opening if the user's rules prescribe one. Put an unresolved point first under the blocking questions and give its evidence status. Put it under Findings only when an applicable `Source` or the target's own words support the contradiction. A point may be fatal when it concerns a possible breach of a legal duty, a safety or licensing limit, loss of stock or money at scale, or something that cannot change after go-live.

## Asked what a term means or which standard decides

Answer in four parts: the meaning as the fetched document states it, who defines it and in which context, the neighbouring terms it is confused with, and the decision that depends on it.
Use the public-source lookup in step 6 and follow the rules under Sources. The defining document is enough: when it leaves a value to another order that was not fetched, say so.
When two documents define it differently, show both. When no index row holds the term, say so and search for the document that defines it.
