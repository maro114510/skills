# Applies one oe write to a test's GitHub state, as GitHub would.
# fake-gh.sh runs it with $state, $call, $arg, and $fields, the -f and -F fields of the call.
# It prints {state, response} on success, and {error} when GitHub would refuse the write.
# fake-github.jq lists every field of the state.
#
# | $call | $arg | Write | Refused when |
# |---|---|---|---|
# | create_ref | none | Creates refs/heads/feat/issue-N at $fields.sha | The branch already exists |
# | assign | Issue number | Adds $fields["assignees[]"] to the Issue's assignees | The Issue does not exist |
# | comment | Issue or pull request number | Appends a comment by the OWNER at 08:00 | Neither exists |
# | status | Commit SHA | Puts a commit status on that SHA, newest first in written_statuses | Never |
# | edit_issue | Issue number | Replaces the Issue's body with $fields.body | The Issue does not exist |
# | edit_pull | Pull request number | Replaces the pull request's body with $fields.body | The pull request does not exist |
# | convert_to_draft | Pull request node ID, PR_N | Makes the open pull request N a draft, appends N to converted_to_draft, and answers the time of the conversion event, its converted_at | The pull request does not exist or is not open |
# | mark_ready | Pull request node ID, PR_N | Makes the open pull request N ready for review, and appends N to marked_ready | The pull request does not exist or is not open |
# | update_branch | Pull request number | Moves the head to a new commit that contains every merge, with no checks or verdicts, pushed at 08:00, and appends the pull request number to branch_updates | The pull request is not open, its head differs from $fields.expected_head_sha, or it conflicts |

def create_ref:
  ($fields.ref | capture("^refs/heads/feat/issue-(?<n>[1-9][0-9]*)$") // error("unexpected ref \($fields.ref)"))
  | (.n | tonumber) as $n
  | $state
  | if ([.issues[] | select(.number == $n)] | length) == 0 then error("no Issue #\($n) in the state")
    elif (.issues[] | select(.number == $n) | .branch) then {error: "Reference already exists (HTTP 422)"}
    else {state: (.issues |= map(if .number == $n then . + {branch: true, branch_sha: $fields.sha} else . end)),
      response: {ref: $fields.ref, object: {sha: $fields.sha}}}
    end;

def assign($n):
  $state
  | if ([.issues[] | select(.number == $n)] | length) == 0 then {error: "Not Found (HTTP 404)"}
    else {state: (.issues |= map(if .number == $n then .assignees += [$fields["assignees[]"]] | .writes += 1 else . end)),
      response: {number: $n}}
    end;

def comment($n):
  {by: "OWNER", at: "08:00", body: $fields.body} as $new
  | $state
  | if ([.issues[] | select(.number == $n)] | length) > 0 then
      {state: (.issues |= map(if .number == $n then .comments += [$new] | .writes += 1 else . end)),
        response: {html_url: "https://github.com/o/r/issues/\($n)#issuecomment-1", body: $fields.body}}
    elif ([.issues[].pull_requests[]? | select(.number == $n)] | length) > 0 then
      {state: (.issues |= map(.pull_requests |= (if . == null then . else map(if .number == $n then .comments += [$new] else . end) end))),
        response: {html_url: "https://github.com/o/r/pull/\($n)#issuecomment-1", body: $fields.body}}
    else {error: "Not Found (HTTP 404)"} end;

def edit_issue($n):
  $state
  | if ([.issues[] | select(.number == $n)] | length) == 0 then {error: "Not Found (HTTP 404)"}
    else {state: (.issues |= map(if .number == $n then .body = $fields.body | .writes += 1 else . end)),
      response: {number: $n, body: $fields.body}}
    end;

def edit_pull($n):
  if ([$state.issues[].pull_requests[]? | select(.number == $n)] | length) == 0 then {error: "Not Found (HTTP 404)"}
  else {state: ($state | .issues |= map(.pull_requests |= (if . == null then . else map(if .number == $n then .body = $fields.body | .writes += 1 else . end) end))),
    response: {number: $n, body: $fields.body}}
  end;

def status($sha):
  ($fields | {sha: $sha, context, state, description, target_url}) as $new
  | {state: ($state | .written_statuses = [$new] + (.written_statuses // [])), response: $new};

def convert_to_draft($id):
  ($id | capture("^PR_(?<n>[1-9][0-9]*)$").n | tonumber) as $n
  | [$state.issues[].pull_requests[]? | select(.number == $n and (.state // "open") == "open")] as $found
  | if ($found | length) == 0 then {error: "Could not resolve to a node with the global id of '\($id)' (HTTP 200)"}
    else {state: ($state
        | .issues |= map(.pull_requests |= (if . == null then . else map(if .number == $n then .draft = true else . end) end))
        | .converted_to_draft += [$n]),
      response: {data: {convertPullRequestToDraft: {pullRequest: {
        timelineItems: {nodes: (if $found[0].no_conversion_event then [] else [{createdAt: "2027-01-15T\($found[0].converted_at // "08:00"):00Z"}] end)}}}}}}
    end;

def mark_ready($id):
  ($id | capture("^PR_(?<n>[1-9][0-9]*)$").n | tonumber) as $n
  | [$state.issues[].pull_requests[]? | select(.number == $n and (.state // "open") == "open")] as $found
  | if ($found | length) == 0 then {error: "Could not resolve to a node with the global id of '\($id)' (HTTP 200)"}
    else {state: ($state
        | .issues |= map(.pull_requests |= (if . == null then . else map(if .number == $n then .draft = false else . end) end))
        | .marked_ready += [$n]),
      response: {data: {markPullRequestReadyForReview: {pullRequest: {number: $n}}}}}
    end;

def pr_sha: .head_sha // ("\(.number)" as $n | ("b" * (40 - ($n | length))) + $n);

def update_branch($n):
  [$state.issues[].pull_requests[]? | select(.number == $n and (.state // "open") == "open")] as $found
  | if ($found | length) == 0 then {error: "Not Found (HTTP 404)"}
    elif ($found[0] | pr_sha) != $fields.expected_head_sha then
      {error: "Update branch failed: expected head sha does not match the pull request head (HTTP 422)"}
    elif $found[0].conflicting then {error: "merge conflict between base and head (HTTP 422)"}
    else
      ("\($n)" as $s | ("e" * (40 - ($s | length))) + $s) as $new
      | {state: ($state
          | .issues |= map(.pull_requests |= (if . == null then . else map(
              if .number == $n then del(.checks, .check_runs, .statuses, .verdicts, .missing_merges)
                + {head_sha: $new, pushed: "08:00"}
              else . end) end))
          | .branch_updates += [$n]),
        response: {message: "Updating pull request branch."}}
    end;

if $call == "create_ref" then create_ref
elif $call == "assign" then assign($arg | tonumber)
elif $call == "comment" then comment($arg | tonumber)
elif $call == "status" then status($arg)
elif $call == "edit_issue" then edit_issue($arg | tonumber)
elif $call == "edit_pull" then edit_pull($arg | tonumber)
elif $call == "convert_to_draft" then convert_to_draft($arg)
elif $call == "mark_ready" then mark_ready($arg)
elif $call == "update_branch" then update_branch($arg | tonumber)
else error("unknown write \($call)") end
