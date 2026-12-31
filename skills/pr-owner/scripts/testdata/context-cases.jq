# What context.jq gives an Owner for each state of its reads.
#
# test-context.bats puts the rules context.sh runs in front of this file, with the bot example, so one jq start decides every case.
# A case holds its name, the reads that differ from quiet below, and the fields of the output it wants, or the error.
# Which author, verdict, and push time count is what orchestrate-epic's ready-decisions.jq covers, so a case here shows only that the rule is used.

def head: "b" * 40;
def at: "2027-01-15T\(.):00Z";
def by($association): {authorAssociation: $association, author: {login: "someone", __typename: "User"}};
def bot: {authorAssociation: "NONE", author: {login: "example", __typename: "Bot"}};
def said($time; $body): {createdAt: ($time | at), body: $body};
def comment($n; $who; $time; $body): $who + said($time; $body) + {url: "#\($n)"};

# A pull request that asks for nothing, pushed at 07:10.
def quiet: {comments: [], statuses: [], checks: [], pushed: ("07:10" | at | epoch), pull: {number: 50, mergeable: "MERGEABLE", headRefOid: head, body: "Text",
  headRef: {target: {committedDate: ("07:00" | at)}}, reviews: {totalCount: 0, nodes: []}, reviewThreads: {totalCount: 0, nodes: []}}};

def failed: {statuses: [{state: "failure", at: ("07:20" | at)}]};
def findings_body($summary; $lines): ["Text", "<!-- oe:findings -->", "<details>", "<summary>\($summary)</summary>", "```"] + $lines + ["```", "<!-- oe:findings-end -->", "More -> failed: not a finding"] | join("\n");
def on_head: "Verifier failure on \(head)";
def thread($comments): {isResolved: false, isOutdated: false, path: "a.sh", line: 3, comments: {nodes: $comments}};
def threads($nodes; $total): {pull: {reviewThreads: {totalCount: $total, nodes: $nodes}}};
def verdict($more): {repairs: {failure_verdict: ({state: "failure"} + $more)}};

def cases:
  {case: "a quiet pull request has no repair item", reads: {}, want: {pr: {number: 50, head: head}, records: [], repairs: {}, owner_notes: null}},
  {case: "a new task has no pull request", reads: {pull: null}, want: {pr: null, records: []}},
  {case: "records that count are kept in order without their line of IDs, and no other comment is",
    reads: {comments: [
      comment(1; bot; "07:20"; "<!-- oe:question -->\n<!-- start=1 -->\nWhich?"),
      comment(2; by("NONE"); "07:21"; "<!-- oe:answer -->\nstranger"),
      comment(3; by("OWNER"); "07:22"; "<!-- oe:answer -->\r\n<!-- session=1 -->\r\nA. This"),
      comment(4; by("OWNER"); "07:23"; "unmarked"),
      comment(5; bot; "07:24"; "<!-- oe:hold -->\nHeld"),
      comment(6; by("MEMBER"); "07:25"; "<!-- oe:request -->\nRename it"),
      comment(7; by("OWNER"); "07:26"; "<!-- oe:rerun -->\nAgain")]},
    want: {records: [{url: "#1", body: "<!-- oe:question -->\nWhich?"}, {url: "#3", body: "<!-- oe:answer -->\r\nA. This"},
      {url: "#5", body: "<!-- oe:hold -->\nHeld"}, {url: "#6", body: "<!-- oe:request -->\nRename it"}]}},
  {case: "a check that failed or was cancelled is an item, and the verdict status is none",
    reads: {checks: [{name: "test", bucket: "fail", description: "", link: "l1"}, {name: "lint", bucket: "cancel", description: "", link: "l2"},
      ({name: "ok", bucket: ("pass", "pending", "skipping")}), {name: "oe/verify", bucket: "fail"}]},
    want: {repairs: {failed_checks: [{name: "test", description: "", link: "l1"}, {name: "lint", description: "", link: "l2"}]}}},
  {case: "a conflict is an item", reads: {pull: {mergeable: "CONFLICTING"}}, want: {repairs: {conflict: true}}},
  {case: "a failure verdict has the failed lines of the block on the head",
    reads: (failed + {pull: {body: findings_body(on_head; ["a -> failed: x", "b -> unconfirmed", "c ->failed: y"])}}),
    want: verdict({findings: ["a -> failed: x", "c ->failed: y"]})},
  {case: "a body with CRLF line ends holds the same block",
    reads: (failed + {pull: {body: (findings_body(on_head; ["a -> failed: x"]) | gsub("\n"; "\r\n"))}}), want: verdict({findings: ["a -> failed: x"]})},
  (("Verifier failure on \("c" * 40)", "Verifier success on \(head)") as $summary
    | {case: "a block that reads \($summary) is not read", reads: (failed + {pull: {body: findings_body($summary; ["a -> failed: x"])}}),
      want: verdict({unusable: "the findings block names another commit or state"})}),
  {case: "a cut block is not read", reads: (failed + {pull: {body: findings_body(on_head; ["a -> failed: x", "```", "", "2 more lines were cut to fit the PR body."])}}),
    want: verdict({unusable: "the findings block was cut to fit the PR body"})},
  (("Text", (findings_body(on_head; ["a -> failed: x"]) | sub("<!-- oe:findings-end -->"; ""))) as $body
    | {case: "a body with no whole block has no findings: \($body)", reads: (failed + {pull: {body: $body}}),
      want: verdict({unusable: "the PR body has no findings block"})}),
  {case: "an error verdict is a failure", reads: {statuses: [{state: "error", at: ("07:20" | at)}]},
    want: {repairs: {failure_verdict: {state: "error", unusable: "the PR body has no findings block"}}}},
  {case: "a re-run request makes an older failure count as none", reads: (failed + {comments: [comment(1; by("OWNER"); "07:30"; "<!-- oe:rerun -->")]}), want: {repairs: {}}},
  {case: "a success after a failure is no item", reads: {statuses: ([{state: "success", at: ("07:30" | at)}] + failed.statuses)}, want: {repairs: {}}},
  {case: "a review of the head by a person who counts is an item, and one of another commit, from before the push, or by a stranger is none",
    reads: {pull: {reviews: {totalCount: 4, nodes: [
      by("OWNER") + {body: "Fix it", submittedAt: ("07:20" | at), commit: {oid: head}},
      by("OWNER") + {body: "early", submittedAt: ("07:05" | at), commit: {oid: head}},
      by("OWNER") + {body: "old", submittedAt: ("07:20" | at), commit: {oid: "c" * 40}},
      by("NONE") + {body: "stranger", submittedAt: ("07:20" | at), commit: {oid: head}}]}}},
    want: {repairs: {changes_requested: [{author: by("OWNER").author, body: "Fix it"}]}}},
  {case: "a thread that asks for a change has every comment that counts, and one that ends in a stranger's, the bot's, or an earlier comment is left out",
    reads: threads([thread([by("OWNER") + said("07:05"; "first"), bot + said("07:15"; "reply"), by("NONE") + said("07:16"; "stranger"), by("OWNER") + said("07:20"; "last")]),
      thread([by("OWNER") + said("07:20"; "x"), by("NONE") + said("07:21"; "stranger")]), thread([by("OWNER") + said("07:20"; "x"), bot + said("07:21"; "done")]),
      thread([by("OWNER") + said("07:05"; "x")])]; 4),
    want: {repairs: {review_threads: [{path: "a.sh", line: 3, comments:
      [{author: by("OWNER").author, body: "first"}, {author: bot.author, body: "reply"}, {author: by("OWNER").author, body: "last"}]}]}}},
  {case: "with no push in the activity, the head's commit time decides", reads: ({pushed: null} + threads([thread([by("OWNER") + said("07:05"; "after")])]; 1)),
    want: {repairs: {review_threads: [{path: "a.sh", line: 3, comments: [{author: by("OWNER").author, body: "after"}]}]}}},
  {case: "threads past one read", reads: threads([]; 101), want: {error: "more review threads than one read holds"}},
  {case: "reviews past one read", reads: {pull: {reviews: {totalCount: 101}}}, want: {error: "more Changes requested reviews than one read holds"}},
  {case: "the owner notes are the lines of their block", reads: {pull: {body: "Text\n<!-- oe:owner-notes -->\n**Notes**\n\n- Chosen: 3\n<!-- oe:owner-notes-end -->\nMore"}},
    want: {owner_notes: "**Notes**\n\n- Chosen: 3"}};

[cases] as $cases
| ([$cases[] | . as $case
    | [try (quiet * .reads | context) catch {error: .}] as $got
    | select(($got | length) != 1 or any($case.want | to_entries[]; . as $want | $got[0] | has($want.key) and .[$want.key] == $want.value | not))
    | "\(.case)\n  wants \(.want | tojson)\n  gives \($got | tojson)"]) as $differences
| $differences[], "\($cases | length) cases, \($differences | length) differ"
