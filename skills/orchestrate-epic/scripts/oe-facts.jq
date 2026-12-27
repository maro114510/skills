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
