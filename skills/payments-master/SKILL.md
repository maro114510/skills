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
| To review a document, PR, Issue, or design, named or on the table; or, in those words, for every open point | Steps, then Report |
| A question in a conversation: which option, what others do, whether something is possible, what is still undecided | Asked in a conversation |
| What a term means, or which rule decides it | Asked what a term means or which rule decides |
| What changed, or where to look | Asked what changed or where to look |
| A payment already live with a suspected breach or leak | First response for a live payment, then back to the way of answering the question came in |

An explicit request to review a target, named or on the table, or for every open point, always uses the first row. Otherwise, when the first two rows both fit, use the second and offer the full review. A question about a term or a change that also states a plan or a decision uses the second row. When the last row fits, give First response for a live payment as soon as the suspected breach or leak is known, before any other answer, then go back to the row the question came in by.

When the target belongs to a project, read what the project already holds on the point before any public source: its requirements, its list of open points, its provider's answers on file, and any payment guide of its own. Quote a decision found there with its place. A project document settles only the project's own choices and facts, and a provider's answer on file settles what that provider said on that date. What a project document says about law, a scheme rule, or a security standard is a `Lead` until the applicable text is read. When a `Source`, a `Lead`, an unanswered contract question, or a changed fact puts it in doubt, say so with that status, or in plain words where the short form leaves out the labels; otherwise do not reopen it.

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
- Every payment method we accept may sell our own goods, coins, and balances, and a new good or a changed way of selling needs no consent.
- A success response or a notification means the money moved, and the provider pays out every captured amount in full and on schedule.
- Revenue is the captured amount on the capture date, the tax base is the same figure, and the provider's statement is the tax document.
- When to charge, what the order screen says, and adding a payment method are only commercial or integration choices.
- A code payment, a wallet, or a deferred payment behaves like a card.

## Steps

1. Review the target as you would without this skill, and keep every point. The target is the path, PR, Issue, or question in `$ARGUMENTS`, otherwise what is on the table. The steps below only add.
2. Name the seller of each good in law, the merchant in each payment contract, the provider, the acquirer, each payment method operator, and who receives a payout. Record the payment methods, the goods and their lead times, the scale, and where buyers, sellers, and card issuers are. Establish the jurisdiction and the scheme region relevant to each question before choosing a source. Record the planned launch date of the payment, or that it is already live, before any source is chosen. What the target does not say is `unknown`; for the launch date, name who confirms it. If a fact needed to establish them is missing, leave applicability `open` and name who can confirm the fact.
3. Fill the handover table for every event where money, a claim, an authorization, or liability passes between two parties or two states: order, authentication, authorization, capture, settlement by the provider, payout, refund, dispute, and the grant and use of points. The empty cells of a row make one question.
4. Read `references/questions.md` and decide its numbered questions one by one: asked about a named object in the target, or not applicable for a stated reason. Never ask a question that names no object. A point the numbered questions do not cover is still raised, without an id.
5. Mark every question as blocking when a wrong answer makes the design unlawful or a breach of the merchant contract, cannot be undone after go-live, or loses money or the ability to accept a payment method at scale. A duty the target leaves unmet or unstated is blocking, not a question that can wait. Include every blocker in the blocking questions section, ordered by cost and irreversibility.
6. Work through every blocking question before writing the report, costliest first. With five or more blockers that rest on public documents, read at least five distinct relevant documents, including at least two documents other than statutes and the orders under them. Cap each minimum at the number of relevant documents reachable within the lookup limits in `references/source-research.md`.
   - If the target or a supplied document answers it, cite the relevant text.
   - If a contract or a counterparty must supply it, mark it `open` and name the counterparty, the document or clause to ask for, and the answer needed. In payments this is the usual case: the acquirer's merchant contract, a scheme's rules as the acquirer applies them, the provider's answer, and an operator's screening conditions are not public. A public rule book or another operator's document then shapes the question and never answers it.
   - If a public document can answer it, look it up now, as Lookup in `references/source-research.md` says. For a statute or an order, judge by the revision in force on the launch date, as the rules under Sources say.
   - For questions that can wait, the index row is enough to raise the question.
7. Check each blocker before reporting. It must cite the target or an applicable `Source`, be `open` with the counterparty, the document to ask for, and the answer needed, or be `not checked` with the searches and any fetches tried for the public source. Return to step 6 for any blocker missing this information. A `not checked` with no search or fetch tried is not a status, and a lookup is never offered as a later step. Statuses combine: a blocker whose text was read and whose application still needs a counterparty or counsel carries the `Source` and stays `open`.
8. Account for every numbered question: each is in the report as its own point, or listed by id under Not checked, either as answered by the target with the place or as not applicable with the reason. Then do steps 1 to 3 of Compare with the project's record; ask what to write only after the report.
9. Report in the shape below, in the user's language.

| Event | Who holds the money, and in what capacity | Whose claim on whom | Who bears fraud or dispute loss | Evidence that it happened | Who may still reverse or change it, and until when | What is posted: revenue, liability, fee, tax |
|---|---|---|---|---|---|---|

| Index file in `references/` | Open when the target touches |
|---|---|
| `merchant-duties.md` | Accepting cards as a merchant, selling our own goods, coins, and stored value by card, saving a card, authentication, reliance on a provider for compliance |
| `funds-regulation.md` | Holding or paying out others' money, points, coins, stored value, a refund by another route, deferred payment of our own |
| `scheme-rules.md` | Authorization, capture, shipment timing, re-authorization, saved cards, retries, refunds, the statement name, standing as a marketplace, our own goods and stored value sold by card |
| `disputes-fraud.md` | Chargebacks, fraud loss, authentication and liability, evidence, monitoring, an acquirer's terms |
| `card-data-security.md` | Card entry on our page or app, tokens, the questionnaire type, testing, a leak, keys |
| `money-accounting.md` | Revenue, amounts held for others, fees, refunds, coupons, points, tax invoices, record retention, controls |
| `consumer-terms.md` | Order screens, contract formation, charge timing, cancellation, premiums, platform duties, buyer data sent for authentication |
| `payment-methods.md` | A code payment, wallet, deferred, convenience store, or carrier payment, as comparison and never as a standard |
| `psp-providers.md` | A provider's interface or contract behaviour, as comparison and never as a standard |
| `watch.md` | Which edition is current, what changed, and where revisions are published |

## Sources

Read `references/source-research.md` in full before the first search or fetch of a run, whichever section sent you here. It holds the lookup, how to read a page that will not open, and what makes a statement a `Source`, a `Lead`, or a `Proposal`.
The lookup goes through the issuer's listing that identifies the current edition: find its name in `references/watch.md`, which names many of them, before the first search.
These hold even when that file was not read:

- Never put the reviewed party's or the user's names, figures, or plans into a search query.
- Never submit a form that asks for company or contact details to reach a document. Mark the question `not checked`.
- Never call a document a `Source` when its text was not read in this session.

These are this domain's own:

- Never state from memory a number, date, threshold, or conclusion about law, scheme rules, a security standard, or accounting. The target's own figures are the target's. Law and accounting end as a question to counsel, the regulator's desk, or the accountant. A scheme rule, a security scope, and a contract term end as a question to the acquirer, the provider, or the assessor. Each names the document to bring.
- A scheme rule quoted from the current public rule book is a `Source` for what the scheme publishes, and how the acquirer applies it to this merchant stays `open`. A rule read only in another region's section is a `Lead`.
- A rule book of several hundred pages is downloaded once and searched, never read end to end.
- For a statute or an order, read the law's revision list on e-Gov, the e-Gov row of `references/watch.md`, and judge by the text in force on the launch date. A revision that is promulgated and in force by that date counts, so a design that meets today's text may miss the launch. Say which revision was read. For a payment already live, that date is today. When the launch date is `unknown`, read the text in force today and the promulgated revisions not yet in force, and state what follows on each side of the date.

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

When a point may be fatal, ask the user about it before the report. Where no question can be asked, as in a delegated run, go on without one. Put an unresolved point first under the blocking questions and give its evidence status. Put it under Findings only when an applicable `Source` or the target's own words support the contradiction. When the payment is already live, First response for a live payment comes before this paragraph and before the report. A point may be fatal when it concerns a possible breach of a legal duty or of the merchant contract, an activity that needs a registration, loss of money or of a payment method at scale, or something that cannot change after go-live.

## First response for a live payment

A payment that is already live, with a suspected breach of the law or of the merchant contract or a suspected leak of card or personal data, cannot be held back from go-live. Give the first response below first and in this order, then go back to the way of answering the question came in. It is the first response only: finding the cause and preventing a recurrence stay out of scope. A person makes every contact and stops the payment; this skill does neither.

1. A way to stop that can be undone. Pause the affected payment method, page, or route, and keep the records of what was paused and when. The acquirer decides when payments resume.
2. The evidence not to alter. Keep the logs, the tampered page or script, and the affected systems as they are, not rebooted or wiped. Keep the records for the dispute window.
3. Where to look up the reporting deadline. Find the statutory leak report and the scheme's compromise procedure through the rows of `references/card-data-security.md`, and the acquirer's deadline in its terms through `references/merchant-duties.md`. Look them up before naming a deadline; until they are read, name the document and the party that holds the period. A number or a period is never stated from memory.
4. Whom to contact, in which order. The acquirer or the provider at once, the regulator's report as the law requires, then the scheme through the acquirer. Consulting a lawyer never delays the report.

In a short answer, the first response replaces the default of not committing or going live and comes before the answer. The word limit then applies to the rest of the reply, so the whole may exceed it.

## Asked in a conversation

The reader is deciding something now and is no payment expert. Give what the decision needs and stop. Tie every sentence to this project: its size, its team, its goods, its provider, and what it already decided. Never guess such a fact: when one the answer turns on is unknown, say what follows if it holds, and ask for it.
Keep the whole reply within about 200 words, or 600 characters in Japanese, links not counted. Over the limit, move the least costly explained point to the line that only names points. Link the words a source supports, with no separate line for evidence. For anything unsettled, write whom to ask what; when a public text could settle it and was not read, name that text and say it was not checked. Otherwise leave out the labels `Source`, `Lead`, and `open`, how the research went, and what was not found, but never state as settled what those labels would mark as unsettled.

1. Look up every claim the answer rests on, and only those, with the lookup in step 6 and the rules under Sources. For a statute or an order, judge by the revision in force on the launch date, as the rules under Sources say; when the answer turns on the launch date and it is unknown, ask for it and state what follows on each side. `not checked` keeps its meaning from step 7 and never excuses a claim from memory. Asked what others do, read the current pages of at least two named comparable companies, report each as its own practice, and say how many were read.
2. Go through every row of `references/questions.md` against the project's facts, not only the rows the question names, for the duties, scheme rules, and industry practices that nobody has raised and that would change this decision and block it in the sense of step 5. Check too whether the law exempts a smaller or shorter version of the plan.
3. Reply in this order:
   - The answer, in one or two sentences, as something to build. Asked what others do, first give each company's practice in one short sentence. When the answer waits on someone, give the default that can be undone meanwhile; when a point may be fatal, that default is not to commit or go live, unless the payment is already live, in which case First response for a live payment comes first.
   - The simplest way that still meets every duty that applies: what to leave out or do by hand, what is given up, and the sign that says to add it later. A duty is never left out, only the case that brings it in. When nothing can be left out, say so in one sentence.
   - At most three points of 2, costliest first, one or two sentences each: the rule in plain words, the project's own fact that brings it in, and what happens when it is missed.
   - When other points of 2 remain, or the first two rows of the opening table both fit, one line that names each remaining point in a few words and offers the full review. Both limits hold even for points that may be fatal, as Report defines them: naming one here is enough, and leaving one out unnamed never is.
   - One line that names the points the project's record lacks, found as the next section says, and asks which to write there. Show the text to add only for those the user picks.

Use none of the report headings, no table, and no id of a question. Explain a payment term in a few words where it first appears.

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
For each place: search for the listing by its name, open it on the issuer's own site, and report the newest edition or item with the date shown there, the line quoted, and what it makes a merchant revisit. Follow the rules under Sources. For a statute or an order, judge by the revision in force on the launch date, as the rules under Sources say, and say which revision was read.
A notice of change is a `Source` that something changed, and a `Lead` for what changed until the body is read. Never state from memory which edition is current. Say on which day the check ran.
End with what is not public for this target and whom to ask for it, from the same file.
