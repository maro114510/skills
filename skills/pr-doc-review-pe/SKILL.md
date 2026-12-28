---
name: pr-doc-review-pe
description: >
  Design Doc・ADR・RFC・実装計画書を、そもそもやるべきか、から順に問い、承認するか著者に何を聞くかを決める。「Design Doc レビュー」「ADR を見て」「RFC レビュー」「設計レビュー」で使う。引数は PR 番号か URL。
argument-hint: "[PR number or URL]"
---

# pr-doc-review-pe

Decide for the reviewer whether to approve a design document, and what to ask its author.

## Review

Read the whole document, the linked Issue, every comment, and the code that can settle a claim. Then ask in this order:

1. Should this be done at all, compared with doing nothing? Who is harmed, and does the evidence show that harm directly? Harm to personal data, the law, or safety needs no observed case.
2. If so, is this the right scope, or would something smaller or something that already exists do?
3. Within that scope, is each premise true, and does the conclusion follow?
4. What is missing or contradicts itself?
5. Is it simple and essential? Name what can go, including detail that belongs in another document.

Then walk one real case through the design. What happens when it is retried, runs twice, stops halfway, is switched off, or finds one of two dependencies down? Is the count, the state, and who did it kept? Who notices? Ask where the document does not say.

Hold the document only to what its kind decides. A question that a later design or the implementation can settle is not missing here.

## Decide

Approve unless a question is left whose answer could change what this document decides and whose wrong answer causes serious damage, breaks the law, cannot be undone, or builds what is not needed. Approving with notes is a normal result. Do not stop work only because its need lacks evidence; ask for the evidence.

## Report

In the reviewer's language:

- approve, ask, or send back, with the reason in one sentence
- the answers to 1 and 2, one sentence each
- the points that block approval, if any, each as a comment ready to post in one to three plain sentences
- up to five other points worth raising, as one-sentence questions

Never post, approve, or request changes unless the user asks.
