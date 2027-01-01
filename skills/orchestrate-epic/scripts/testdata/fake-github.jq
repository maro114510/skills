# Turns a test's GitHub state into the response GitHub would send to one oe ready read.
# fake-gh.sh runs it with $state, $call, and $arg.
#
# | $call | $arg | Response |
# |---|---|---|
# | epic | none | The Epic read |
# | issue | Issue number | The read of one Issue |
# | head | Pull request number | The light read of one open pull request: its update time, mergeability, draft state, review threads, and the checks on its head |
# | owner_pull | Pull request number | The read of its open pull request that pr-owner's context.sh makes |
# | pr_checks | Pull request number | The checks gh pr checks lists, each Actions job numbered by its place; gh fails when there are none |
# | pulls | none | The open pull request list, with the Issue branches' first and other_open_pull_requests after them |
# | issue_branches | The IssueBranches query | The head of each Issue branch it names, with every open pull request from that branch, a fork's with the same name included |
# | statuses | Commit SHA | The commit statuses on that commit, newest first |
# | activity | Branch name | The pushes to that branch |
# | repo | none | The repository, naming its default branch |
# | user | none | The authenticated user, whose login is me; a GitHub App identity is refused, as GitHub refuses it |
# | installation | none | The repositories of the App installation, which only a GitHub App identity can read |
# | ref | Branch name | The head of that branch |
# | comments | Issue number | The comments on that Issue, oldest first |
# | issue_rest | Issue number | The REST read of one Issue, with its number and body |
# | conversion_event | Pull request node ID, PR_N | The latest conversion to a draft in the timeline of pull request N, or none |
# | pull_rest | Pull request number | The REST read of one pull request, with its number, body, draft state, node ID, and head SHA |
# | commit | Commit SHA | The REST read of that commit, with its commit time |
# | checks | Commit SHA and cursor, as SHA:CURSOR | The page of checks on that commit after the cursor |
# | commits | Pull request number and cursor, as N:CURSOR | The page of 50 commits of that pull request before the cursor |
# | compare | Two commits, as BASE...HEAD | Whether HEAD contains BASE: ahead when it does, and diverged when it does not |
#
# Checks come 100 to a page, in every read that holds them.
# The Issue read holds the last 20 commits of each pull request, and a page of commits holds 50.
# $commit_pages tells whether the query selects the total and the next page of the checks of each commit, as fake-gh.sh decides.
# A query that does not select them gets neither, as on GitHub.
# $head_state tells whether the query selects the state of the checks on the head branch, which the Issue read gives only then.
#
# The state
#
# - Every time is a clock time on the day of the test, written as HH:MM.
# - The test runs at 08:00.
# - A field left out takes the default in the tables below.
#
# | Field | Holds | Default |
# |---|---|---|
# | identity | app when oe acts as a GitHub App installation, and anything else for a user | A user |
# | default_branch.pushed | When the default branch head was pushed | 07:00 |
# | default_branch.committed | The commit time of the default branch head | Same as pushed |
# | default_branch.checks | Check name to result | No checks |
# | default_branch.statuses | Status context to state | No statuses |
# | issues | The child Issues of the Epic | No Issues |
# | older_children | How many more child Issues GitHub leaves out of the Epic read | 0 |
# | other_open_pull_requests | How many open pull requests from branches that are no Issue's the repository holds | 0 |
# | written_statuses | Commit statuses oe wrote, newest first, each with sha, context, state, description, and target_url | None |
# | branch_updates | Numbers of the pull requests whose branch a branch update moved, written by the fake, never read | None |
# | converted_to_draft | Numbers of the pull requests a conversion to a draft changed, written by the fake, never read | None |
# | marked_ready | Numbers of the pull requests a mark as ready for review changed, written by the fake, never read | None |
#
# | Issue field | Holds | Default |
# |---|---|---|
# | number | The Issue number | Required |
# | title | The Issue title, as the Epic read shows it | Issue N |
# | repository | The repository the Issue lives in, as the Epic read shows it | o/r |
# | closed | Whether the Issue is closed as completed | false |
# | updated | When the Issue last changed, as the Epic read shows it | The latest comment, or 07:00 |
# | writes | How many writes oe made to the Issue, each of which moves its update time on by a second | 0 |
# | body | The Issue body, where oe start writes its working marker | Empty |
# | blocked_by | Dependencies, each with a number and a state of open, completed, or not_planned | None |
# | older_blocked_by | How many more dependencies GitHub leaves out of the read | 0 |
# | branch | Whether the branch feat/issue-N exists | false |
# | branch_sha | The head of the branch feat/issue-N | The head of the newest pull request, or else the default branch head |
# | assignees | Logins oe assigned to the Issue | None |
# | comments | Issue comments, oldest first, each with by, at, body, and optionally login and type, as thread comments hold them | None |
# | pull_requests | Pull requests opened from the branch; the Issue read returns the newest 5, as its query asks | None |
# | older_comments | How many older comments GitHub leaves out of the read | 0 |
# | older_pull_requests | How many older pull requests GitHub leaves out of the read | 0 |
#
# | Pull request field | Holds | Default |
# |---|---|---|
# | number | The pull request number, which also names its head SHA | Required |
# | head_sha | Its head SHA, set to model a push | Named by number |
# | comments | Conversation comments, oldest first, each with by, at, and body | None |
# | body | Its description, which GitHub returns as null when empty | Empty |
# | state | open, merged, or closed | open |
# | opened | When it was opened | Required |
# | merged | When it was merged | Not merged |
# | base | The branch it merges into | main |
# | missing_merges | Numbers of merged pull requests whose merge commits its head lacks | None |
# | from_fork | Whether its branch lives in a fork | false |
# | draft | Whether it is a draft, which a conversion to a draft sets, and which the fake writes into converted_to_draft | false |
# | converted_at | The time of the conversion event GitHub records when a conversion to a draft happens, which a test sets on a pull request the person converted | 08:00 |
# | no_conversion_event | Whether a conversion to a draft leaves no event for the conversion to read the time from | false |
# | conflicting | Whether it conflicts with its base | false |
# | pushed | When its head was pushed | Same as opened |
# | no_activity | Whether repository activity lists no push of its head, so a reader falls back to its commit time | false |
# | pushed_during_read | Whether a new head arrived after the pull request list or the batched read of the Issue branches was read, which the Issue read and the REST read of the pull request see | false |
# | committed | The commit time of its head | Same as opened |
# | commits | Earlier commits of the pull request, oldest first, each with sha, committed, and optionally checks and verdicts | None |
# | checks | Check name to result on its head | No checks |
# | check_runs | Further check runs on its head, each with name, result, suite, started, and optionally the workflow that ran it, so one name can run in several check suites, and a type that replaces CheckRun | None |
# | updated | When it last changed, as the head read shows it | The latest of its times and comments |
# | verdicts | oe/verify states on its head, newest first, each a state written at 07:20, or {state, at, description}, whose description the statuses read shows | None |
# | reviews | Changes requested reviews, each with by, at, body, and the sha it reviewed, which defaults to the head the read sees | None |
# | approvals | Approved reviews, each with by, at, and the sha it approved | None |
# | thread_comments | Review-thread comments, each with by, at, and body | None |
# | threads | Whole review threads, each with resolved, outdated, and comments | One thread of thread_comments |
# | older_threads | How many older review threads GitHub leaves out of the read | 0 |
# | no_head_ref | Whether the Issue read shows no head branch on it, as when the branch is deleted and made again between reads | false |
#
# - A check result is success, failure, cancelled, or in_progress.
# - The by field is an author association such as OWNER, MEMBER, or NONE.
# - A comment in threads holds by, at, body, and, for a bot, login and type.
#   Its by field defaults to NONE and its type to User, so a bot says type Bot.
# - An approval approves the pull request's head unless it names another sha.

def time: "2027-01-15T\(.):00Z";
def default_sha: "a" * 40;
def pr_sha: .head_sha // ("\(.number)" as $n | ("b" * (40 - ($n | length))) + $n);
# The commit GitHub records as a merged pull request's merge commit.
def merge_sha: "\(.number)" as $n | ("d" * (40 - ($n | length))) + $n;
def author: {authorAssociation: .by, body: .body};

def check_run($name; $result):
  {__typename: "CheckRun", name: $name, startedAt: ("07:20" | time), checkSuite: {databaseId: 1},
    status: (if $result == "in_progress" then "IN_PROGRESS" else "COMPLETED" end),
    conclusion: (if $result == "in_progress" then null else ($result | ascii_upcase) end)};
def status_context($context; $state):
  {__typename: "StatusContext", context: $context, state: ($state | ascii_upcase), createdAt: ("07:20" | time)};
# A verdict in verdicts is a state written at 07:20, or {state, at}.
def verdict_status: if type == "string" then {state: ., at: "07:20"} else . end;
# The rollup holds only the newest status of each context, so only the newest verdict shows in it.
def rollup_nodes:
  if .checks == null and .check_runs == null and .statuses == null and .verdicts == null then null
  else [(.checks // {} | to_entries[] | check_run(.key; .value)),
      (.check_runs[]? | check_run(.name; .result) + {startedAt: (.started | time),
        checkSuite: {databaseId: .suite, workflowRun: (if .workflow then {workflow: {databaseId: .workflow}} else null end)}}
        + (if .type then {__typename: .type} else {} end)),
      (.statuses // {} | to_entries[] | status_context(.key; .value)),
      ((.verdicts // [])[0:1][] | verdict_status | status_context("oe/verify"; .state) + {createdAt: (.at | time)})]
  end;

# One page of checks, which holds 100 at most, as GitHub returns them; the cursor is the position after the page.
def contexts_page($after):
  if . == null then null
  else {contexts: {totalCount: length,
    pageInfo: {hasNextPage: (length > $after + 100), endCursor: "\([length, $after + 100] | min)"},
    nodes: .[$after:$after + 100]}}
  end;
def rollup: rollup_nodes | contexts_page(0);

# When GitHub shows an Issue as changed: a comment moves it, as it does on GitHub.
def issue_updated: .updated // ([.comments[]?.at] + ["07:00"] | max);
# Each write oe made moves the update time on by a second, as GitHub moves it on every write, though the fake clock stands still.
def issue_updated_at: "2027-01-15T\(issue_updated):\(.writes // 0 | tostring | if length < 2 then "0" + . else . end)Z";

def blocked_by($i):
  {totalCount: (($i.blocked_by // [] | length) + ($i.older_blocked_by // 0)), nodes: [$i.blocked_by[]? | {number,
    state: (if .state == "open" then "OPEN" else "CLOSED" end),
    stateReason: (if .state == "open" then null else (.state | ascii_upcase) end)}]};

def epic_response:
  {data: {repository: {
      nameWithOwner: "o/r",
      defaultBranchRef: {name: "main"},
      issue: {subIssues: {totalCount: ((.issues | length) + (.older_children // 0)),
        nodes: [.issues[] | . as $i | {number, title: (.title // "Issue \(.number)"), state: (if .closed then "CLOSED" else "OPEN" end),
          updatedAt: issue_updated_at, blockedBy: blocked_by($i),
          repository: {nameWithOwner: (.repository // "o/r")}}]}}}}};

# The head the Issue read sees, which differs from the listed head after a push during the read.
def read_sha: if .pushed_during_read then "c" * 40 else pr_sha end;

def commit_rollup:
  rollup | if . != null and ($commit_pages | not) then del(.contexts.totalCount, .contexts.pageInfo) else . end;

# The state of a head's checks, as GitHub reduces them: a failure wins over a running check.
def rollup_state:
  rollup_nodes as $nodes
  | if $nodes == null then null
    else {state: (if any($nodes[]; (.conclusion // .state) | IN("FAILURE", "CANCELLED", "ERROR")) then "FAILURE"
      elif any($nodes[]; .status == "IN_PROGRESS" or .state == "PENDING") then "PENDING"
      else "SUCCESS" end)} end;

def head_rollup:
  rollup_state as $state
  | rollup | if . != null and $head_state then . + $state else . end;

# The commits of a pull request, oldest first, the head last.
def pr_commit_nodes:
  read_sha as $sha
  | [(.commits[]? | {commit: {oid: .sha, committedDate: (.committed | time), statusCheckRollup: commit_rollup}}),
      {commit: {oid: $sha, committedDate: (.committed // .opened | time), statusCheckRollup: commit_rollup}}];

# The commits GitHub returns for last: $size and before: the position $before, or from the end when it is null.
# The cursor is the position of the first commit returned.
def commits_page($size; $before):
  length as $n
  | ($before // $n) as $end
  | ([$end - $size, 0] | max) as $start
  | {pageInfo: {hasPreviousPage: ($start > 0), startCursor: "\($start)"}, nodes: .[$start:$end]};

# A review-thread comment as the Issue read selects it: a thread's first comment by its author, and every comment by its author's association.
def root_comment: {author: {login: (.login // ""), __typename: (.type // "User")}, body, createdAt: (.at | time)};
def thread_comment: {authorAssociation: (.by // "NONE"), body, createdAt: (.at | time)};

# A review thread with its root comment apart from the comments a trusted reply can appear in.
def review_thread:
  {isResolved: (.resolved // false), isOutdated: (.outdated // false),
    root: {nodes: [(.comments // [])[0]? | root_comment]},
    comments: {nodes: [.comments[]? | thread_comment]}};

# The review threads of a pull request: its threads, or one thread of its thread_comments.
def review_threads:
  if .threads then [.threads[] | review_thread] else [{comments: .thread_comments} | review_thread] end;

def pull_request:
  (read_sha) as $sha
  | {number, isCrossRepository: (.from_fork // false), headRefOid: $sha,
    state: (.state // "open" | ascii_upcase), createdAt: (.opened | time),
    mergedAt: (if .merged then .merged | time else null end),
    baseRefName: (.base // "main"),
    mergeCommit: (if .merged then {oid: merge_sha} else null end),
    mergeable: (if .conflicting then "CONFLICTING" else "MERGEABLE" end),
    isDraft: (.draft // false),
    reviews: {nodes: [.reviews[]? | author + {submittedAt: (.at | time), commit: {oid: (.sha // $sha)}}]},
    approvals: {nodes: [.approvals[]? | {authorAssociation: (.by // "NONE"), commit: {oid: (.sha // $sha)}}]},
    reviewThreads: {totalCount: ((review_threads | length) + (.older_threads // 0)), nodes: review_threads},
    commits: (pr_commit_nodes | commits_page(20; null)),
    headRef: (if .no_head_ref then null else {target: {oid: $sha, committedDate: (.committed // .opened | time), statusCheckRollup: head_rollup}} end)};

def issue_ref:
  if .branch then
    {name: "feat/issue-\(.number)", target: {oid: (.branch_sha // ([.pull_requests[]?] | sort_by(.opened) | last | select(. != null) | read_sha) // default_sha)}}
  else null end;

# The batched read of one Issue branch: its head, and its open pull requests newest first, as the query orders them.
def issue_branch:
  .number as $i
  | [.pull_requests[]? | select((.state // "open") == "open")] as $open
  | issue_ref
  | if . == null then null
    else . + {associatedPullRequests: {nodes: [$open | sort_by(.opened) | reverse | .[]
      | {number, headRefOid: pr_sha, headRefName: "feat/issue-\($i)",
        headRepository: {nameWithOwner: (if .from_fork then "fork/r" else "o/r" end)}, baseRepository: {nameWithOwner: "o/r"}}]}} end;

def issue_branches_response($query):
  .issues as $issues
  | {data: {repository: ([$query | scan("issue_([1-9][0-9]*): ref\\(qualifiedName: \"refs/heads/feat/issue-\\1\"\\)") | .[0] as $n
    | {key: "issue_\($n)", value: ($issues[] | select(.number == ($n | tonumber)) | issue_branch)}] | from_entries)}};

def issue_response($n):
  (.issues[] | select(.number == $n)) as $i
  | {data: {repository: {
      issue: {number: $n,
        body: ($i.body // ""),
        state: (if $i.closed then "CLOSED" else "OPEN" end),
        stateReason: (if $i.closed then "COMPLETED" else null end),
        blockedBy: blocked_by($i),
        comments: {totalCount: (($i.comments // [] | length) + ($i.older_comments // 0)),
          nodes: [$i.comments // [] | to_entries | .[-100:][] | .key as $c | .value | author + {createdAt: (.at | time),
            url: "https://github.com/o/r/issues/\($n)#issuecomment-\($c + 1)",
            author: {login: (.login // ""), __typename: (.type // "User")}}]}},
      ref: ($i | issue_ref),
      pullRequests: {totalCount: (($i.pull_requests // [] | length) + ($i.older_pull_requests // 0)), nodes: [$i.pull_requests // [] | sort_by(.opened) | reverse | .[0:5][] | pull_request]}}}};

# When a pull request last changed: a push or a comment moves it, as it does on GitHub.
def pr_updated:
  .updated // ([.opened, .pushed, .committed, (.comments[]?.at), (.reviews[]?.at), (.thread_comments[]?.at),
    (.threads[]?.comments[]?.at)] | map(select(. != null)) | max);

def head_response($n):
  ([.issues[].pull_requests[]? | select(.number == $n)] | first // error("unknown pull request \($n)")) as $pr
  | {data: {repository: {pullRequest: ($pr | {updatedAt: (pr_updated | time),
      mergeable: (if .conflicting then "CONFLICTING" else "MERGEABLE" end),
      isDraft: (.draft // false),
      reviewThreads: {nodes: [review_threads[] | {isResolved, isOutdated}]},
      commits: {nodes: [{commit: {statusCheckRollup: rollup_state}}]}})}}};

# A comment or a review with its author, which only pr-owner's read selects.
def with_author($said): . + {author: {login: ($said.login // ""), __typename: ($said.type // "User")}};
def owner_pull_response($n):
  ([.issues[].pull_requests[]? | select(.number == $n)] | first // error("unknown pull request \($n)")) as $pr
  | ($pr | pull_request) as $read
  | {data: {repository: {pullRequest: ($read | {number, mergeable, headRefOid, body: ($pr.body // ""),
      headRef: {target: {committedDate: .headRef.target.committedDate}},
      reviews: {totalCount: (.reviews.nodes | length), nodes: [.reviews.nodes | to_entries[] | .key as $i | .value | with_author($pr.reviews[$i])]},
      reviewThreads: {totalCount: .reviewThreads.totalCount, nodes: [.reviewThreads.nodes | to_entries[] | .key as $t | .value
        | {isResolved, isOutdated, path: "work", line: 1, comments: {nodes: [.comments.nodes | to_entries[] | .key as $c | .value
          | with_author(($pr.threads[$t].comments // $pr.thread_comments)[$c])]}}]}})}}};

def pr_checks($n):
  ([.issues[].pull_requests[]? | select(.number == $n)] | first // error("unknown pull request \($n)"))
  | (rollup_nodes // [] | if . == [] then error("no checks reported on the 'feat/issue' branch") else . end)
  | [to_entries[] | (.key + 1) as $job | .value | (.conclusion // .state) as $result
    | {name: (.name // .context), description: "",
      bucket: (if $result == null or $result == "PENDING" then "pending" elif $result == "SUCCESS" then "pass" elif $result == "CANCELLED" then "cancel" else "fail" end),
      link: (if .__typename == "CheckRun" then "https://github.com/o/r/actions/runs/1/job/\($job)" else "" end)}];

def open_pull_requests:
  [.issues[] | .number as $n | .pull_requests[]? | select((.state // "open") == "open")
    | {number, head: {ref: "feat/issue-\($n)", sha: pr_sha, repo: {full_name: (if .from_fork then "fork/r" else "o/r" end)}}}]
  + [range(.other_open_pull_requests // 0) | {number: (1000 + .), head: {ref: "other-\(.)", sha: ("e" * 40), repo: {full_name: "o/r"}}}];

def statuses($sha):
  [(.written_statuses[]? | select(.sha == $sha) | {context, state, description, target_url, created_at: ("08:00" | time)}),
    (.issues[].pull_requests[]? | (select(pr_sha == $sha), (.commits[]? | select(.sha == $sha))) | .verdicts[]? | verdict_status
      | {context: "oe/verify", state, description, created_at: (.at | time)})];

def pushes($branch):
  if $branch == "main" then [{after: default_sha, timestamp: (.default_branch.pushed // "07:00" | time)}]
  else [.issues[] | select("feat/issue-\(.number)" == $branch) | .pull_requests[]?
      | select((.state // "open") == "open" and .no_activity != true) | {after: pr_sha, timestamp: (.pushed // .opened | time)}]
  end;

def branch_head($branch):
  if $branch == "main" then {object: {sha: default_sha}}
  else error("unknown branch \($branch)") end;

def issue_comments($n):
  [.issues[] | select(.number == $n)] | first // error("Issue #\($n) not found")
  | [.comments // [] | to_entries[] | .key as $i | .value
    | {author_association: .by, body, created_at: (.at | time),
      html_url: "https://github.com/o/r/issues/\($n)#issuecomment-\($i + 1)",
      user: {login: ((.login // "") + (if .type == "Bot" then "[bot]" else "" end)), type: (.type // "User")}}];

# The REST read of the commit $sha of an open pull request, with its commit time.
def commit_rest($sha):
  [.issues[].pull_requests[]? | select(pr_sha == $sha)] | first // error("unknown commit \($sha)")
  | {commit: {committer: {date: (.committed // .opened | time)}}};

def issue_rest($n):
  [.issues[] | select(.number == $n)] | first // error("Issue #\($n) not found")
  | {number, body: (.body // "")};

# The latest conversion to a draft of the pull request whose node ID is $id: the one a write made, or the one converted_at sets.
def conversion_event($id):
  ($id | capture("^PR_(?<n>[1-9][0-9]*)$").n | tonumber) as $n
  | ([.issues[].pull_requests[]? | select(.number == $n)] | first // error("unknown pull request \($id)")) as $pr
  | {data: {node: {timelineItems: {nodes:
      (if $pr.no_conversion_event or ($pr.converted_at == null and ((.converted_to_draft // []) | index($n)) == null) then []
       else [{createdAt: ($pr.converted_at // "08:00" | time)}] end)}}}};

def pull_rest($n):
  [.issues[].pull_requests[]? | select(.number == $n)] | first // error("unknown pull request \($n)")
  | {number, body: (.body // null), draft: (.draft // false), node_id: "PR_\(.number)", head: {sha: read_sha}};

# The page of checks after the cursor $after on the pull request head $oid.
def checks_response($oid; $after):
  ([.issues[].pull_requests[]? | select(read_sha == $oid), (.commits[]? | select(.sha == $oid))] | first // error("unknown commit \($oid)")) as $commit
  | {data: {repository: {object: {oid: $oid, statusCheckRollup: ($commit | rollup_nodes | contexts_page($after))}}}};

# The page of commits before the cursor $before on the pull request numbered $n.
def commits_response($n; $before):
  ([.issues[].pull_requests[]? | select(.number == $n)] | first // error("unknown pull request \($n)")) as $pr
  | {data: {repository: {pullRequest: {commits: ($pr | pr_commit_nodes | commits_page(50; $before))}}}};

# Whether the head $head contains the merge commit $base, as GitHub's compare status says.
def compare_response($base; $head):
  ([.issues[].pull_requests[]? | select(.merged and merge_sha == $base)] | first // error("unknown commit \($base)")) as $merged
  | ([.issues[].pull_requests[]? | select(pr_sha == $head)] | first // error("unknown commit \($head)")) as $pr
  | {status: (if any($pr.missing_merges[]?; . == $merged.number) then "diverged" else "ahead" end)};

$state
| if $call == "epic" then epic_response
  elif $call == "issue_branches" then issue_branches_response($arg)
  elif $call == "issue" then issue_response($arg | tonumber)
  elif $call == "head" then head_response($arg | tonumber)
  elif $call == "owner_pull" then owner_pull_response($arg | tonumber)
  elif $call == "pr_checks" then pr_checks($arg | tonumber)
  elif $call == "pulls" then open_pull_requests
  elif $call == "statuses" then statuses($arg)
  elif $call == "activity" then pushes($arg)
  elif $call == "repo" then {full_name: "o/r", default_branch: "main"}
  elif $call == "user" then
    if .identity == "app" then error("HTTP 403: Resource not accessible by integration") else {login: "me"} end
  elif $call == "installation" then
    if .identity == "app" then {total_count: 1}
    else error("HTTP 403: You must authenticate with an installation access token") end
  elif $call == "ref" then branch_head($arg)
  elif $call == "comments" then issue_comments($arg | tonumber)
  elif $call == "commit" then commit_rest($arg)
  elif $call == "issue_rest" then issue_rest($arg | tonumber)
  elif $call == "pull_rest" then pull_rest($arg | tonumber)
  elif $call == "conversion_event" then conversion_event($arg)
  elif $call == "commits" then ($arg | split(":")) as [$n, $before] | commits_response($n | tonumber; $before | tonumber)
  elif $call == "checks" then ($arg | split(":")) as [$oid, $after] | checks_response($oid; $after | tonumber)
  elif $call == "compare" then ($arg | split("...")) as [$base, $head] | compare_response($base; $head)
  else error("unknown call \($call)") end
