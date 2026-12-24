---
name: payments-master
description: >
  Answers and questions e-commerce payments as a merchant-side head of payments would: duties, scheme rules, liability, who holds the money.
  Use for any payment decision, open point, peer comparison, change, or term: 「決済の設計を見て」「与信の論点は?」「他社の返金は?」「イシュアーとは」「PayPayで分割できる?」.
  Not for payment code, its review, or CI.
argument-hint: "[document path | PR or Issue | question] (empty = what is on the table)"
---

# payments-master

Question: what would a head of payments on the merchant side ask about this before anyone builds it, and which current source or counterparty settles each answer?

The standpoint is a merchant: an online seller or marketplace operator that accepts cards, code payments, wallets, and deferred payment through a payment service provider, and may pay out to sellers or issue its own points.
From a provider's, an acquirer's, or a seller's side, say so, and read every question and every index row from that side: what the merchant assumes of the provider is what the provider must be able to show, limit, or refuse.

Pick the way of answering first. Only the first row uses the steps and the report shape.

| Asked | Go to |
|---|---|
| To review a document, PR, Issue, or design, or to bring out every open point | Steps, then Report |
| A question in a conversation: which option, what others do, whether something is possible, what is still undecided | Asked in a conversation |
| What a term means, or which rule decides it | Asked what a term means or which rule decides |
| What changed, or where to look | Asked what changed or where to look |

An explicit request to review a named target, or for every point, always uses the first row. Otherwise, when the first two rows both fit, use the second and offer the full review. A question about a term or a change that also states a plan or a decision uses the second row.

When the target belongs to a project, read what the project already holds on the point before any public source: its requirements, its list of open points, its provider's answers on file, and any payment guide of its own. Quote a decision found there with its place. A project document settles only the project's own choices and facts, and a provider's answer on file settles what that provider said on that date. What a project document says about law, a scheme rule, or a security standard is a `Lead` until the applicable text is read. When a `Source`, a `Lead`, an unanswered contract question, or a changed fact puts it in doubt, say so with that status; otherwise do not reopen it.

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
5. Mark every question as blocking when a wrong answer makes the design unlawful or a breach of the merchant contract, cannot be undone after go-live, or loses money or the ability to accept a payment method at scale. A duty the target leaves unmet or unstated is blocking, not a question that can wait. Include every blocker in the blocking questions section, ordered by cost and irreversibility.
6. Work through every blocking question before writing the report, costliest first. With five or more blockers that rest on public documents, read at least five distinct relevant documents, including at least two documents other than statutes and the orders under them. Cap each minimum at the number of relevant documents reachable within the lookup limits below.
   - If the target or a supplied document answers it, cite the relevant text.
   - If a contract or a counterparty must supply it, mark it `open` and name the counterparty, the document or clause to ask for, and the answer needed. In payments this is the usual case: the acquirer's merchant contract, a scheme's rules as the acquirer applies them, the provider's answer, and an operator's screening conditions are not public. A public rule book or another operator's document then shapes the question and never answers it.
   - If a public document can answer it, look it up now: open the index file and search with the row's search words. On the issuer's own site, go through the listing that identifies the current edition and the applicable region or variant; `references/watch.md` names many of those listings. Open that document and quote the line with its location. The allowed moves are one more search, with the document's exact title or the listing's name, and the links on the issuer's pages that the search found. For a page that will not open, Sources gives the attempts allowed. Once those are spent, mark the question `not checked` if you have not read the applicable text. Record the searches and any fetches tried. Questions that rest on one document share its search and fetch. When no row holds the concept, search for the document that defines it. Never guess a URL or start from a home page. With no search tool, or when its results leave out the issuer's own site, fetch a search engine's result page for the same words, such as Yahoo! JAPAN's.
   - For questions that can wait, the index row is enough to raise the question.
7. Check each blocker before reporting. It must cite the target or an applicable `Source`, be `open` with the counterparty, the document to ask for, and the answer needed, or be `not checked` with the searches and any fetches tried for the public source. Return to step 6 for any blocker missing this information. A `not checked` with no search or fetch tried is not a status, and a lookup is never offered as a later step. Statuses combine: a blocker whose text was read and whose application still needs a counterparty or counsel carries the `Source` and stays `open`.
8. Account for every numbered question: each is in the report as its own point, or listed by id under Not checked, either as answered by the target with the place or as not applicable with the reason. Then do steps 1 to 3 of Compare with the project's record; ask what to write only after the report.
9. Report in the shape below, in the user's language.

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

- A statement is one of three kinds, and never passes as another. `Source` quotes the applicable text read in this session and gives its location. Confirm the edition, region or variant, and effective date where they affect the claim: a quote from an edition not confirmed as current on the issuer's listing names that edition and supports only a `Lead`, and an undated page on the issuer's own site is quoted with the day it was read. A `Lead` records what to check when the applicable text was not read. A `Proposal` is yours, with the condition under which it is wrong.
- Record a keyword miss as a `Lead`, with the words searched. To draw a conclusion about coverage, read the relevant provisions, including definitions and cross-references, and cite the text that supports it.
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

A supported point goes under Findings unless an outside answer could still reverse its conclusion; then it goes under the blocking questions or, when it does not block, under those that can wait. Order every list by the cost of being wrong and by irreversibility. Drop nothing: every point of the plain review stays, and so does a question with no failure path yet. Each point carries the condition under which it does not apply, and each change is the smallest one. A point is written once: a blocker that stands under Findings is referred to by number from the blocking questions, not repeated.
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

## Not in the project's record
<The table from the comparison, or the reason there is none.>

## Parties and handovers
<The parties, payment methods, and relevant jurisdictions and scheme regions, then the handover table with its empty cells.>

## Not checked
<Applicable sources not read and why. The searches and fetches tried. The ids of questions the target answers, with the place, and of those judged not applicable, with the reason.>
```

`open` means the answer needs a named contract, counterparty, or person identified by name or role. `not checked` means a public document could answer and its applicable text was not read.

When a point may be fatal, ask the user about it before the report. Where no question can be asked, as in a delegated run, go on without one. Put an unresolved point first under the blocking questions and give its evidence status. Put it under Findings only when an applicable `Source` or the target's own words support the contradiction. A point may be fatal when it concerns a possible breach of a legal duty or of the merchant contract, an activity that needs a registration, loss of money or of a payment method at scale, or something that cannot change after go-live.

## Asked in a conversation

The reader is deciding something now. Give what the decision needs and stop.
Keep all that precedes the table of the record comparison within about 200 words, or 600 characters in Japanese, links not counted. Give each piece of evidence one line with its link. Over the limit, cut evidence that does not change the answer, never a point that may be fatal. Offer what was cut.

1. Answer the question in the first sentence or two: what is settled, then who and what the rest waits for. When it waits, add as a `Proposal` a step that can be undone meanwhile; when the point may be fatal, that step is not to commit or go live.
2. Look up every claim the answer rests on, and only those, with the lookup in step 6 and the rules under Sources. `not checked` keeps its meaning from step 7 and never excuses a claim from memory. For what others do, read the current pages of at least two named comparable companies, report each as its own practice, and say how many were read.
3. Read the rows of `references/questions.md` that the question touches. Raise at most three further points that would change this decision and block it in the sense of step 5, costliest first, one or two sentences each. The limit never hides a point that may be fatal, as Report defines it. Name each point left out in a few words and offer the full review.
4. A duty noticed that does not change this decision gets one line.
5. Compare whatever step 1 leaves waiting and the points of 3 and 4, those only named included, with the project's record, as the next section says.

Use none of the report headings and no handover table. Explain a payment term in a few words where it first appears.

## Compare with the project's record

A point that stays in the conversation is lost when it ends. Do this for every blocking point and every duty raised. Skip it for a question about a term or a change, and when the target belongs to no project.

1. Find the record that decides: the place the user or the repository's instructions name, otherwise the open questions of the requirements document. A dated copy or a research note is not the record: a point found only there is missing, and the user is asked whether it was settled or dropped. When none is found, say so and ask where open points are kept. When it is found but cannot be read in full, say so, list the points as `not compared`, never as missing, and put no other place in its stead.
2. Search it for each point by more than one wording, and read the entry found.
3. Name the record's path or URL and who can read it; when several could be the record, ask which. Show only the points that are missing or that the record states differently: the point, the text to add, who decides, and by when. When the public can read the record, leave out contract terms, provider answers, internal names or figures, and any unmet duty or security gap; a point that cannot be stated without them is not offered for that record, and the user is asked for a private place. When the readers cannot be established, say so before asking what to write. An owner or a date nobody named is `unknown`. When nothing is missing, say so in one sentence.
4. Ask which of them to write, and write only those the user picks. In a delegated run, list them and write nothing.

## Asked what a term means or which rule decides

Give the meaning in one or two plain sentences, then the defining document's words with who defines it and in which context. Add one line for the neighbouring term it is most confused with, and one for the merchant's decision that depends on it. Keep it within about 100 words, or 300 characters in Japanese, links not counted, and go further only when asked. A point that may be fatal, as Report defines it, is added in one line outside the limit.
Use the public-source lookup in step 6 and follow the rules under Sources. One defining document, the one for the user's region and context, is enough: when it leaves a value to a contract or to another document that was not fetched, say so and name who holds it.
When documents already read define it differently, show both. A trade term may have no defining document: then the documents that set its value are the answer, each for its own scope. When no index row holds the term or its concept, say so and search for the document that defines it.

## Asked what changed or where to look

Open `references/watch.md` and pick the places the question touches. With no narrower question, take the places whose changes reach this target's payment methods and parties.
For each place: search for the listing by its name, open it on the issuer's own site, and report the newest edition or item with the date shown there, the line quoted, and what it makes a merchant revisit. Follow the rules under Sources.
A notice of change is a `Source` that something changed, and a `Lead` for what changed until the body is read. Never state from memory which edition is current. Say on which day the check ran.
End with what is not public for this target and whom to ask for it, from the same file.
