# Source research

How a public document is found, read, and quoted.
A skill that links this file reads it in full before its first search or fetch. Rules for one domain stay in that skill's SKILL.md.

## Lookup

- Open the index file and search with the row's search words. When no row holds the concept, search for the document that defines it.
- On the issuer's own site, go through the listing that identifies the current edition and the applicable region or variant. Open that document and quote the line with its location.
- The allowed moves are one more search, with the document's exact title or the listing's name, and the links on the issuer's pages that the search found. For a page that will not open, Reading gives the attempts allowed. Once those are spent, mark the question `not checked` if you have not read the applicable text. Record the searches and any fetches tried.
- Questions that rest on one document share its search and fetch.
- Never guess a URL or start from a home page.
- With no search tool, or when its results leave out the issuer's own site, fetch a search engine's result page for the same words, such as Yahoo! JAPAN's.

## Reading

- A search result, a listing page, or a snippet is not the document. Follow it to the page or file, by the fetch tool or a single-command download, and read the text.
- A page that will not open or returns garbled text, a search result page included, gets these attempts in this order and no more: the fetch tool, one single-command download that sends a browser user agent, and, when the issuer's site is down or refuses, the web archive's copy of the address the search found. A refused or missing tool is skipped, not the lookup. A page still unread is said so, and the row stays a `Lead`. An archive copy is quoted as the text on its capture date and supports only a `Lead`.
- A PDF the fetch tool returns without text: run `pdftotext -layout` on the file it saved, or download it to a temporary directory first. A rule book of several hundred pages is downloaded once and searched, never read end to end.
- A Japanese statute: `https://laws.e-gov.go.jp/api/2/laws?law_title=<title>` finds it, and `https://laws.e-gov.go.jp/api/2/law_data/<law number>` returns its text.

## Sources

- A statement is one of three kinds, and never passes as another. `Source` quotes the applicable text read in this session and gives its location. Confirm the edition, region or variant, and effective date where they affect the claim: a quote from an edition not confirmed as current on the issuer's listing names that edition and supports only a `Lead`, and an undated page on the issuer's own site is quoted with the day it was read. A `Lead` records what to check when the applicable text was not read. A `Proposal` is yours, with the condition under which it is wrong.
- A `Lead` raises a question and never supports a finding. Report it rather than stay silent, and say what to confirm.
- Record a keyword miss as a `Lead`, with the words searched. To draw a conclusion about coverage, read the relevant provisions, including definitions and cross-references, and cite the text that supports it.
- Identify an amendment, summary, older edition, wrong variant, another region's rule, or third-party explainer for what it is. If the search finds only material that does not establish the applicable text, leave the claim `not checked`.
- What one provider or operator publishes describes that operator only, under its own conditions.
- Quote only text you read yourself. What a helper agent reports is a `Lead`, however exact it looks, until you read the file it fetched.
