# What context.sh gives an Owner, from the reads it made. Its header says what each field holds.
# context.sh puts orchestrate-epic's oe-records.jq, oe-marker.jq, and oe-facts.jq in front of this file, so who counts, and when a verdict,
# a review, or a thread asks for a change, is what oe ready decides on.

# The text between the marker lines of the block $kind in a pull request body, or null without a whole block.
def block($kind):
  "\n\(. // "" | gsub("\r"; ""))\n" | split("\n\(marker($kind))\n")[1:]
  | map("\n" + . | split("\n\(marker($kind + "-end"))\n") | select(length > 1) | .[0][1:]) | first;

# The findings in the text of a findings block, or why they cannot be used for the head $head.
def findings($head):
  if . == null then {unusable: "the PR body has no findings block"}
  else split("\n")
    | if any(. == "<summary>Verifier failure on \($head)</summary>") | not then {unusable: "the findings block names another commit or state"}
      elif any(test("^[0-9]+ more lines were cut to fit the PR body\\.$")) then {unusable: "the findings block was cut to fit the PR body"}
      else {findings: map(select(test("->\\s*failed:")))} end
  end;

def whole($what): if .totalCount > (.nodes | length) then error("more \($what) than one read holds") else .nodes end;

def repairs($rerun_at; $statuses; $pushed; $checks):
  .headRefOid as $head
  | push_time($pushed; .headRef.target.committedDate) as $pushed
  | {
      failed_checks: [$checks[] | select((.bucket == "fail" or .bucket == "cancel") and .name != verify_context) | {name, description, link}],
      failure_verdict: (.body as $body | $statuses | latest_verdict($rerun_at)
        | if .state == "failure" or .state == "error" then {state} + ($body | block("findings") | findings($head)) else null end),
      conflict: (.mergeable == "CONFLICTING"),
      changes_requested: [.reviews | whole("Changes requested reviews")[] | select(review_waits($head; $pushed)) | {author, body}],
      review_threads: [.reviewThreads | whole("review threads")[] | select(thread_waits($pushed))
        | {path, line, comments: [.comments.nodes[] | select(trusted or agents_bot) | {author, body}]}]
    }
  | with_entries(select(.value != null and .value != false and .value != []));

def context:
  .comments as $comments
  | {
      pr: (.pull | if . == null then null else {number, head: .headRefOid} end),
      # The hidden line of IDs after a record's marker only traces the record.
      records: [$comments[] | select(record("question") or record("hold") or record("answer") or record("request"))
        | {url, body: (.body | sub("^(?<marker><!-- oe:[a-z-]+ -->)\r?\n<!-- [^\n]* -->"; .marker))}]
    }
  + if .pull == null then {} else
      . as {$statuses, $pushed, $checks}
      | {repairs: (.pull | repairs($comments | wait_state.rerun_at; $statuses; $pushed; $checks)), owner_notes: (.pull.body | block("owner-notes"))}
    end;
