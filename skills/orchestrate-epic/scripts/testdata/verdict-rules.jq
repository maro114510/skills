# The PR body that oe verdict writes: cases of with_findings in oe-verdict.jq, which test-oe-verdict.bats puts in front of this file with $start and $end.
#
# A case holds the body before the verdicts, the verdicts in order, each a state and its findings, and the body after the last one.
# A case with whole and cut, instead of want, names a line the body must still hold and a text that must be cut from it.

def sha: "b" * 38 + "50";
# The block of the verdict $state that quotes $lines, in a fence of $fence.
def block($state; $lines; $fence):
  "\($start)\n<details>\n<summary>Verifier \($state) on \(sha)</summary>\n\n\($fence)\n\($lines)\n\($fence)\n\n</details>\n\($end)";
def lost: "Closes #5\n\n\($start)\nan old finding\n\nDeploy the migration first.\n\n<!-- oe:owner-notes -->\nWatch the queue.";
def failed($n): "criterion \($n) -> failed: ran it; observed exit \($n)";
def verified: "criterion 1 -> [behavior] ran it; observed ok";

def cases:
  {case: "a failure adds its block at the end of the body", body: "Closes #5", verdicts: [["failure", failed(1)]],
    want: "Closes #5\n\n\(block("failure"; failed(1); "```"))"},
  {case: "a second failure replaces the block of the first", body: "Closes #5", verdicts: [["failure", failed(1)], ["failure", failed(2)]],
    want: "Closes #5\n\n\(block("failure"; failed(2); "```"))"},
  {case: "a success with nothing unconfirmed removes the block", body: "Closes #5", verdicts: [["failure", failed(1)], ["success", verified]],
    want: "Closes #5"},
  {case: "a success quotes only its unconfirmed criterion", body: "", verdicts: [["success", "\(verified)\ncriterion 2 -> unconfirmed: a person must look at the screen"]],
    want: block("success"; "criterion 2 -> unconfirmed: a person must look at the screen"; "```")},
  {case: "a block that lost its end marker costs no text on a success", body: lost, verdicts: [["success", verified]], want: lost},
  {case: "a block that lost its end marker costs no text on a failure", body: lost, verdicts: [["failure", failed(1)]],
    want: "\(lost)\n\n\(block("failure"; failed(1); "```"))"},
  {case: "a success after that removes only the block that has its end marker", body: lost, verdicts: [["failure", failed(1)], ["success", verified]], want: lost},
  {case: "a closing keyword, a mention, a task item, an end marker, and a fence that a criterion quotes take no effect", body: "",
    verdicts: [["failure", "Closes #1 -> failed: ran it; observed open\n@alice approves -> failed: ran it; observed none\n- [ ] the box is checked -> failed: ran it; observed unchecked\n\($end) stays -> failed: ran it; observed gone\n```` fence -> failed: ran it; observed broken"]],
    want: block("failure"; "Closes #\u20601 -> failed: ran it; observed open\n@\u2060alice approves -> failed: ran it; observed none\n- [ ] the box is checked -> failed: ran it; observed unchecked\n<!-- oe\u2060:findings-end --> stays -> failed: ran it; observed gone\n```` fence -> failed: ran it; observed broken"; "`````")},
  (("failed", "unconfirmed") as $result
    | {case: "\($result) lines past the cap are cut whole, and the block says how many", body: "",
      verdicts: [["failure", ([range(1; 201) | "criterion \(.) -> \($result): ran it; observed \("0" * 300)"] | join("\n"))]],
      whole: "criterion 1 -> \($result): ran it; observed \("0" * 300)", cut: "criterion 200 "});

# Whether the body holds the line $whole, no text $cut, and the count of the cut lines, within the size a PR body leaves for it.
def was_cut($whole; $cut):
  length < 30000 and (split("\n") | index($whole) != null) and (contains($cut) | not) and test("\n[1-9][0-9]* more lines were cut to fit the PR body\\.\n");

[cases
  | . as $case
  # Every result is compared as the list of all that the rule printed, so a rule that prints nothing, or twice, fails its case.
  | (reduce .verdicts[] as [$state, $findings] ([$case.body]; [.[] | with_findings($findings; $state; sha; $start; $end; 20000)])) as $got
  | {case: $case.case, ok: (if $case.want then $got == [$case.want] else ($got | length) == 1 and ($got[0] | was_cut($case.whole; $case.cut)) end),
    want: ($case.want // "a cut block"), got: ($got | tojson[:2000])}]
| (.[] | select(.ok | not) | "\(.case)\n  wants \(.want | tojson)\n  gives \(.got | tojson)"),
  "\(length) cases, \(map(select(.ok | not)) | length) differ"
