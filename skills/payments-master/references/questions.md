# Questions

Decide each numbered question one by one: ask it about a named object in the target, or mark it not applicable with the reason.
These three layers are the ones a document written for a system leaves out.
The last column names the index file in this directory that leads to the answer.

## Duty and law

| # | Question | Decision it changes | Index |
|---|---|---|---|
| D1 | For each good in a cart, who is the seller in law, and who is the merchant in each payment contract: the operator, the seller, or both? | Which duties, screens, invoices, and registrations attach to which company | `consumer-terms.md`, `merchant-duties.md` |
| D2 | When money for a seller's goods reaches us: on what authority do we receive it, when is the buyer's debt extinguished, how long do we hold it, and may we withhold or offset it? | Whether the flow is collection for the seller or a funds transfer that needs a registration | `funds-regulation.md` |
| D3 | For each point, coin, coupon, or balance: is anything given in exchange for it, a refund claim included, can it be bought or exchanged, on whose sales can it be used, and when does it expire? | Whether it is a prepaid payment instrument, with its notification, deposit, and refund rules | `funds-regulation.md` |
| D4 | Does any flow let a buyer pay later than the statutory period, or have us advance money to buyers or sellers? | Whether a credit or lending registration applies | `funds-regulation.md`, `merchant-duties.md` |
| D5 | Where is the card number entered, who delivers that page or app screen, and does our page, app, or server store, process, or pass the number? | The security standard's scope, the questionnaire type, and what must be tested | `card-data-security.md`, `merchant-duties.md` |
| D6 | Which charges are authenticated, which are exempt or cannot be, and does that match what the security guideline and the acquirer require? | Whether the merchant's fraud prevention duty and the acquirer's condition are met | `merchant-duties.md`, `disputes-fraud.md` |
| D7 | What did the cardholder agree to when the card was saved: which later charges, of what amount, when, and where is that agreement shown and kept? | Whether a charge without the cardholder present is permitted at all | `scheme-rules.md`, `consumer-terms.md` |
| D8 | What does the screen before the order show about the amount, the payment timing and method, cancellation, and returns, for each method including a one-tap wallet? | Whether the order screen meets the mail-order display duty | `consumer-terms.md` |
| D9 | When is the buyer charged relative to the contract and to shipment, for each method and for pre-orders, and what does taking payment before shipment or long after the contract trigger? | Whether a notice duty, a scheme rule, an operator's restriction, or another credit category applies | `consumer-terms.md`, `scheme-rules.md`, `payment-methods.md`, `merchant-duties.md` |
| D10 | When does the contract form, and what may we cancel, change, or charge after that under the terms shown? | Whether a cancellation by the operator or a later charge stands | `consumer-terms.md` |
| D11 | Do the acquirer, each scheme, and each payment method operator know and accept that third-party sellers' goods are sold under our merchant contract, and what screening and monitoring of sellers do they require? | Whether the merchant contract covers the marketplace at all | `scheme-rules.md`, `merchant-duties.md`, `payment-methods.md` |
| D12 | Which buyer data goes to the provider, the issuer, and a wallet operator, on what legal basis, and what may be kept of the data a wallet returns? | Notice, consent, and supervision duties | `consumer-terms.md`, `card-data-security.md` |
| D13 | If card or account data leaks from us or from the provider: who reports to whom, by when, and who investigates? | What must be agreed and rehearsed before go-live | `card-data-security.md`, `merchant-duties.md` |
| D14 | Are points, discounts, campaign wording, fees per payment method, and a fee or a higher price for card payers within the premium and display rules and the rules on charging a cardholder more? | Whether a campaign or a fee needs redesign, and whether card payers may be charged more at all | `consumer-terms.md`, `scheme-rules.md`, `disputes-fraud.md` |
| D15 | Are buyers, sellers, or card issuers outside Japan, and in which currency is each charged and settled? | Which law and which regional scheme rules apply | `scheme-rules.md`, `funds-regulation.md` |
| D16 | Who may commit the company to a payment method, a provider, and an accepted level of fraud, and which figure reaches management? | Whether the design needs an approval step and an owned indicator | None. A `Proposal` at most |
| D17 | For our site, app, and admin console: which vulnerability measures does the security guideline require even when we hold no card data, card testing included, and which are not in place? | Which controls and recurring tests are launch requirements, and who owns them | `merchant-duties.md`, `card-data-security.md` |
| D18 | At member registration, login, and a change of address or contact details: which measure against unauthorized login is in place at each, and which team owns it? | Whether the account system carries a payment compliance requirement | `merchant-duties.md` |
| D19 | What must we declare to the acquirer or the provider about our security and fraud measures, when, and what evidence backs each line? | Whether an undecided measure blocks the merchant contract or its review | `card-data-security.md`, `merchant-duties.md` |
| D20 | Which of our own goods, coins, and stored value does each payment method let us sell by that method, and which new goods or changes in the way of selling need the acquirer's or the operator's consent beforehand? | Whether a good or a coin sale may be offered on a method at all, and whether notice and consent come before a new good or a changed sales method | `merchant-duties.md`, `scheme-rules.md` |

## Contract and liability

| # | Question | Decision it changes | Index |
|---|---|---|---|
| C1 | Under which structure do we accept each method: a direct contract with an acquirer, a provider's master contract, or a platform with sub-merchants? | Who may change terms, hold our money, and end the contract | `psp-providers.md`, `disputes-fraud.md` |
| C2 | For a fraudulent charge: who bears the loss when it was authenticated, when it was not, and when it was made without the cardholder present? | The fraud budget, and which charges need other protection | `disputes-fraud.md` |
| C3 | For a dispute: how does notice reach us, who answers by when, with what evidence, and who bears it between us and the seller? | Whether dispute handling can be a mailbox, and what must be logged at order time | `disputes-fraud.md` |
| C4 | How long is each authorization good, by brand, issuer country, method, and transaction type, and who told us? | When to authorize again, and what lapses unseen | `scheme-rules.md`, `payment-methods.md`, `psp-providers.md` |
| C5 | May one authorization be captured in parts, reduced, extended, or taken again without the cardholder, with which identifiers, and what becomes of the unused remainder? | The capture model for split and delayed shipment | `scheme-rules.md`, `psp-providers.md`, `payment-methods.md` |
| C6 | How is a card checked without a purchase, how often may a declined charge be retried, on which decline reasons, and what do retries cost or risk? | Card registration, and the retry and dunning policy | `scheme-rules.md`, `merchant-duties.md` |
| C7 | For each method: until when, how often, and in what part can a payment be refunded, and what is the route when the method cannot? | Refund operations, and whether a refund outside the method is needed | `payment-methods.md`, `psp-providers.md`, `funds-regulation.md` |
| C8 | May the provider or acquirer withhold, delay, or offset our settlement, require a reserve, or end the contract, and on which triggers? | Cash planning, and what can be promised to sellers | `psp-providers.md`, `disputes-fraud.md` |
| C9 | Which fraud and dispute monitoring applies to us, measured how, and what follows a breach? | Whether fraud controls must exist before volume grows | `disputes-fraud.md` |
| C10 | What do our seller terms say on payout timing, holds, offsets, refunds, chargebacks, a negative balance, and a seller that leaves? | Whether a loss can be passed to a seller, and collected | `funds-regulation.md`, `money-accounting.md` |
| C11 | What are the provider's capacity, rate limit, availability commitment, incident notice, and support hours, and what do we do while it is down? | Throttling, the customer message, and on-call | `psp-providers.md` |
| C12 | How much volume rests on one provider and one acquirer, and can saved cards, tokens, open authorizations, and refunds for past orders move to another? | Whether the design may hard-wire one provider, and the migration plan | `psp-providers.md` |
| C13 | Which evidence and records must be kept, for how long, for disputes, the acquirer's inquiries, tax, and audit, and who may delete them? | The retention design | `disputes-fraud.md`, `money-accounting.md` |
| C14 | Who may refund, capture, void, or change payout data, with which key or console, under what approval and log? | Controls over operations that move money | `money-accounting.md`, `card-data-security.md` |

## Money and ownership

| # | Question | Decision it changes | Index |
|---|---|---|---|
| M1 | At each moment between the buyer's payment and the seller's payout, whose money is it, in which account, and what happens to it if we or the provider fail? | Who bears the insolvency and timing risk | `funds-regulation.md`, `money-accounting.md` |
| M2 | Is revenue the gross amount or our commission, for each sale type in one cart, at which event is it recognised, and is the consumption tax base the same figure? | What "sales" means in each report, and whether one amount per sale is enough | `money-accounting.md` |
| M3 | Does the system produce that event reliably with a date, and how are authorized, captured, settled, and paid-out amounts cut off at period end? | Whether the books can close on this design's data | `money-accounting.md` |
| M4 | What does one payment cost across the provider's fee, scheme and authentication fees, retries, refunds, and disputes, and who bears each on a refunded or disputed sale? | Whether a design choice moves a cost driver unnoticed | `money-accounting.md`, `psp-providers.md` |
| M5 | Does the provider report amounts and fees per transaction, and can each settlement be matched to orders, refunds, and disputes? | Whether reconciliation is a system or a spreadsheet | `psp-providers.md`, `money-accounting.md` |
| M6 | Who funds each coupon, discount, and point, how is each presented in revenue and tax, and what is reversed on a refund? | The payout formula, and the tax base | `money-accounting.md` |
| M7 | Who issues which tax invoice and receipt for the sale, the refund, our commission, and the provider's fee? | The document flow between the parties | `money-accounting.md` |
| M8 | Who bears an amount that shipped and could not be collected: a failed charge without the cardholder, a lapsed authorization, a failed capture? | Whether to stop shipment, and whose loss it is | `scheme-rules.md`, `funds-regulation.md` |
| M9 | How is a refund made outside the original method recorded, matched to the order, and reflected in the seller's payout? | Whether such refunds stay outside the books | `money-accounting.md`, `funds-regulation.md` |
| M10 | Which indicators are owned, with numerator, denominator, and source: approval rate, authentication outcome, fraud rate, dispute rate, refund rate, cost per payment? | Whether a monitoring breach or a cost drift is seen in time | `disputes-fraud.md` |

## Other layers

Starting points, not a checklist. Raise one only where the target touches it and the plain review missed it.

| Layer | Ask | Index |
|---|---|---|
| Transaction life | Every state of a payment, the event that moves it, and which record wins when ours and the provider's disagree. An unknown result after a timeout. A double submission. A success that arrives after the buyer gave up. Notifications late, repeated, or out of order, and the full comparison that runs beside them | `psp-providers.md` |
| Method differences | For each method, what differs from a card in authorization, capture, refund, limits, and later charges, and which orders it cannot serve | `payment-methods.md` |
| Migration and parallel run | Saved cards, open authorizations, refunds and disputes for orders on the old stack, two providers at once, cutover, and rollback | `psp-providers.md`, `disputes-fraud.md` |
| Exceptions | For a capture that fails after shipment, a lapsed authorization, a refund that fails, a dispute after the seller was paid, a double charge, a provider outage, and the loss of a provider or method: who decides, who pays, by when, on what evidence | `disputes-fraud.md`, `psp-providers.md` |
| Operations | Pausing a method against authorization life. A fraud hold against authorization life. Test payments in production. Expiry of keys and wallet certificates | `payment-methods.md`, `card-data-security.md` |
