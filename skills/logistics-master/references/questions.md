# Questions

Decide each numbered question one by one: ask it about a named object in the target, or mark it not applicable with the reason.
These three layers are the ones a document written for a system leaves out.
The last column names the index file in this directory that leads to the answer.

## Duty and law

| # | Question | Decision it changes | Index |
|---|---|---|---|
| D1 | In each statute's own sense, who is the shipper: the seller, the platform operator, the party that signs the carrier contract, or the receiver? | Which duties and reports apply, and to which company | `shipper-duties.md` |
| D2 | Does the freight we send and receive, including what moves through outsourced sites, approach a designation threshold, and who measures it? | Whether a statutory officer, a plan, and periodic reports are required | `shipper-duties.md` |
| D3 | Does this design lengthen the time a driver waits and loads at our docks or our provider's, and can that time be measured? | Whether the design works against a duty the shipper holds | `shipper-duties.md` |
| D4 | Does a promised date, time window, or late cutoff depend on carrier conduct we do not control or that driver working-hour limits forbid? | Whether the promise can be kept lawfully at peak | `shipper-duties.md`, `carriers-delivery.md` |
| D5 | Is carriage contracted directly or through a provider, are the terms in writing, and who actually carries after how many tiers? | Which written-terms and subcontract duties reach us | `shipper-duties.md` |
| D6 | Are waiting, loading, and ancillary work priced apart from freight? | Whether the price structure matches the standard terms | `shipper-duties.md`, `contract-liability.md` |
| D7 | Could a late change, unpaid extra work, a returned consignment, or a price we set alone be a prohibited act toward a carrier or warehouse? | Whether an operational convenience is a legal exposure | `contract-liability.md` |
| D8 | Does any item bring its own regulation: dangerous goods, medicines, cosmetics, devices, food, alcohol, product-safety marking, packaging recycling? | Which sites may hold the item, in what quantity, and who is responsible | `goods-regulation.md` |
| D9 | Does relabelling, kitting, repacking, or adding an insert at the warehouse count as manufacturing or labelling under a goods law? | Whether the provider needs a licence for the step | `goods-regulation.md` |
| D10 | Is the storage a deposit that needs a warehouse registration, and does the party storing hold one? | Whether the storage arrangement itself is lawful | `contract-liability.md` |
| D11 | Who directs the provider's floor staff, and do our people or our systems instruct them directly? | Whether contracting is in substance worker dispatch | `contract-liability.md` |
| D12 | Which personal data goes to the warehouse and the carrier, and on what entrustment and re-entrustment terms? | Our supervisory duties over contractors | `contract-liability.md` |
| D13 | Can we name who received which lot within the time a recall expects? | What must be recorded at receipt and at shipment | `goods-regulation.md` |
| D14 | What do the delivery, freight, and return terms shown to the buyer commit us to, and what applies where nothing is shown? | Who pays for a return, and which promises bind | `goods-regulation.md` |
| D15 | Do we contract carriers or hold stock for another party's business, such as sellers on our platform or suppliers of consigned goods? | Whether we need a forwarding or warehouse registration of our own | `shipper-duties.md`, `contract-liability.md` |
| D16 | If a leg crosses a border: who is importer or exporter of record, on which trade term, and who pays duty on a return? | Which legal entity must exist | `goods-regulation.md` |
| D17 | When stock is scrapped at the provider's site: who is the waste generator, who contracts the disposer, and what proof comes back? | Whether "dispose" can be a warehouse instruction | `goods-regulation.md` |
| D18 | Does the design add manual handling, loading by the driver, or time pressure, and who holds the safety duty there? | Whether the work may be given to drivers or floor staff | `contract-liability.md` |
| D19 | Who may commit the company to this promise or cost, does the officer responsible for logistics take part, and which figure reaches management? | Whether the design needs an approval step and an owned indicator | `shipper-duties.md` |

## Contract and liability

| # | Question | Decision it changes | Index |
|---|---|---|---|
| C1 | Is the arrangement a deposit of goods, a lease of space, or a contract for work, and on which standard terms does it rest? | The liability standard and the governing statute | `contract-liability.md` |
| C2 | When stock is lost or damaged at the provider: who proves what, on which valuation, up to what limit, with which exclusions? | How much of a loss comes back, and what to declare in advance | `contract-liability.md`, `platforms-providers.md` |
| C3 | For a count difference: is there a tolerated rate, are overs netted against shorts, how is it valued, when is it settled? | Whether shrinkage is our cost or the provider's | `contract-liability.md`, `warehouse-operations.md` |
| C4 | For the carrier: the limit per parcel, the excluded goods, the claim period, and what counts as delivered, unattended delivery included? | Which goods need other cover, and when our duty to the customer ends | `contract-liability.md`, `carriers-delivery.md` |
| C5 | Whose insurance covers the stock in storage, in transit, and on its way back? | Uninsured intervals | `contract-liability.md` |
| C6 | For each service level: numerator, denominator, who measures it from whose data, and what follows a miss? | Whether the level can be enforced or only observed | `money-ownership.md`, `warehouse-operations.md` |
| C7 | Until when may we change or cancel an instruction, and what does it cost afterwards? | Where the design must stop accepting changes | `platforms-providers.md`, `warehouse-operations.md` |
| C8 | Is there a volume commitment, a minimum charge, a forecast duty, or a peak surcharge? | The real cost of a demand swing | `contract-liability.md` |
| C9 | May the provider subcontract, and do our duties flow down? | Who actually holds the stock and the data | `contract-liability.md` |
| C10 | On termination, how do stock, data, and identifiers come back, in what time, at whose cost? | Whether leaving the provider is possible | `contract-liability.md` |
| C11 | Can we or our auditor count the stock and inspect the provider's controls? | Whether period-end figures can be supported | `money-ownership.md` |
| C12 | How much volume rests on one provider, one site, and one carrier, and is a second one contracted and integrated? | Whether the design may hard-wire one party's identifiers and statuses | `money-ownership.md` |
| C13 | May the provider use our order, stock, and customer data for its own purposes, and what is deleted at the end? | What the contract must say before the first transfer | `contract-liability.md` |

## Money and ownership

| # | Question | Decision it changes | Index |
|---|---|---|---|
| M1 | At each moment, on whose balance sheet is the stock, and at which event does title pass? | Who bears shrinkage, expiry, and obsolescence | `money-ownership.md` |
| M2 | At which event is revenue recognised, and does the system produce that event reliably with a date? | Period-end cutoff, and what "shipped" must mean | `money-ownership.md` |
| M3 | For stock held for another owner: how is it kept apart physically and in the records, and who pays for its storage and loss? | Whether one quantity can serve two owners | `money-ownership.md`, `contract-liability.md` |
| M4 | What does one order cost to serve across storage, handling, packaging, freight, and returns, and what drives each cost? | Whether the design moves a cost driver unnoticed | `money-ownership.md`, `carriers-delivery.md` |
| M5 | Who bears the cost of redelivery, refusal, return, and disposal? | The business case of a promise such as free returns | `contract-liability.md`, `carriers-delivery.md` |
| M6 | Which service level is promised, by which definition, and what does its last percent cost? | How much stock and capacity the promise requires | `money-ownership.md` |
| M7 | Who decides how much to hold, on which demand signal, and what does running out cost against holding? | Whether a stock quantity is a policy or an accident | `money-ownership.md` |
| M8 | At period end, how are goods in transit cut off, and how is stock at a third party confirmed? | Whether the books can close on this design's data | `money-ownership.md` |
| M9 | Does the design capture what efficiency and emissions reporting needs: weight, distance, load factor, waiting time? | Whether a report later requires a rebuild | `shipper-duties.md`, `money-ownership.md` |
| M10 | Which terms with customers and suppliers set the freight pattern: order unit, minimum order, delivery frequency, lead time, who arranges inbound carriage? | Whether the fix is a change of terms instead of a system | `shipper-duties.md` |
| M11 | Why this number and location of stocking points, and what would another site change in distance, lead time, stock, and disaster exposure? | Whether allocation and transfer logic is in scope | None. A `Proposal` at most |
| M12 | Who issues which tax invoice for freight, storage, charges the provider advances, and sales made through another party? | The document flow between the parties | `money-ownership.md` |

## Other layers

Starting points, not a checklist. Raise one only where the target touches it and the plain review missed it.

| Layer | Ask | Index |
|---|---|---|
| Physical | The unit of each quantity and who maintains the conversion. Where dimensions and weight come from. Whether lot, expiry, and serial are captured at receipt. Which observation updates each record. Who owns and returns pallets and containers | `standards-identification.md`, `warehouse-operations.md` |
| Process and promise | The chain of cutoffs behind the customer promise, and capacity at peak. The point of no return for a change, and what is physically done after it. Who checks contents at receipt, and when received stock may be sold. The opening balance at go-live or a change of provider | `warehouse-operations.md`, `carriers-delivery.md` |
| Data and interface | For each quantity: which state, as of when, in whose record. Which record wins a disagreement. Whether acceptance by the interface means the work is done. Whether a full comparison runs beside the events | `platforms-providers.md`, `standards-identification.md` |
| Exceptions | For a short pick, a wrong or damaged delivery, a failed delivery, an unannounced return, a recall, a count difference, a carrier loss, an outage, and a provider leaving: who decides, who pays, by when, on what evidence | `contract-liability.md`, `goods-regulation.md` |
