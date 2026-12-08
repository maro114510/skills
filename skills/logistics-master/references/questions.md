# Layer Questions

SKILL.md section 3 runs this.
Each line is a question to put to a named object in the target, never a rule to apply.
Skip a question whose object the target does not have, unless the absence is itself the point.
The last column names the files in this directory that index the sources able to settle it.

## Duty and law

| # | Question | The answer changes | Index |
|---|---|---|---|
| D1 | In each statute's own sense, who is the shipper here: the seller, the platform operator, the party that signs the carrier contract, or the receiver? | Which duties, reports, and designation thresholds apply, and to which company | `shipper-duties.md` |
| D2 | Does the freight we send and receive, including what moves through outsourced sites, approach a designation threshold, and who measures it? | Whether a statutory officer, a plan, and periodic reports are required | `shipper-duties.md` |
| D3 | Does this design lengthen or shorten the time a driver waits and loads at our docks or our provider's, and can that time be measured? | Whether the design works against a duty the shipper holds | `shipper-duties.md`, `carriers-delivery.md` |
| D4 | Does a promise of a date, a time window, or a late cutoff depend on carrier conduct that we do not control or that driver working-hour limits forbid? | Whether the promise can be kept lawfully at peak | `shipper-duties.md`, `carriers-delivery.md` |
| D5 | Is carriage contracted directly or through a provider, are the terms in writing, and who actually carries after how many tiers of subcontract? | Which written-terms and subcontract-control duties reach us | `shipper-duties.md` |
| D6 | Are charges for waiting, loading, and ancillary work stated apart from freight? | Whether the price structure matches the standard terms and fair-dealing rules | `shipper-duties.md`, `contract-liability.md` |
| D7 | Could what this design makes us do to a carrier or warehouse, such as a late change, unpaid extra work, a returned consignment, or a price set one-sidedly, be a prohibited act? | Whether an operational convenience is a legal exposure | `contract-liability.md` |
| D8 | Does any item bring its own regulation: a dangerous-goods quantity in storage, licensed premises for medicines, cosmetics, or devices, food hygiene and dating, alcohol, product-safety marking, import, packaging recycling? | Which sites may hold the item at all, in what quantity, and who is the responsible party | `goods-regulation.md` |
| D9 | Does a warehouse step such as relabelling, kitting, repacking, or adding an insert count as manufacturing or labelling under a goods law? | Whether the provider needs a licence for work the design treats as handling | `goods-regulation.md`, `standards-identification.md` |
| D10 | Is the storage of another party's goods a deposit that needs a warehouse registration, and does the party storing hold one? | Whether the storage arrangement itself is lawful | `contract-liability.md` |
| D11 | Who directs the provider's floor staff day to day, and do our people or our systems instruct them directly? | Whether a contracting arrangement is in substance worker dispatch | `contract-liability.md` |
| D12 | Which personal data goes to the warehouse and the carrier, and under what entrustment and re-entrustment terms? | Supervisory duties over contractors | `contract-liability.md` |
| D13 | Can we name who received which lot within the time a recall expects? | What must be recorded at receipt and at shipment | `goods-regulation.md` |
| D14 | What do the delivery, freight, and return terms shown to the buyer commit us to, and what applies by default where nothing is shown? | Who pays for a return, and which promises are legal commitments | `goods-regulation.md` |
| D15 | Do we contract carriers or hold stock for goods that belong to another party's business, such as sellers on our platform or suppliers of consigned goods? | Whether we need a forwarding or warehouse registration of our own | `shipper-duties.md`, `contract-liability.md` |
| D16 | If a leg crosses a border: who is the importer or exporter of record, under which trade term, and who pays duty on a return? | Which legal entity must exist, and who answers for the goods | `goods-regulation.md` |
| D17 | When stock is scrapped at the provider's site: who is the waste generator, who contracts the disposer, and what proof of disposal comes back? | Whether "dispose" can be a warehouse instruction | `goods-regulation.md` |
| D18 | Does the design add manual handling, loading by the driver, or time pressure, and who holds the safety duty where it happens? | Whether the work may be given to drivers or floor staff at all | `contract-liability.md` |
| D19 | Who may commit the company to this promise or this cost, does the officer responsible for logistics take part in the decision, and which figure reaches management? | Whether the design needs an approval step and an owned indicator | `shipper-duties.md` |

## Contract and liability

| # | Question | The answer changes | Index |
|---|---|---|---|
| C1 | Is the arrangement a deposit of goods, a lease of space, or a contract for work, and on which standard terms does it rest? | The liability standard and which statute governs | `contract-liability.md` |
| C2 | When stock is lost or damaged on the provider's site, who must prove what, on which valuation, up to what limit, and with which exclusions? | How much of a loss comes back, and what must be declared in advance | `contract-liability.md`, `platforms-providers.md` |
| C3 | For a difference found at a stock count: is there a tolerated rate, are overs netted against shorts, how is it valued, and when is it settled? | Whether shrinkage is our cost or the provider's | `contract-liability.md`, `warehouse-operations.md` |
| C4 | For the carrier: the limit per parcel, the excluded goods, the time limit for a claim, and what counts as delivered, including unattended delivery? | Which goods need other cover, and when our duty to the customer ends | `contract-liability.md`, `carriers-delivery.md` |
| C5 | Whose insurance covers the stock in storage, in transit, and on its way back? | Uninsured intervals | `contract-liability.md` |
| C6 | For each service level: the numerator and denominator, who measures it from whose data, and what follows a miss? | Whether the level can be enforced or only observed | `money-ownership.md`, `warehouse-operations.md` |
| C7 | Until when may we change or cancel an instruction, and what does it cost after that point? | Where the design must stop accepting changes | `platforms-providers.md`, `warehouse-operations.md` |
| C8 | Is there a volume commitment, a minimum charge, a forecast duty, or a peak surcharge? | The real cost of a demand swing | `contract-liability.md` |
| C9 | May the provider subcontract, and do our duties flow down? | Who actually holds the stock and the data | `contract-liability.md` |
| C10 | On termination, how do stock, data, and identifiers come back, in what time, and at whose cost? | Whether leaving the provider is possible | `contract-liability.md` |
| C11 | Can we, or our auditor, count the stock and inspect the provider's controls? | Whether period-end figures can be supported | `money-ownership.md` |
| C12 | How much volume rests on one provider, one site, and one carrier, and is a second one contracted and integrated? | Whether the design may hard-wire one party's identifiers and statuses | `money-ownership.md` |
| C13 | May the provider use our order, stock, and customer data for its own purposes, and what is returned or deleted when the contract ends? | What the contract must say about data before the first transfer | `contract-liability.md` |

## Money and ownership

| # | Question | The answer changes | Index |
|---|---|---|---|
| M1 | At each moment, on whose balance sheet is the stock, and at which event does title pass? | Who bears shrinkage, expiry, and obsolescence | `money-ownership.md` |
| M2 | At which event is revenue recognised, and does the system produce that event reliably with a date? | Period-end cutoff and what "shipped" must mean | `money-ownership.md` |
| M3 | For stock held for another owner: how is it kept apart physically and in the records, and who pays for its storage and its loss? | Whether one quantity can serve two owners | `money-ownership.md`, `contract-liability.md` |
| M4 | What does one order cost to serve across storage, handling, packaging, freight, and returns, and which driver sets each cost: size band, weight, pieces, lines? | Whether the design moves a cost driver without anyone deciding to | `money-ownership.md`, `carriers-delivery.md` |
| M5 | Who bears the cost of each exception: redelivery, refusal, return, disposal? | The business case of a promise such as free returns | `contract-liability.md`, `carriers-delivery.md` |
| M6 | Which service level is promised, by which definition, and what does its last percent cost? | How much stock and capacity the promise requires | `money-ownership.md` |
| M7 | Who decides how much to hold, on which demand signal, and what does running out cost against holding? | Whether a stock quantity is a policy or an accident | `money-ownership.md` |
| M8 | At period end, how are goods in transit cut off, and how is stock at a third party confirmed? | Whether the books can close on this design's data | `money-ownership.md` |
| M9 | Does the design capture what efficiency and emissions reporting needs: weight, distance, load factor, waiting time? | Whether a report later requires a rebuild | `shipper-duties.md`, `money-ownership.md` |
| M10 | Which commercial terms with customers and suppliers set the freight pattern: order unit, minimum order, delivery frequency, lead time, and who arranges inbound carriage? | Whether the fix is a change of terms instead of a system | `shipper-duties.md` |
| M11 | Why this number and location of stocking points, and what would another site change in freight distance, lead time, stock, and disaster exposure? | Whether allocation and transfer logic is in scope | No index row. A `Proposal` at most |
| M12 | Who issues which tax invoice for freight, storage, charges the provider advances, and sales made through another party? | The document flow between the parties | `money-ownership.md` |

## Physical

| # | Question | The answer changes | Index |
|---|---|---|---|
| P1 | In which unit is each quantity held: each, inner pack, case, pallet, and who maintains the conversion? | Whether two systems count the same thing | `standards-identification.md`, `warehouse-operations.md` |
| P2 | Does each identifier say whether it names a trade item, a case, a logistic unit, or a location? | Whether one code is doing two jobs | `standards-identification.md` |
| P3 | Where do dimensions and weight come from, how accurate are they, and who updates them when packaging changes? | Carrier size band, freight cost, slotting | `standards-identification.md`, `carriers-delivery.md` |
| P4 | Are lot, expiry date, and serial captured at receipt, what rotation rule applies, and what remaining life is promised downstream? | Whether stock that exists may be shipped | `standards-identification.md`, `goods-regulation.md` |
| P5 | What are the temperature, fragility, hazard, and stacking limits, and which goods may not share a parcel or a location? | Bundling and storage rules | `goods-regulation.md`, `carriers-delivery.md` |
| P6 | Which physical observation, a scan, a count, a weighing, updates each record, and which records are inferred? | How far the record can be trusted between counts | `warehouse-operations.md` |
| P7 | Who prints each label, to which standard, and what happens to a unit whose label cannot be read? | Receiving speed and mis-shipment | `standards-identification.md` |
| P8 | Who decides the box for an order, and on what data? | Freight cost and damage | `carriers-delivery.md`, `warehouse-operations.md` |
| P9 | For a returned item: which condition grades exist and who judges them? | Whether a return may be sold again | `platforms-providers.md` |
| P10 | For pallets, containers, and other returnable equipment: who owns them, who sorts and returns them, and who pays for a loss? | A cost and a task that no contract names | `standards-identification.md` |

## Process and promise

| # | Question | The answer changes | Index |
|---|---|---|---|
| R1 | What exactly is promised to the customer, and which chain of cutoffs backs it: order cutoff, release to the floor, pick and pack, carrier collection, line haul? | Whether the promise is derived or hoped for | `carriers-delivery.md`, `warehouse-operations.md` |
| R2 | How much can the floor and the carrier take in a day, what happens on a peak day, and who decides which orders slip? | Behaviour at the moment that matters most | `warehouse-operations.md`, `carriers-delivery.md` |
| R3 | Where is the point of no return for a change or a cancellation, and what is physically done on each side of it? | What "cancelled" can mean after release | `warehouse-operations.md`, `platforms-providers.md` |
| R4 | Does "shipped" mean label issued, packed, collected by the carrier, or gone from the dock? | Customer notice, revenue, and claims | `carriers-delivery.md`, `money-ownership.md` |
| R5 | Is a split or partial shipment allowed, who pays the second freight, and how is the customer told? | Order-to-shipment multiplicity | `platforms-providers.md` |
| R6 | Is an arrival announced in advance, who checks quantity and contents at receipt, what happens when what arrives differs, and how long until received stock may be sold? | Whether inbound stock can be promised, and who bears a shortage found later | `standards-identification.md`, `contract-liability.md`, `warehouse-operations.md` |
| R7 | Do replenishment, counting, and returns have labour and a schedule, or do they compete with shipping? | Whether accuracy decays under load | `warehouse-operations.md` |
| R8 | When the provider's system or ours is down, what is the manual fallback and how is it reconciled afterwards? | Continuity of shipping and of the record | `money-ownership.md` |
| R9 | At go-live or a change of provider: which count becomes the opening balance, who signs it, and what happens to orders and returns in flight? | The freeze window, and who bears the first difference | `warehouse-operations.md`, `money-ownership.md` |

## Data and interface

| # | Question | The answer changes | Index |
|---|---|---|---|
| I1 | For each quantity: which state does it count, as of when, in whose record, and is it an absolute value or a change? | Whether two numbers with one name can be compared | `platforms-providers.md`, `standards-identification.md` |
| I2 | Which record is authoritative for each fact, and with what delay do the copies follow? | Which side wins a disagreement | `platforms-providers.md` |
| I3 | Are request, acceptance, execution, and confirmation separate, and does acceptance by the interface mean the work is done? | What a success response may be taken to mean | `standards-identification.md`, `platforms-providers.md` |
| I4 | Who issues each identifier, and how do one order, its shipments, and their parcels relate, including after a split or a re-shipment? | Keys and multiplicity | `standards-identification.md`, `platforms-providers.md` |
| I5 | Which time is recorded: when it happened, when it was recorded, or when it was received, in which zone, and against which business-day cutoff? | Ordering, cutoff, and period-end | `standards-identification.md` |
| I6 | Is there a periodic full comparison beside the event stream, and who resolves a difference? | Whether drift is ever found | `standards-identification.md`, `platforms-providers.md` |
| I7 | What happens on a duplicate, an out-of-order message, a lost message, and a timeout whose outcome is unknown? | Double shipment and lost stock | `platforms-providers.md` |
| I8 | How is an event already reported corrected, and how do the copies downstream follow? | Whether an error can be withdrawn | `standards-identification.md` |

## Exceptions and recovery

For each exception the target can meet, ask the same four things: who decides, who pays, by when, on what evidence.

| # | Exception | Index |
|---|---|---|
| E1 | Stock is short or damaged at the pick | `warehouse-operations.md`, `contract-liability.md` |
| E2 | The customer reports a wrong, missing, or damaged item | `contract-liability.md`, `platforms-providers.md` |
| E3 | Delivery fails: absent, refused, address unknown, held past the storage period | `carriers-delivery.md`, `contract-liability.md` |
| E4 | A return arrives unannounced, never arrives, or holds a different item | `platforms-providers.md`, `goods-regulation.md` |
| E5 | A lot must be recalled or quarantined | `goods-regulation.md` |
| E6 | A count differs from the record | `warehouse-operations.md`, `contract-liability.md` |
| E7 | The carrier loses or delays a consignment | `contract-liability.md`, `carriers-delivery.md` |
| E8 | The provider's system, site, or labour is unavailable for a day, or for a month | `money-ownership.md` |
| E9 | The provider or the carrier ends the contract or raises the price | `contract-liability.md`, `shipper-duties.md` |
