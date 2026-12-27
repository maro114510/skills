# Computes what trace-starts.sh prints. Its header says what each measure is and how a reason is classified.
#
# | Input | Holds |
# |---|---|
# | $lines | Every version log line of format 1, in file order, one log after another |
# | $tickets | One object per Ticket GitHub answered for: repo, issue, created, and closed |
# | $facts | One object per start ID: what the end record, the run log, the transcript, and the Ticket's records say |

def epoch: fromdateiso8601;
def ticket: "\(.repo)#\(.issue)";
def of($line): .repo == $line.repo and .issue == $line.issue;

# The commit a line names when its tree matches the install record, and otherwise why it names none.
def install:
  if .tree == "matches" and .commit != null then {commit}
  else {why: ({
      "differs": "the tree differs",
      "missing": "a directory of the tree is missing",
      "not-compared": "a directory could not be compared",
      "no-record": "no record entry owns the tree"
    }[.tree // ""] // "the listing could not run")} end;

# The run version of the start whose lines are the input, in file order, or why it has none.
def run_version:
  (map(.command == "end") | index(true)) as $end
  | (map(select(.command == "start")) | first) as $start
  | (if $end == null then . else .[:$end + 1] + (.[$end + 1:] | map(select(.command == "start"))) end) as $own
  | if $start == null then {why: "no oe start line"}
    elif any($own[]; install | has("why")) then first($own[] | install | select(has("why")))
    elif any($own[]; .instructions == null) then {why: "the instructions could not be read"}
    elif any($own[]; .commit != $start.commit or .instructions != $start.instructions) then {why: "the lines differ"}
    elif $end == null then {why: "no oe end line"}
    else {commit: $start.commit} end;

def reason_class:
  if . == null then "none given"
  else . as $reason
    | [ ["no PR yet", "no PR yet"],
        ["conflicts with its base", "conflict"],
        ["checks failed on ", "checks failed"],
        ["an answer since the head's push", "answer"],
        ["a request since the head's push", "request"],
        ["a trusted Changes requested review", "changes requested"],
        ["a trusted review-thread comment", "review comment"],
        ["failure verdict on ", "failure verdict"],
        ["checks passed on ", "checks passed"] ]
    | map(. as [$text, $class] | select($reason | contains($text)) | $class)
    | if length == 0 then "other" else join(" + ") end
  end;

# What the session of the start line at index $at printed for its Issue before it, oldest first, each with the line's index.
def shown($all; $at):
  $all[$at] as $start
  | [range(0; $at) as $i | $all[$i]
      | select((.command == "ready" or .command == "wait") and .repo == $start.repo and .session != null and .session == $start.session)
      | . as $line | (.lines // [])[] | select(.issue == $start.issue)
      | {at: $i, line: $line, action, reason}];

# Whether a printed line is for start $start: its action, and for a Verifier a reason that names the head $sha it judged.
def prints($start; $sha):
  .action == "start-\($start.role)" and ($start.role != "verifier" or ($sha != null and (.reason | contains($sha))));

# The ready or wait line that first printed the start at index $at, as the Design Doc defines it: after the Issue's
# previous oe start line, and after any line of the session that printed another action for the Issue.
def first_printed($all; $at; $sha):
  $all[$at] as $start
  | shown($all; $at) as $shown
  | ([range(0; $at) | select($all[.] | .command == "start" and of($start))] | last // -1) as $previous
  | ([$shown[] | select(.action != "start-\($start.role)") | .at] | last // -1) as $other
  | [$shown[] | select(.at > $previous and .at > $other and prints($start; $sha))] | first;

def duration:
  def two: tostring | if length < 2 then "0" + . else . end;
  "\(. / 3600 | floor):\(. % 3600 / 60 | floor | two):\(. % 60 | two)";
# A token class, whose answers may not record it, as some models report no cache writes.
def token_sum: if .known == 0 then "not recorded"
  else "\(.sum)" + (if .known < .of then " over \(.known) of \(.of) answers" else "" end) end;
def shown_install: if .commit != null then .commit[:12] else "none: \(.why)" end;
def cell: if . == null then "unknown" else tostring | gsub("[|\r\n]"; " ") end;
def row: "| \(map(cell) | join(" | ")) |";
# A table with the head $head, or the line $none when it has no row.
def table($head; $none):
  if length == 0 then $none else ($head | row), ($head | map("---") | "|\(join("|"))|"), (.[] | row) end;
# The sum of the known values, with how many starts it covers when some value is unknown, and never a zero for none known.
def total: . as $all | map(values)
  | if length == 0 then "unknown" else (add | duration) + (if length < ($all | length) then " over \(length) of \($all | length)" else "" end) end;

$lines as $all
| ($facts | map({key: .start, value: .}) | from_entries) as $facts
| ([$all | to_entries[] | select(.value.start != null)] | group_by(.value.start)
  | map(
      (map(.value)) as $own
      | (map(select(.value.command == "start")) | first) as $line
      | ($own | map(select(.command == "end")) | first) as $end
      | ($facts[$own[0].start] // {}) as $fact
      | ($line.value.role // $fact.role) as $role
      | (if $line == null then null else first_printed($all; $line.key; $fact.sha) end) as $first
      # A Verifier is given no reason, so its reason is the one last printed for the head it judged.
      | (if $role != "verifier" then $line.value.reason
          elif $line == null then null
          else [shown($all; $line.key)[] | select(prints($line.value; $fact.sha))] | last | .reason end) as $reason
      | (if $role == "verifier" and $fact.sha == null then "no head in an end record" else "no line printed it" end) as $unprinted
      | {
          at: ($line.value.time // $own[0].time), order: ($line.key // .[0].key),
          repo: $own[0].repo, issue: $own[0].issue, role: $role, start: $own[0].start,
          status: $line.value.status, ended: ($end.ended // $fact.ended // "no end recorded"),
          version: ($own | run_version),
          harness: ($line.value | if . == null then $end.harness else .harness end),
          model: $fact.model, ran: $fact.ran, ran_why: $fact.ran_why, tokens: $fact.tokens, tokens_why: $fact.tokens_why,
          result: $fact.result,
          reason: (if $reason != null then $reason | reason_class
            elif $line == null then "unknown: no oe start line"
            elif $role == "verifier" then "unknown: \($unprinted)"
            else "none given" end),
          unprinted: (if $unprinted == "no line printed it" then $unprinted else "unknown: \($unprinted)" end),
          waited: (if $first == null then null else [($line.value.time | epoch) - ($first.line.time | epoch), 0] | max end),
          waited_on: ($first | if . == null then null else .line | install end)
        }
      | .launched = ((.status // 0) == 0 and .ended != "none"))
  | sort_by(.order)) as $starts
| ($starts | map(select(.launched))) as $agents

| "## Agent starts", "",
  ($agents | map([.at, ticket, .role, .start, (.version | shown_install),
      .harness, (.model // .tokens_why), .reason, .ended,
      (if .ran == null then .ran_why else .ran | duration end),
      (.tokens as $tokens | .tokens_why as $why | ("input", "cache_read", "cache_write", "output") | if $tokens == null then $why else $tokens[.] | token_sum end), .result,
      (if .waited == null then .unprinted, .unprinted else (.waited | duration), (.waited_on | shown_install) end)])
    | table(["Started", "Ticket", "Role", "Start ID", "Run version", "Harness", "Model", "Reason", "Ended", "Ran",
        "Input tokens", "Cache read tokens", "Cache write tokens", "Output tokens", "Result",
        "Printed to started", "Version that printed it"]; "No version log that was read holds an agent start.")),
  "", "## Starts that launched no agent", "",
  ([$starts[] | select(.launched | not)]
    | map([.at, ticket, .role, .start,
        (if (.status // 0) != 0 then "oe start exited \(.status)" else "the agent never started" end)])
    | table(["Started", "Ticket", "Role", "Start ID", "Why"]; "None.")),
  "", "## Tickets", "",
  ([$agents | group_by([.repo, .issue])[] | . as $own
      | ($tickets | map(select(of($own[0]))) | first) as $on_github
      | [($own[0] | ticket),
        (map(select(.role == "owner")) | length), (map(select(.role == "verifier")) | length),
        (group_by([.role, .reason]) | map("\(.[0].role // "unknown role"), \(.[0].reason): \(length)") | join("; ")),
        (map(.ran) | total), (map(.waited) | total),
        (if $on_github == null then "not read"
          elif $on_github.closed == null then "still open"
          else ($on_github.closed | epoch) - ($on_github.created | epoch) | duration end)]]
    | table(["Ticket", "Owner starts", "Verifier starts", "Starts by role and reason", "Agents ran", "Printed to started", "Lead time"];
        "No Ticket has an agent start.")),
  ""
