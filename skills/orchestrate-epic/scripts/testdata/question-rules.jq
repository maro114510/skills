# What oe question makes of a question, a decision, and a verdict: cases of rules in oe-question.jq, oe-facts.jq, and oe-config.sh.
#
# rules_program in test-oe-question.bats puts these in front of this file, so one jq start decides every case.
#
# | Name | Gives |
# |---|---|
# | problems_in($lang) | What problems says of a question for a reader of $lang |
# | body_with($lang; $heading; $note; $entry) | The Issue body with the entry appended by add_decision, where $entry is the object oe question composes |
# | verdict_after($rerun_at) | What latest_verdict gives for the lines of verdict_lines, newer than the re-run request at $rerun_at |
# | verdict_lines | The filter oe question applies to the read of a commit's statuses |
#
# $en and $ja hold the questions in question-en.txt and question-ja.txt, which follow skills/shared/question.md.

def note: "Decisions the engineer made on this Issue's questions. Each takes precedence over the criteria it contradicts, and a later one over an earlier one.";
def request_note: "Decisions the engineer made on this Issue, and changes the engineer asked for. Each takes precedence over the criteria it contradicts, a later one over an earlier one, and each request is a criterion of its own.";
def criteria: "## Background\n\nExports fail silently.\n\n## Acceptance Criteria\n\n- The export retries once.";
def folder_decision: "Decision: The nightly export fails on a full folder: how should it respond?";
def folder: "- \(folder_decision)";
def url($n): "https://github.com/o/r/issues/5#issuecomment-\($n)";

# A question, and whether it is accepted; says is a part of the reason a refused one gets.
def questions:
  {case: "a question in the template's structure", lang: "en", text: $en, accepted: true},
  {case: "a question in Japanese for a Japanese reader", lang: "ja", text: $ja, accepted: true},
  {case: "a question missing a template part", lang: "en", text: ($en | sub("Criteria:\n[^\n]*\n\n"; ""))},
  {case: "a question holding two decisions", lang: "en", text: ($en + "\n" + $en), says: "one decision"},
  {case: "an option without its letter", lang: "en", text: ($en | sub("- B\\. "; "- "))},
  {case: "options lettered out of order", lang: "en", text: ($en | sub("- B\\. "; "- C. "))},
  {case: "an option without the line on how it fares", lang: "en", text: ($en | sub("[^\n]*Noticed within minutes[^\n]*\n"; ""))},
  {case: "a question in Japanese for an English reader", lang: "en", text: $ja},
  {case: "a question in English for a Japanese reader", lang: "ja", text: $en};

# An Issue body, the entry appended to it, and the whole body after that.
def bodies:
  {case: "a second decision goes after the first and keeps it",
    body: "\(criteria)\n\n## Decisions\n\n\(note)\n\n\(folder)\n  - A. Email the team on failure\n  - \(url(1))",
    entry: {decision: folder_decision, answer: "Email the team, and keep files for 30 days", url: url(3)},
    want: "\(criteria)\n\n## Decisions\n\n\(note)\n\n\(folder)\n  - A. Email the team on failure\n  - \(url(1))\n\(folder)\n  - Email the team, and keep files for 30 days\n  - \(url(3))"},
  {case: "a decisions section followed by another section gets the new decision at its own end",
    body: "## Decisions\n\n\(note)\n\n- Decision: Which folder?\n  - A. The shared one\n  - \(url(9))\n\n## Notes\n\nKeep this.",
    entry: {decision: folder_decision, answer: "B. Leave it as is", url: url(1)},
    want: "## Decisions\n\n\(note)\n\n- Decision: Which folder?\n  - A. The shared one\n  - \(url(9))\n\(folder)\n  - B. Leave it as is\n  - \(url(1))\n\n## Notes\n\nKeep this."},
  {case: "a multi-line answer stays inside its decision",
    body: criteria, entry: {decision: folder_decision, answer: "Email the team.\nKeep files for 30 days.", url: url(1)},
    want: "\(criteria)\n\n## Decisions\n\n\(note)\n\n\(folder)\n  - Email the team.\n    Keep files for 30 days.\n  - \(url(1))"},
  {case: "a decision on a hold, which has no Decision line, is named by the hold's URL",
    body: criteria, entry: {decision: null, answer: "The retry count is a default, not a requirement", url: url(1)},
    want: "\(criteria)\n\n## Decisions\n\n\(note)\n\n- \(url(1))\n  - The retry count is a default, not a requirement"},
  {case: "a request goes after the decisions already in the section",
    body: "\(criteria)\n\n## Decisions\n\n\(request_note)\n\n- Decision: Keep the folder?\n  - A. Keep it\n  - \(url(1))",
    entry: {request: "Also log the folder path"},
    want: "\(criteria)\n\n## Decisions\n\n\(request_note)\n\n- Decision: Keep the folder?\n  - A. Keep it\n  - \(url(1))\n- Request: Also log the folder path"},
  {case: "a multi-line request stays inside its entry",
    body: criteria, entry: {request: "Rename the flag\n\nKeep the old name as an alias"},
    want: "\(criteria)\n\n## Decisions\n\n\(request_note)\n\n- Request: Rename the flag\n\n  Keep the old name as an alias"};

# The statuses of a head, newest first, each a state, a time, and a description, and what a re-run request takes them for:
# verified, which refuses it on a PR ready for review, or anything else, which accepts it.
def verdicts:
  def status($state; $at; $description): {context: "oe/verify", state: $state, created_at: "2027-01-15T\($at):00Z", description: $description};
  {case: "a success that verified something", statuses: [status("success"; "07:45"; "Verifier success on PR #50"), status("failure"; "07:20"; null)], want: "verified"},
  {case: "a success that verified something and left a criterion unconfirmed", want: "verified",
    statuses: [status("success"; "07:45"; "Verifier success on PR #50, but 1 criterion is unconfirmed")]},
  {case: "a success that verified nothing", statuses: [status("success"; "07:45"; "Verifier success on PR #50, but nothing was verified")], want: "success"},
  {case: "a success that verified nothing and left criteria unconfirmed", want: "success",
    statuses: [status("success"; "07:45"; "Verifier success on PR #50, but nothing was verified and 2 criteria are unconfirmed")]},
  {case: "no verdict", statuses: [], want: "none"},
  {case: "a pending verdict alone", statuses: [status("pending"; "07:20"; null)], want: "none"},
  {case: "a success older than the latest re-run request", rerun_at: "07:30", statuses: [status("success"; "07:20"; "Verifier success on PR #50")], want: "none"},
  {case: "a failure newer than the latest re-run request", rerun_at: "07:30", statuses: [status("failure"; "07:45"; null), status("failure"; "07:20"; null)], want: "failure"};

# Every result is compared as the list of all that the rule printed, so a rule that prints nothing, or twice, fails its case instead of leaving the comparison.
def wrong($got): "\(.case)\n  wants \(.want // (if .accepted then "no reason" else "a reason \(.says // "")" end) | tojson)\n  gives \($got | tojson)";
[ (questions | . as $case | [.text | problems_in($case.lang)] as $got
    | {ok: (if .accepted then $got == [] else ($got | length > 0) and ($got | join("\n") | contains($case.says // "")) end), line: wrong($got)}),
  (bodies | . as $case | [.body | body_with("en"; "Decisions"; (if $case.entry.request then request_note else note end); $case.entry)] as $got
    | {ok: ($got == [.want]), line: wrong($got)}),
  (verdicts | . as $case
    | [.statuses | verdict_after(if $case.rerun_at then "2027-01-15T\($case.rerun_at):00Z" | fromdateiso8601 else null end)] as $got
    | {ok: ($got == [.want]), line: wrong($got)}) ]
| (.[] | select(.ok | not) | .line), "\(length) cases, \(map(select(.ok | not)) | length) differ"
