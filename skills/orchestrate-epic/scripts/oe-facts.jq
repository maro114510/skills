# The facts about an Issue that oe ready and oe question both decide on, so the two never read the same Issue differently.
# A subcommand puts this file in front of its own jq program, after oe-records.jq and oe-marker.jq and what they need.
# Each function reads only its input and arguments. verify_statuses and pushed_at in oe-config.sh read from GitHub what they take.
#
# | Fact | Function |
# |---|---|
# | Whether the Issue waits on the person | wait_state |
# | The verdict of a commit | latest_verdict |
# | When the head was pushed | push_time |
# | Whether the working marker's agent gave its result | marker_result |
# | Which pull request is the Issue's | issue_pulls |
# | Whether a dependency was dropped | dropped |

# The positions in an array whose element matches f.
def indexes(f): . as $a | [range(0; length) | select($a[.] | f)];

# The wait state of an Issue, from its comments, oldest first, in the shape oe-records.jq reads.
#
# | Field | Value |
# |---|---|
# | wait | The position of the hold or question the Issue waits on, or null when it waits on none |
# | answer, rerun | The position of the latest answer and of the latest re-run request, or null |
# | answered_at, rerun_at | The epoch seconds of those two, or null |
#
# - A wait is a hold or a question record, and an answer is an answer record, or engineer input after the first wait.
# - The latest wait is open while it is newer than every answer and every re-run request.
def wait_state:
  . as $comments
  | indexes(record("question") or record("hold")) as $waits
  | ($waits | first) as $first_wait
  | [range(0; length) | . as $i
      | select($comments[$i] | record("answer") or ($first_wait != null and $i > $first_wait and engineer_input))] as $answers
  | ($waits | last) as $wait
  | ($answers | last) as $answer
  | (indexes(record("rerun")) | last) as $rerun
  | {
      wait: (if $wait == null or ([$answer, $rerun] | map(. // -1) | max) > $wait then null else $wait end),
      answer: $answer,
      rerun: $rerun,
      answered_at: (if $answer == null then null else $comments[$answer].createdAt | epoch end),
      rerun_at: (if $rerun == null then null else $comments[$rerun].createdAt | epoch end)
    };

# The verdict of a commit, from its verify statuses other than pending, newest first, each an object with at: the latest one newer than $rerun_at,
# the epoch seconds of the latest re-run request or null, so a re-run request makes an older verdict count as none. It is null when there is none.
def latest_verdict($rerun_at):
  map(select($rerun_at == null or ((.at | epoch) > $rerun_at))) | first;

# The epoch seconds at which a head was pushed: $pushed, from repository activity, or the head's commit time $committed_at when activity lists no such push and $pushed is null.
def push_time($pushed; $committed_at): $pushed // ($committed_at | epoch);

# Whether the agent of the working marker $marker, from working_marker, gave its result.
#
# - An Owner's gives it when the open PR's head was pushed after its start, at $pushed in epoch seconds or null with no such head, or a question in $comments came after its start.
# - A Verifier's gives it when its SHA, whose verify statuses $statuses holds as latest_verdict reads them, has a verdict.
def marker_result($marker; $comments; $pushed; $statuses; $rerun_at):
  ($marker.at | epoch) as $started
  | if $marker.role == "owner" then
      ($pushed != null and $pushed > $started)
      or any($comments[]; record("question") and (.createdAt | epoch) > $started)
    else ($statuses | latest_verdict($rerun_at)) != null end;

# The number of the merged PR that a hold record names on a hidden line after its marker, or null when it names none.
def merged_pr:
  ([(.body // "") | capture("^<!-- oe:hold -->(\\r?\\n<!-- [^\\n]* -->)*?\\r?\\n<!-- pr=(?<n>[1-9][0-9]*) -->") | .n | tonumber] | first);

# Whether a comment is an answer record that has the URL $url on a line of its own, as oe question --answer writes the hold it answers.
def answers($url):
  record("answer") and ((.body // "") | gsub("\r"; "") | split("\n") | any(. == $url));

# The pull requests of the Issue's branch, from the repository object of the Issue read, oe-ready-issue.graphql, and every comment of the Issue, $comments.
#
# | Field | Value |
# |---|---|
# | branch_head | The head of the Issue branch, or null when the branch is gone |
# | prs | The pull requests opened from the branch in this repository, newest first |
# | pr | The Issue's PR, or null when none counts |
#
# The PR is the first of these:
# - The newest open PR.
# - The newest merged PR that is not released, whether or not its branch still exists.
# - The newest PR whose head is the branch's current head, so a PR closed without merging and left from a branch the engineer deleted is never the PR.
# - A pull request from a fork never counts.
# - A merged PR is released once its head is no longer the branch's head and an answer record answers the hold that names it:
#   the hold has `<!-- pr=<number> -->` on a hidden line after its marker, as oe hold writes it, and the answer record has the hold's URL on a line of its own.
#   A plain comment, and an answer to any other hold or question, never release it, because GitHub deletes the branch on merge with no decision of the person's.
def issue_pulls($comments):
  (.ref.target.oid // null) as $branch_head
  | [(.pullRequests.nodes // error("pull requests unreadable"))[] | select(.isCrossRepository == false)] as $prs
  | [range(0; $comments | length) as $h | $comments[$h] | select(record("hold")) | {pr: merged_pr, url, h: $h} | select(.pr != null)] as $merge_holds
  | [$merge_holds[] | . as $m
      | select(any($comments[$m.h + 1:][]; answers($m.url))) | .pr] as $answered_merges
  | {$branch_head, $prs, pr: ([$prs[] | select(.state == "OPEN")] | first
      // ([$prs[] | select(.state == "MERGED")
        | select((.number as $number | $answered_merges | any(. == $number)) and ($branch_head == null or .headRefOid != $branch_head) | not)] | first)
      // ([$prs[] | select($branch_head != null and .headRefOid == $branch_head)] | first))};

# Whether a dependency of an Issue was closed without being completed.
def dropped: .state == "CLOSED" and (.stateReason == "NOT_PLANNED" or .stateReason == "DUPLICATE");
