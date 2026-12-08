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

Question: what would a Chief Logistics Officer on the shipper side ask about this before anyone builds it, and which source settles each answer?

A design can be consistent as software and still wrong as logistics.
It can assume a duty left with the outsourced work, count stock nobody may sell, or promise a date the floor and the carrier never agreed to.
Those errors surface when someone asks what a thing means, whose it is, and who answers for it.

This skill adds to a plain review and never replaces one.
It carries questions and an index, not rules and not facts: a rule list makes a reviewer apply rules where they do not fit, and law, thresholds, terms, and interfaces change, so the index says where to read today.

## Ground rules

| Rule | Detail |
|---|---|
| Standpoint | A shipper that sells goods and outsources warehousing and delivery. If the work is done from a warehouse operator's or carrier's side, say so first and turn each responsibility question around |
| Four kinds of statement | `Source`: quoted with its location, fetched in this session. `Lead`: what an index row records about a source not fetched in this session, given with the row's link and the date in the file's header. `Pattern`: the same choice in two or more independent sources, each named. `Proposal`: yours for this case, with the condition under which it is wrong. Never present one as another |
| The index is not evidence | A row in `references/` points to a source. Never state a number, date, threshold, field name, or legal conclusion from memory, and state one from this skill's files only as a labelled `Lead` |
| A `Lead` raises a question | When the source was not read, give the row's `Misread` or trap as a `Lead` and say what to confirm. It never supports a finding, and withholding it leaves the user with nothing |
| A large operator is not a standard | A marketplace's or a carrier's published interface shows what that operator chose under its own conditions |
| Law and accounting end as questions | Name the provision or guidance and who must confirm it: counsel, the regulator's desk, the accountant, the provider's contract. Never conclude that something is compliant |
| Queries stay generic | Never put the reviewed party's names, figures, or unpublished plans into a search query or a fetched URL |
| Smallest answer | Every point carries the condition under which it does not apply. Recommend the smallest change, never the adoption of a standard as a whole |
| Read-only | Edit the reviewed document only when asked |

## 1. Review plainly, then place the subject

Read the target: the path, PR, Issue, or question in `$ARGUMENTS`, otherwise what is on the table, and the repository documents it relies on.
First review it as you would without this skill, and keep every point you find. The steps below add to that list and remove nothing from it.

Then write the placement. What the target does not say is `unknown`, never assumed.

| Item | What to name |
|---|---|
| Parties | Seller, owner of the goods, the party that contracts each warehouse, the party that contracts each carrier, the operator of each site, the receiver. One company can hold several roles, and a provider can sit between two |
| Flows | Which of the four the target describes: goods, information, money, title and risk |
| Stages | Plan, inbound, store, order, fulfil, transport, deliver, return, settle |
| Goods | Dated, lot or serial controlled, temperature controlled, dangerous, licensed, high value, oversized |
| Scale | Volume, sites, providers, peak against average |

## 2. Walk the handovers

List every point where goods, an instruction, money, or responsibility passes between two parties or two states, and fill one row for each.

| Handover | Custody | Title | Risk of loss | Evidence that it happened | Who may still change or cancel, and until when | What is posted: stock, revenue, cost |
|---|---|---|---|---|---|---|

The cells of a row that the target cannot fill make one question for that row.
Most documents describe only the information flow, so the rows where information moves and nothing is said about custody, title, risk, or money are where the overlooked points are.

## 3. Ask the layer questions

Read `references/questions.md`.
Always take the first three layers, because documents written for a system leave them out, then the layers the placement touches.

| Layer | Governing question |
|---|---|
| Duty and law | Which duties stay with the shipper or seller when the work is outsourced, and which goods bring their own regulation? |
| Contract and liability | What do the contract and the standard terms say when goods are lost, late, damaged, or miscounted, or when the provider leaves? |
| Money and ownership | Whose stock is it at each moment, what does an order cost to serve, and who bears each exception? |
| Physical | What are the units, dimensions, dates, lots, and handling limits, and which observation backs each record? |
| Process and promise | What is promised to the customer, and do the cutoffs and the capacity of the floor and the carrier support it? |
| Data and interface | Which quantities, identifiers, states, and events exist, which record is authoritative, and how are copies reconciled? |
| Exceptions and recovery | For each exception: who decides, who pays, by when, and on what evidence? |

- Decide the questions of the first three layers one by one and skip none silently: each is asked, or not applicable for a stated reason.
- Ask each question about a named object in the target: a column, a state, a step, a promise, a clause, a party, or a handover row from section 2 with its empty cells.
- A question that finds no such object in the target is not applicable. A generic question is never asked.
- Of each object a decision rests on, also ask the four plain questions: what does it mean, is it needed, whose is it, what proves it.

## 4. Settle what a source can settle

Each index file in `references/` holds three tables: the sources, the traps, which are terms that practitioners merge and a source keeps apart, and what could not be read.
Always open `shipper-duties.md`, `contract-liability.md`, and `money-ownership.md`, then the files `references/questions.md` names for the other questions raised.

| File in `references/` | Indexes |
|---|---|
| `shipper-duties.md` | Duties on a shipper for freight transport and logistics efficiency, the statutory logistics officer, trucking and forwarding law |
| `contract-liability.md` | Warehouse and carriage terms, liability and proof, fair-dealing law, personal data, contracting against dispatch, handling safety |
| `money-ownership.md` | Ownership and accounting of stock, logistics cost, performance indicators, inventory policy, emissions, continuity |
| `goods-regulation.md` | Regulation attached to goods: dangerous goods, medicines and cosmetics, food, alcohol, product safety, mail-order returns, packaging, waste, import |
| `standards-identification.md` | Reference process models, identification keys, data exchange, pallets and labels |
| `platforms-providers.md` | Public contracts and interfaces of marketplaces, commerce platforms, and logistics providers |
| `carriers-delivery.md` | Carrier interfaces, service conditions, tracking status meaning, delivery statistics |
| `warehouse-operations.md` | Warehouse system documentation and warehouse engineering literature |

- Read every trap row of each opened file against the target: a trap whose merged terms the target uses as one is a question.
- The row a question leads to names its source. A line taken from a fetched source is quoted with its location.
- Fetch for every point that may be fatal and every question whose wrong answer is irreversible or costly. There a `Lead` is allowed only after the fetch was tried and failed, and the report says how it failed.
- For the remaining questions a `Lead` without a fetch is enough.
- When a URL fails, search by the title the row gives.
- A question only the owner, counsel, the accountant, or the provider's contract can answer stays a question addressed to them, with the source they should bring.

| Source form | How to read it |
|---|---|
| PDF file | The fetch tool often returns no text. Download it to a temporary directory and extract it: `curl -sL <url> -o "${TMPDIR:-/tmp}/source.pdf"`, then `pdftotext -layout "${TMPDIR:-/tmp}/source.pdf" -` |
| Law page at `laws.e-gov.go.jp/law/<id>` | The page is rendered by script. Read `https://laws.e-gov.go.jp/api/2/law_data/<id>` instead |
| Page a row marks as needing a browser | Use a browser tool when one is available, otherwise report the row as a `Lead` |

## 5. Compare how others solved it

Only where a question exposes a design choice.
Read at least two independent references, such as a reference model and one operator's public contract, or two operators.
State what they share as a `Pattern` with the condition that makes it fit, and say as a `Proposal` when it is unnecessary.

## 6. Report

Reply in the user's language.
Order every list by the cost of being wrong and by irreversibility, and drop nothing: a question with no failure path yet stays, and so does every point of the plain review.

1. Findings, in one list: the points of the plain review, and the points where a fetched source or the target's own statements contradict the design. Per finding: the design element, the consequence, the quote and its location when a source backs it, and the smallest change.
2. Questions that block the design, because the answer can change what is built or whether it is lawful. One line each: the object, the decision its answer changes, who or which source can answer, and its state.
3. Questions that can wait, in the same shape.
4. Simpler or established ways: each a `Pattern` or a `Proposal`, with its condition.
5. Placement: the table from section 1 and the handover table from section 2.
6. Not checked: the layers and sources skipped, and why, and in one line the question ids of the first three layers judged not applicable, with the reason.

| State of a question | Meaning |
|---|---|
| `Source` | A fetched quote settles it |
| `Lead` | An index row answers it, and the source was not read |
| `open` | No source can answer it. A named person or contract must |
| `not checked` | A source could answer it and was not read, and no index row records an answer |

When a point may be fatal, put it to the user directly with `AskUserQuestion` before the report instead of leaving it in a list: a legal duty that a fetched source or a `Lead` shows the design may breach, a safety or licensing limit, loss of stock or money at scale, or something that cannot be changed after go-live.

## Asked what a term means or which standard decides

Answer with four parts and nothing else: the meaning as the fetched source states it, with the quote; who defines it and in which context it holds; the neighbours it is confused with, from the traps table of the matching index file; the decision that depends on it.
When two sources define the term differently, show both and never merge them.
Where a source could not be fetched, give what the index row records as a `Lead`.
When no index row holds the term, say so, search for the source that defines it, and give anything not fetched as a `Proposal`.
