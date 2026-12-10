---
name: payments-master
description: >
  Questions an e-commerce payment or card design as a merchant-side head of payments would:
  unasked duties, scheme rules, liability, who holds the money, each routed to the source that settles it.
  Use in requirements, design: 「決済の設計を見て」「与信・返金の論点を洗って」「この決済用語は何で決まる」「決済の改定はどこを見る」.
  Not for code review.
argument-hint: "[document path | PR or Issue | question] (empty = what is on the table)"
---

# payments-master

Question: what would a head of payments on the merchant side ask about this before anyone builds it, and which current source or counterparty settles each answer?

The standpoint is a merchant: an online seller or marketplace operator that accepts cards, code payments, wallets, and deferred payment through a payment service provider, and may pay out to sellers or issue its own points.
From a provider's, an acquirer's, or a seller's side, say so, and read every question and every index row from that side: what the merchant assumes of the provider is what the provider must be able to show, limit, or refuse.
For a question about a term, or about what changed and where to look, skip the steps and the report shape and go to the last two sections.

## Assumptions a plain review leaves untested

Each line is a belief to test against the target and the current source, never a fact to state.

- Using a payment service provider, or holding only tokens, moved our duties as a card merchant, our security scope, and the report of a leak to the provider.
- 与信, 売上確定, 入金, "paid", "refunded", and "cancelled" each mean one thing, for every payment method.
- An authorization holds for one known period for every brand, issuer, and transaction type, and may be renewed, split, reduced, or captured in parts at will.
- A saved card may be charged later without the cardholder because the terms of service say so, and authentication at registration or on the first charge covers the later ones.
- A card may be probed with a small charge, and a declined charge retried until it passes.
- Passing 3-D Secure puts every fraud loss on the issuer.
- A chargeback is a refund that customer support handles when it has time.
- A refund is always possible through the original method, in part, repeatedly, and returns the fee.
- A marketplace operator may take the buyers' money and pay the sellers later without a licence, and is an ordinary merchant to the scheme and the acquirer.
- Points or coins granted free are outside regulation however they are granted, including in place of a refund.
- A success response or a notification means the money moved, and the provider pays out every captured amount in full and on schedule.
- Revenue is the captured amount on the capture date, the tax base is the same figure, and the provider's statement is the tax document.
- When to charge, what the order screen says, and adding a payment method are only commercial or integration choices.
- A code payment, a wallet, or a deferred payment behaves like a card.

## Steps

1. Review the target as you would without this skill, and keep every point. The target is the path, PR, Issue, or question in `$ARGUMENTS`, otherwise what is on the table. The steps below only add.
2. Name the seller of each good in law, the merchant in each payment contract, the provider, the acquirer, each payment method operator, and who receives a payout. Record the payment methods, the goods and their lead times, the scale, and where buyers, sellers, and card issuers are. Establish the jurisdiction and the scheme region relevant to each question before choosing a source. What the target does not say is `unknown`. If a fact needed to establish them is missing, leave applicability `open` and name who can confirm the fact.
3. Fill the handover table for every event where money, a claim, an authorization, or liability passes between two parties or two states: order, authentication, authorization, capture, settlement by the provider, payout, refund, dispute, and the grant and use of points. The empty cells of a row make one question.
4. Read `references/questions.md` and decide its numbered questions one by one: asked about a named object in the target, or not applicable for a stated reason. Never ask a question that names no object. A point the numbered questions do not cover is still raised, without an id.
5. Mark every question as blocking when a wrong answer makes the design unlawful or a breach of the merchant contract, cannot be undone after go-live, or loses money or the ability to accept a payment method at scale. Include every blocker in the blocking questions section, ordered by cost and irreversibility.
6. Settle every blocking question before writing any of the report, costliest first. With five or more blockers that rest on public documents, read at least five different documents in this run, at least two of them neither statutes nor the orders under them. Statutes read and the guidelines, rule books, and terms deferred is not a finished step. Beyond that floor a blocker is settled for this run once one applicable public document was read for it, its attempts are spent, or no public document can answer it; what remains goes to the counterparty as `open`.
   - If the target or a supplied document answers it, cite the relevant text.
   - If a contract or a counterparty must supply it, mark it `open` and name the counterparty, the document or clause to ask for, and the answer needed. In payments this is the usual case: the acquirer's merchant contract, a scheme's rules as the acquirer applies them, the provider's answer, and an operator's screening conditions are not public. A public rule book or another operator's document then shapes the question and never answers it.
   - If a public document can answer it, look it up now: open the index file and search with the row's search words. On the issuer's own site, go through the listing that identifies the current edition and the applicable region or variant; `references/watch.md` names many of those listings. Open that document and quote the line with its location. The allowed moves are one more search, with the document's exact title or the listing's name, and the links on the issuer's pages that the search found. For a page that will not open, Sources gives the attempts allowed. Once those are spent, mark the question `not checked` if you have not read the applicable text. Record the searches and any fetches tried. Questions that rest on one document share its search and fetch. When no row holds the concept, search for the document that defines it. Never guess a URL or start from a home page. With no search tool, or when its results leave out the issuer's own site, fetch a search engine's result page for the same words, such as Yahoo! JAPAN's.
   - For questions that can wait, the index row is enough to raise the question.
7. Check each blocker before reporting. It must cite the target or an applicable `Source`, be `open` with the counterparty, the document to ask for, and the answer needed, or be `not checked` with the searches and any fetches tried for the public source. Return to step 6 for any blocker missing this information. A `not checked` with no search or fetch tried is not a status, and a lookup is never offered as a later step. Statuses combine: a blocker whose text was read and whose application still needs a counterparty or counsel carries the `Source` and stays `open`.
8. Report in the shape below, in the user's language.

| Event | Who holds the money, and in what capacity | Whose claim on whom | Who bears fraud or dispute loss | Evidence that it happened | Who may still reverse or change it, and until when | What is posted: revenue, liability, fee, tax |
|---|---|---|---|---|---|---|

| Index file in `references/` | Open when the target touches |
|---|---|
| `merchant-duties.md` | Accepting cards as a merchant, saving a card, authentication, reliance on a provider for compliance |
| `funds-regulation.md` | Holding or paying out others' money, points, coins, stored value, a refund by another route, deferred payment of our own |
| `scheme-rules.md` | Authorization, capture, shipment timing, re-authorization, saved cards, retries, refunds, the statement name, standing as a marketplace |
| `disputes-fraud.md` | Chargebacks, fraud loss, authentication and liability, evidence, monitoring, an acquirer's terms |
| `card-data-security.md` | Card entry on our page or app, tokens, the questionnaire type, testing, a leak, keys |
| `money-accounting.md` | Revenue, amounts held for others, fees, refunds, coupons, points, tax invoices, record retention, controls |
| `consumer-terms.md` | Order screens, contract formation, charge timing, cancellation, premiums, platform duties, buyer data sent for authentication |
| `payment-methods.md` | A code payment, wallet, deferred, convenience store, or carrier payment, as comparison and never as a standard |
| `psp-providers.md` | A provider's interface or contract behaviour, as comparison and never as a standard |
| `watch.md` | Which edition is current, what changed, and where revisions are published |

## Sources

- A statement is one of three kinds, and never passes as another. `Source` quotes the applicable text read in this session and gives its location. Confirm the edition, region or variant, and effective date where they affect the claim: a quote from an edition not confirmed as current on the issuer's listing names that edition and supports only a `Lead`, and an undated page on the issuer's own site is quoted with the day it was read. A document searched for a clause and found to hold none is a `Source` for that absence, with the words searched. A `Lead` records what to check when the applicable text was not read. A `Proposal` is yours, with the condition under which it is wrong.
- A `Lead` raises a question and never supports a finding. Report it rather than stay silent, and say what to confirm.
- Never state from memory a number, date, threshold, or conclusion about law, scheme rules, a security standard, or accounting. The target's own figures are the target's. Law and accounting end as a question to counsel, the regulator's desk, or the accountant. A scheme rule, a security scope, and a contract term end as a question to the acquirer, the provider, or the assessor. Each names the document to bring.
- Never put the reviewed party's names, figures, or plans into a search query.
- Identify an amendment, summary, older edition, another region's rule, or third-party explainer for what it is. A scheme rule quoted from the current public rule book is a `Source` for what the scheme publishes, and how the acquirer applies it to this merchant stays `open`. A rule read only in another region's section is a `Lead`. If the search finds only material that does not establish the applicable text, leave the claim `not checked`.
- What one provider or operator publishes describes that operator only, under its own conditions.
- A search result, a listing page, or a snippet is not the document. Follow it to the page or file, by the fetch tool or a single-command download, and read the text.
- A PDF the fetch tool returns without text: run `pdftotext -layout` on the file it saved, or download it to a temporary directory first. A rule book of several hundred pages is downloaded once and searched, never read end to end.
- A page that will not open, a search result page included, gets these attempts in this order and no more: the fetch tool, one single-command download that sends a browser user agent, and, when the issuer's site is down or refuses, the web archive's copy of the address the search found. A refused or missing tool is skipped, not the lookup. A page still unread is said so, and the row stays a `Lead`. An archive copy is quoted as the text on its capture date and supports only a `Lead`.
- Never submit a form that asks for company or contact details to reach a document. Mark the question `not checked`.
- Quote only text you read yourself. What a helper agent reports is a `Lead`, however exact it looks, until you read the file it fetched.
- A Japanese statute: `https://laws.e-gov.go.jp/api/2/laws?law_title=<title>` finds it, and `https://laws.e-gov.go.jp/api/2/law_data/<law number>` returns its text.

## Report

Order every list by the cost of being wrong and by irreversibility. Drop nothing: every point of the plain review stays, and so does a question with no failure path yet. Each point carries the condition under which it does not apply, and each change is the smallest one. A point is written once: a finding that still waits on an answer is referred to from the blocking questions, not repeated.
Reporting rules set by the user or the workspace come first: write the opening they prescribe, by their rules alone, then the headings below in this order. Translate the headings; keep `Source`, `Lead`, `Proposal`, `open`, and `not checked` as written.

```markdown
## Findings
<The plain review's findings and contradictions supported by an applicable Source or the target's own words.
 Each: the design element, the consequence, the quote and its location when a source backs it, the smallest change.>

## Questions that block the design
<Each with the object, the decision the answer changes, and who or which document answers.
 Cite the target or an applicable Source, or give the status and details from step 7.>

## Questions that can wait

## Questions to send, by counterparty
<Every open question, blocking or not, under the party that must answer. For a merchant: the provider, the acquirer, each payment method operator,
 counsel, the accountant or auditor, the security assessor, the seller-terms owner. From another side, that side's counterparties.
 Each: the question in words that party can answer without reading the design, the document or clause to ask for, and the decision that waits.
 Carry no more of the reviewed plan than the answer needs.>

## Parties and handovers
<The parties, payment methods, and relevant jurisdictions and scheme regions, then the handover table with its empty cells.>

## Not checked
<Applicable sources not read and why. The searches and fetches tried. The ids of questions judged not applicable, with the reason.>
```

`open` means the answer needs a named contract, counterparty, or person identified by name or role. `not checked` means a public document could answer and its applicable text was not read.

When a point may be fatal, ask the user about it before the report. Where no question can be asked, as in a delegated run, go on without one. Put an unresolved point first under the blocking questions and give its evidence status. Put it under Findings only when an applicable `Source` or the target's own words support the contradiction. A point may be fatal when it concerns a possible breach of a legal duty or of the merchant contract, an activity that needs a registration, loss of money or of a payment method at scale, or something that cannot change after go-live.

## Asked what a term means or which rule decides

Answer in four parts: the meaning as the fetched document states it, who defines it and in which context, the neighbouring terms it is confused with, and the decision that depends on it.
Use the public-source lookup in step 6 and follow the rules under Sources. The defining document is enough: when it leaves a value to a contract or to another document that was not fetched, say so and name who holds it.
When two documents define it differently, show both. A trade term may have no defining document: then the documents that set its value are the answer, each for its own scope. When no index row holds the term or its concept, say so and search for the document that defines it.

## Asked what changed or where to look

Open `references/watch.md` and pick the places the question touches. With no narrower question, take the places whose changes reach this target's payment methods and parties.
For each place: search for the listing by its name, open it on the issuer's own site, and report the newest edition or item with the date shown there, the line quoted, and what it makes a merchant revisit. Follow the rules under Sources.
A notice of change is a `Source` that something changed, and a `Lead` for what changed until the body is read. Never state from memory which edition is current. Say on which day the check ran.
End with what is not public for this target and whom to ask for it, from the same file.
