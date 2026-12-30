# Builds the nodes that the queries of pick.sh return, in the shape GitHub gives them.

def issue_url($n): "https://github.com/o/r/issues/\($n)";
# A connection whose totalCount matches its nodes, or is one more when $more is its name.
def connection($name; $more; $nodes): {nodes: $nodes, totalCount: (($nodes | length) + if $name == $more then 1 else 0 end)};

# An open Issue. The fields of $o set its relations:
#   blocked_by  the Issues that block it, each [number, state]
#   blocks      numbers of open Issues it blocks
#   parent      its Epic and that Epic's progress, [number, completed, total]
#   subs        makes it an Epic with that progress, [completed, total]
#   assignees   logins
#   branches    branches GitHub links to it
#   more        the connection of which GitHub holds one more node than the read returns
def issue($n; $title; $o):
  {number: $n, title: $title, url: issue_url($n), body: "Body of \($title)",
    parent: (if $o.parent then $o.parent as [$p, $completed, $total]
      | {number: $p, title: "Epic \($p)", url: issue_url($p), subIssuesSummary: {completed: $completed, total: $total}} else null end),
    subIssuesSummary: ($o.subs // [0, 0] | {completed: .[0], total: .[1]}),
    assignees: connection("assignees"; $o.more; [$o.assignees[]? | {login: .}]),
    blockedBy: connection("blockedBy"; $o.more; [$o.blocked_by[]? | {number: .[0], title: "Blocker \(.[0])", state: .[1], url: issue_url(.[0])}]),
    blocking: connection("blocking"; $o.more; [$o.blocks[]? | {number: ., state: "OPEN"}]),
    linkedBranches: connection("linkedBranches"; $o.more; [$o.branches[]? | {ref: {name: .}}])};
def issue($n; $title): issue($n; $title; {});

# An open pull request from branch $branch with checks $checks: SUCCESS, FAILURE, PENDING, or null for none.
# The fields of $o: draft, closes (Issue numbers), review (its decision), author (me by default), and more_closes, which makes GitHub
# hold one more closing Issue than the read returns.
def pr($n; $title; $branch; $checks; $o):
  {number: $n, title: $title, url: "https://github.com/o/r/pull/\($n)", body: "Body of \($title)", isDraft: ($o.draft // false),
    author: {login: ($o.author // "me")}, headRefName: $branch, reviewDecision: $o.review,
    closingIssuesReferences: {totalCount: (($o.closes // [] | length) + if $o.more_closes then 1 else 0 end), nodes: [$o.closes[]? | {number: .}]},
    commits: {nodes: [{commit: {statusCheckRollup: (if $checks then {state: $checks} else null end)}}]}};

# An open Discussion last updated on day $day of November 2026. $answered is its answer state, or null when its category takes no answers.
def discussion($n; $title; $day; $category; $answered):
  {number: $n, title: $title, url: "https://github.com/o/r/discussions/\($n)", body: "Body of \($title)", updatedAt: "2026-11-0\($day)T00:00:00Z",
    isAnswered: $answered, category: {name: $category, isAnswerable: ($answered != null)}};
