# What oe ready decides for each GitHub state: cases of rules in oe-ready.jq and the files it builds on.
#
# decision_program in test-oe-ready.bats puts these in front of this file, so one jq start decides every case.
#
# | Name | Gives |
# |---|---|
# | fake_github($state; $call; $arg) | What fake-github.jq answers to a read |
# | epic(settings) and decide(settings) | The output of the entry points epic_lines and classify, unchanged, with the settings oe-ready.sh gives them |
# | verdict_lines and pushed_epoch($sha) | The filters that oe-ready.sh applies to the reads of a commit's statuses and a branch's pushes |
#
# A case holds:
#
# | Field | Holds | Default |
# |---|---|---|
# | case | What it shows, which names it when it fails | Required |
# | github | The state, whose fields and defaults fake-github.jq lists | Required |
# | want | Issue number, or Epic for the Epic read, to the start of its line: the action, the reason, and the cause of a hold | Required |
# | bot | The login of the agents' bot | None |
# | mark_ready | Whether oe reads a PR's draft state | true |
#
# - $request_issues is the state in request-issues.json, which test-oe-request.bats uses too.
# - Every case is decided at 08:00 on the same day, so a working marker started at 02:00 or earlier has expired.
# - What only the whole script shows stays in test-oe-ready.bats: arguments, exit codes, failed and paged reads, the cache, and the printed commands.

# The head SHA fake-github.jq gives PR 50.
def pr50: "b" * 38 + "50";
# A head of a SHA-256 repository.
def sha256_head: "f" * 64;
# The commit of PR 50 that a Verifier judged before the head moved past it, in moved_past_marker.
def judged: "1" * 40;
# The start ID of every marker that ended.
def start_id: "0123456789abcdef0123456789abcdef";

# An Issue body that ends in the working marker of $role started at $at, HH:MM, with $sha for a Verifier,
# and with $start when the agent ended, because only then an end record is found by it.
def marker($role; $at; $sha; $start):
  "Some work.\n\n<!-- oe:working role=\($role) at=2027-01-15T\($at):00Z"
  + (if $sha then " sha=\($sha)" else "" end) + " session=s1" + (if $start then " start=\($start)" else "" end) + " -->";

# The comment of the end record that oe end wrote for start_id, which GitHub timestamped at $at.
def end_record($at): {by: "OWNER", at: $at, body: "<!-- oe:end -->\n<!-- start=\(start_id) -->"};

# The comment oe hold wrote at $at for the merged PR $pr, with the hidden line that names it.
def merge_hold($pr; $at): {by: "OWNER", at: $at,
  body: "<!-- oe:hold -->\n<!-- pr=\($pr) -->\n### The orchestrate-epic session holds this Issue for the person\n\nPR #\($pr) merged; the Issue is still open\n\n---\nAnswer in the session."};

# The answer record oe question --answer wrote at $at to the $n-th comment on Issue 5.
def answer_to($n; $at): {by: "OWNER", at: $at,
  body: "<!-- oe:answer -->\n### Answer to the question, recorded by the orchestrate-epic session\n\nhttps://github.com/o/r/issues/5#issuecomment-\($n)\n\nB. Continue the remaining work"};

# A request and a re-run request of the person's, written at $at.
def request($at): {by: "OWNER", at: $at, body: "<!-- oe:request -->\nRename the flag"};
def rerun($at): {by: "OWNER", at: $at, body: "<!-- oe:rerun -->\nJudge it as it is"};

# An Issue with $comments whose PR, pushed at 07:10, passed its checks and has no verdict.
def requested($comments): {issues: [{number: 5, branch: true, comments: $comments, pull_requests: [{number: 50, opened: "07:10", checks: {test: "success"}}]}]};

# An Issue whose Verifier marker started at 07:30 on the commit judged, which the head pushed at 07:40 moved past,
# with $comments, the head's check result $check, and the oe/verify states $verdicts on the commit judged.
def moved_past_marker($comments; $check; $verdicts):
  {issues: [{number: 5, branch: true, body: marker("verifier"; "07:30"; judged; start_id), comments: $comments,
    pull_requests: [{number: 50, opened: "07:10", committed: "07:40", pushed: "07:40", checks: {test: $check},
      commits: [{sha: judged, committed: "07:20", checks: {test: "success"}, verdicts: $verdicts}]}]}]};

def cases:
  # The Epic read
  {case: "an Epic with more child Issues than one read holds is unreadable at every retry",
    want: {"Epic": ["error: [permanent] more than 1 child Issues"]},
    github: {"older_children": 1, "issues": [{"number": 5}]}},
  {case: "a child Issue in another repository is unreadable at every retry",
    want: {"Epic": ["error: [permanent] child Issue #6 is in o/elsewhere, not o/r"]},
    github: {"issues": [{"number": 5}, {"number": 6, "repository": "o/elsewhere"}]}},
  {case: "a failed check on the default branch head changes no action",
    want: {"5": ["done"], "6": ["start-owner"], "7": ["wait-dependencies"]},
    github: {
      "default_branch": {"checks": {"lint": "success", "test": "failure"}},
      "issues": [{"number": 5, "closed": true}, {"number": 6}, {"number": 7, "blocked_by": [{"number": 6, "state": "open"}]}]
    }},

  # Row 1: the Issue is closed
  {case: "a closed Issue with more comments than one read holds is done",
    want: {"5": ["done"]},
    github: {"issues": [{"number": 5, "closed": true, "branch": true, "older_comments": 150}]}},
  {case: "a closed Issue is done",
    want: {"5": ["done"]},
    github: {"issues": [{"number": 5, "closed": true}]}},

  # Row 2: a hold or a question is newer than the latest answer
  {case: "the line of an Issue with an open question holds the question",
    want: {"5": ["wait-answer", "question https://github.com/o/r/issues/5#issuecomment-1 has no answer yet:\\nDecision: Which option?\\n\\nOptions:\\n- A. Keep it\\n  - No work."]},
    github: {"issues": [{"number": 5, "branch": true, "comments": [
      {"by": "OWNER", "at": "07:10", "body": "<!-- oe:question -->\n### Question from the orchestrate-epic agent working on this Issue\n\nDecision: Which option?\n\nOptions:\n- A. Keep it\n  - No work.\n\n---\nAnswer in the session's conversation."}
    ]}]}},
  {case: "the hidden lines of a record are left out of the reason, and the text of a hold's cause is kept",
    want: {
      "5": ["wait-answer", "question https://github.com/o/r/issues/5#issuecomment-1 has no answer yet:\\nDecision: Which option?"],
      "6": ["wait-answer", "hold https://github.com/o/r/issues/6#issuecomment-1 has no answer yet:\\nPR #60 merged; the Issue is still open\\n\\nDecide whether the merge completed the Issue.\\nYou can: close the Issue on GitHub."]},
    github: {"issues": [
      {"number": 5, "branch": true, "comments": [{"by": "OWNER", "at": "07:10",
        "body": "<!-- oe:question -->\n<!-- start=0123456789abcdef0123456789abcdef -->\n### Question\n\nDecision: Which option?\n\n---\nAnswer."}]},
      {"number": 6, "branch": true, "comments": [{"by": "OWNER", "at": "07:10",
        "body": "<!-- oe:hold -->\n<!-- session=ses-1 harness=claude -->\n<!-- pr=60 -->\n### Held\n\nPR #60 merged; the Issue is still open\n\nDecide whether the merge completed the Issue.\nYou can: close the Issue on GitHub.\n\n---\nAnswer."}]}
    ]}},
  {case: "a question from the configured bot waits for the answer", bot: "agent-app",
    want: {"5": ["wait-answer"]},
    github: {"issues": [{"number": 5, "branch": true,
      "comments": [{"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"}],
      "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "an answer the configured bot records through oe ends the wait", bot: "agent-app",
    want: {"5": ["start-owner"]},
    github: {"issues": [{"number": 5, "branch": true,
      "comments": [
        {"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"},
        {"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:20", "body": "<!-- oe:answer -->\nA. Use option A"}],
      "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "a hold with no later answer waits on the person and names the hold's reason",
    want: {"5": ["wait-answer", "hold https://github.com/o/r/issues/5#issuecomment-1 has no answer yet:\\nPR #50 was closed without merging"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:10", "body": "<!-- oe:hold -->\n### The orchestrate-epic session holds this Issue for the person\n\nPR #50 was closed without merging\n\n---\nAnswer in the session's conversation."}
        ],
        "pull_requests": [{"number": 50, "state": "closed", "opened": "07:00"}]
      }]
    }},
  {case: "a hold answered through oe no longer waits, and the answer starts an Owner",
    want: {"5": ["start-owner"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
          {"by": "OWNER", "at": "07:40", "body": "<!-- oe:answer -->\nRetry with a smaller batch"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["failure"]}]
      }]
    }},
  {case: "a marked or untrusted comment after a question does not answer it",
    want: {"5": ["wait-answer"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"},
          {"by": "MEMBER", "at": "07:20", "body": "<!-- oe:note -->\nUse option A"},
          {"by": "NONE", "at": "07:21", "body": "Use option A"},
          {"by": "CONTRIBUTOR", "at": "07:22", "body": "Use option A"}
        ]
      }]
    }},
  {case: "a comment from the configured bot that is no record does not answer its question", bot: "agent-app",
    want: {"5": ["wait-answer"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"},
          {"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:20", "body": "Use option A"}
        ]
      }]
    }},
  {case: "an answer-shaped comment from an untrusted user does not answer the question", bot: "agent-app",
    want: {"5": ["wait-answer"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"},
          {"by": "NONE", "login": "agent-app", "type": "User", "at": "07:21", "body": "<!-- oe:answer -->\nA. Use option A"},
          {"by": "CONTRIBUTOR", "at": "07:22", "body": "<!-- oe:answer -->\nA. Use option A"}
        ]
      }]
    }},
  {case: "a hold from a user with the configured bot's login is ignored", bot: "agent-app",
    want: {"5": ["wait-merge"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "NONE", "login": "agent-app", "type": "User", "at": "07:11", "body": "<!-- oe:hold -->\nHold it"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]
      }]
    }},
  {case: "with no bot configured, a question from a bot is never passed over",
    want: {"5": ["error: [permanent] Issue #5 holds a record by the Bot agent-app, which git config skills.bot does not name, in https://github.com/o/r/issues/5#issuecomment-1; set it in this clone to the login of the agents' bot, or, when it already names that bot, remove the marker from the comment on GitHub"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]
      }]
    }},
  {case: "with another bot configured, a hold from a bot is never passed over", bot: "other-app",
    want: {"5": ["error: [permanent] Issue #5 holds a record by the Bot agent-app, which git config skills.bot does not name, in https://github.com/o/r/issues/5#issuecomment-1; set it in this clone to the login of the agents' bot, or, when it already names that bot, remove the marker from the comment on GitHub"]},
    github: {"issues": [{"number": 5, "branch": true,
      "comments": [{"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:hold -->\nHold it"}],
      "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "with another bot configured, a hold from a bot that is a MEMBER is not passed over either", bot: "other-app",
    want: {"5": ["error: [permanent] Issue #5 holds a record by the Bot agent-app, which git config skills.bot does not name, in https://github.com/o/r/issues/5#issuecomment-1; set it in this clone to the login of the agents' bot, or, when it already names that bot, remove the marker from the comment on GitHub"]},
    github: {"issues": [{"number": 5, "branch": true,
      "comments": [{"by": "MEMBER", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:hold -->\nHold it"}],
      "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "with no bot configured, the answer record of a bot is never passed over",
    want: {"5": ["error: [permanent] Issue #5 holds a record by the Bot agent-app, which git config skills.bot does not name, in https://github.com/o/r/issues/5#issuecomment-1; set it in this clone to the login of the agents' bot, or, when it already names that bot, remove the marker from the comment on GitHub"]},
    github: {"issues": [{"number": 5, "branch": true,
      "comments": [{"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:answer -->\nText"}],
      "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "with no bot configured, the rerun record of a bot is never passed over",
    want: {"5": ["error: [permanent] Issue #5 holds a record by the Bot agent-app, which git config skills.bot does not name, in https://github.com/o/r/issues/5#issuecomment-1; set it in this clone to the login of the agents' bot, or, when it already names that bot, remove the marker from the comment on GitHub"]},
    github: {"issues": [{"number": 5, "branch": true,
      "comments": [{"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:rerun -->\nText"}],
      "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "with no bot configured, the request record of a bot is never passed over",
    want: {"5": ["error: [permanent] Issue #5 holds a record by the Bot agent-app, which git config skills.bot does not name, in https://github.com/o/r/issues/5#issuecomment-1; set it in this clone to the login of the agents' bot, or, when it already names that bot, remove the marker from the comment on GitHub"]},
    github: {"issues": [{"number": 5, "branch": true,
      "comments": [{"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:request -->\nText"}],
      "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "with no bot configured, the end record of a bot is never passed over",
    want: {"5": ["error: [permanent] Issue #5 holds a record by the Bot agent-app, which git config skills.bot does not name, in https://github.com/o/r/issues/5#issuecomment-1; set it in this clone to the login of the agents' bot, or, when it already names that bot, remove the marker from the comment on GitHub"]},
    github: {"issues": [{"number": 5, "branch": true,
      "comments": [{"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:end -->\nText"}],
      "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "a bot's comment that quotes a record marker later in its text is no record",
    want: {"5": ["wait-merge"]},
    github: {"issues": [{"number": 5, "branch": true,
      "comments": [{"by": "NONE", "login": "renovate", "type": "Bot", "at": "07:10", "body": "See <!-- oe:question -->"}],
      "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "a marked comment of an older oe is no record, whoever wrote it",
    want: {"5": ["wait-merge"]},
    github: {"issues": [{"number": 5, "branch": true,
      "comments": [{"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:claim -->\nText"}],
      "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "a closed Issue is done whatever a bot recorded on it",
    want: {"5": ["done"]},
    github: {"issues": [{"number": 5, "closed": true, "branch": true,
      "comments": [{"by": "NONE", "login": "agent-app", "type": "Bot", "at": "07:10", "body": "<!-- oe:question -->\nWhich option?"}],
      "pull_requests": [{"number": 50, "opened": "07:00", "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "a push during the read does not hide a pending question",
    want: {"5": ["wait-answer"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [{"by": "OWNER", "at": "07:30", "body": "<!-- oe:question -->\nWhich option?"}],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "pushed_during_read": true}]
      }]
    }},

  # Row 3: the PR was closed without merging, or merged with the Issue open
  {case: "a closed PR whose head is the branch's current head is the PR",
    want: {"5": ["hold"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "state": "closed", "opened": "07:10"}]}]}},
  {case: "a closed PR whose head is not the branch's current head is not the PR",
    want: {"5": ["start-owner"]},
    github: {"issues": [{"number": 5, "branch": true, "branch_sha": ("c" * 40), "pull_requests": [{"number": 50, "state": "closed", "opened": "07:10"}]}]}},
  {case: "an open PR from a fork with the Issue's branch name is not the Issue's PR",
    want: {"5": ["start-owner"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "from_fork": true}]}]}},
  {case: "an Issue whose PR was closed without merging is held",
    want: {"5": ["hold", "PR #50 was closed without merging", "pr-closed"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "state": "closed", "opened": "07:10"}]}]}},
  {case: "an open Issue whose PR merged at the branch's current head is held",
    want: {"5": ["hold", "PR #50 merged; the Issue is still open"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}]}]}},
  {case: "a merged PR whose branch GitHub deleted is still the PR, so its Issue is held and no Owner starts over",
    want: {"5": ["hold", "PR #50 merged; the Issue is still open", "pr-merged"]},
    github: {"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}]}]}},
  {case: "the hold of a merged PR whose branch is gone waits for an answer until one is recorded",
    want: {"5": ["wait-answer"]},
    github: {"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
      "comments": [merge_hold(50; "07:50")]}]}},
  {case: "an answer to the hold that names the merged PR releases it, so an Owner starts over",
    want: {"5": ["start-owner", "no PR yet"]},
    github: {"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
      "comments": [merge_hold(50; "07:50"), answer_to(1; "07:55")]}]}},
  {case: "an answer to the hold releases the merged PR when the branch exists at another head",
    want: {"5": ["start-owner", "no PR yet"]},
    github: {"issues": [{"number": 5, "branch": true, "branch_sha": ("c" * 40),
      "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
      "comments": [merge_hold(50; "07:50"), answer_to(1; "07:55")]}]}},
  {case: "an answer to the hold does not release a merged PR while the branch is still at its head",
    want: {"5": ["hold", "PR #50 merged; the Issue is still open"]},
    github: {"issues": [{"number": 5, "branch": true,
      "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
      "comments": [merge_hold(50; "07:50"), answer_to(1; "07:55")]}]}},
  {case: "a trusted plain comment on the hold of a merged PR leaves the Issue waiting on the person",
    want: {"5": ["wait-answer"]},
    github: {"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
      "comments": [merge_hold(50; "07:50"), {"by": "OWNER", "at": "07:55", "body": "Please carry on."}]}]}},
  {case: "an answer to a hold written before the merge never releases a merged PR",
    want: {"5": ["hold"]},
    github: {"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
      "comments": [
        {"by": "OWNER", "at": "07:05", "body": "<!-- oe:hold -->\n### The orchestrate-epic session holds this Issue for the person\n\nan earlier hold"},
        answer_to(1; "07:06"),
        merge_hold(50; "07:50"),
        answer_to(1; "07:55")]}]}},
  {case: "an answer to an Owner's question written after the merge's hold never releases a merged PR",
    want: {"5": ["hold", "PR #50 merged; the Issue is still open"]},
    github: {"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
      "comments": [
        merge_hold(50; "07:50"),
        {"by": "OWNER", "at": "07:52", "body": "<!-- oe:question -->\nWhich option?"},
        answer_to(2; "07:55")]}]}},
  {case: "an answer to a hold that names another merged PR does not release this one",
    want: {"5": ["hold"]},
    github: {"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"}],
      "comments": [merge_hold(49; "07:50"), answer_to(1; "07:55")]}]}},
  {case: "a merged PR that is not released comes before a newer PR closed without merging",
    want: {"5": ["hold", "PR #50 merged; the Issue is still open"]},
    github: {"issues": [{"number": 5, "branch": true, "branch_sha": ("b" * 38 + "51"), "pull_requests": [
      {"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"},
      {"number": 51, "state": "closed", "opened": "07:20"}]}]}},
  {case: "an open PR opened after the merge is the PR, so its Issue goes on",
    want: {"5": ["start-verifier"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [
      {"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40"},
      {"number": 51, "opened": "07:45", "checks": {"test": "success"}}]}]}},
  {case: "an open PR is the PR even when a newer PR from the branch was closed at another head",
    want: {"5": ["wait-merge"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "branch_sha": pr50,
        "pull_requests": [
          {"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"]},
          {"number": 51, "state": "closed", "opened": "07:20"}
        ]
      }]
    }},
  {case: "a merged PR from a fork with the Issue's branch name is ignored",
    want: {"5": ["start-owner"]},
    github: {"issues": [{"number": 5, "pull_requests": [{"number": 50, "state": "merged", "opened": "07:10", "merged": "07:40", "from_fork": true}]}]}},

  # Rows 4 and 5: dependencies
  {case: "an Issue with more dependencies than one read holds is unreadable at every retry",
    want: {"5": ["error: [permanent] Issue #5 has more dependencies than one read holds"]},
    github: {"issues": [{"number": 5, "blocked_by": [{"number": 7, "state": "completed"}], "older_blocked_by": 100}]}},
  {case: "an Issue whose dependency closed as not planned or duplicate is held",
    want: {"5": ["hold", "dependency #4 closed as not_planned", "dependency-dropped"], "6": ["hold"]},
    github: {
      "issues": [
        {"number": 5, "blocked_by": [{"number": 3, "state": "completed"}, {"number": 4, "state": "not_planned"}]},
        {"number": 6, "blocked_by": [{"number": 4, "state": "duplicate"}]}
      ]
    }},
  {case: "an Issue with one open dependency waits for its dependencies",
    want: {"5": ["wait-dependencies", "#4 open"]},
    github: {"issues": [{"number": 5, "blocked_by": [{"number": 3, "state": "completed"}, {"number": 4, "state": "open"}]}]}},
  {case: "an Issue with no branch and every dependency completed gets an Owner",
    want: {"5": ["start-owner"]},
    github: {"issues": [{"number": 5, "blocked_by": [{"number": 3, "state": "completed"}]}]}},

  # Rows 6 and 7: the working marker
  ((41, 63) as $digits | {case: "a Verifier's marker whose SHA has \($digits) digits is no marker, so the head still gets a Verifier",
    want: {"5": ["start-verifier"]},
    github: {"issues": [{"number": 5, "branch": true, "body": marker("verifier"; "07:30"; "b" * $digits; null),
      "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]}]}}),
  (("06:00", "05:51") as $started | {case: "an Owner's marker with no end time, started at \($started), waits",
    want: {"5": ["wait-agent"]},
    github: {"issues": [{"number": 5, "updated": $started, "body": marker("owner"; $started; null; null)}]}}),
  {case: "an Owner's marker with no end time is held as expired at 2 hours 10 minutes",
    want: {"5": ["hold", "pr-owner started at 2027-01-15T05:50:00Z and gave no result within 2 hours and 10 minutes", "owner-no-result"]},
    github: {"issues": [{"number": 5, "updated": "05:50", "body": marker("owner"; "05:50"; null; null)}]}},
  ((["06:00", "wait-agent"], ["05:51", "wait-agent"], ["05:50", "hold"]) as [$started, $action]
    | {case: "a Verifier's marker with no end time, started at \($started), gives \($action)",
    want: {"5": [$action]},
    github: {"issues": [{"number": 5, "branch": true, "updated": $started, "body": marker("verifier"; $started; pr50; null),
      "pull_requests": [{"number": 50, "opened": "01:40", "checks": {"test": "success"}}]}]}}),
  {case: "a Verifier's marker whose SHA got a verdict before the head moved gives its result, so the new head gets CI",
    want: {"5": ["wait-ci"]},
    github: moved_past_marker([]; "in_progress"; [{"state": "success", "at": "07:35"}])},
  {case: "a Verifier's marker whose SHA got a verdict before the head moved gives its result, so the new head gets a Verifier",
    want: {"5": ["start-verifier"]},
    github: moved_past_marker([]; "success"; [{"state": "success", "at": "07:35"}])},
  {case: "a Verifier's marker whose SHA got no verdict before the head moved waits for the agent",
    want: {"5": ["wait-agent"]},
    github: moved_past_marker([]; "success"; [{"state": "pending", "at": "07:35"}])},
  {case: "a Verifier's marker whose SHA got no verdict before the head moved is held once it ended",
    want: {"5": ["hold", "pr-verify started at 2027-01-15T07:30:00Z, ended at 2027-01-15T07:58:00Z, and gave no result", "verifier-no-result"]},
    github: moved_past_marker([end_record("07:58")]; "success"; [{"state": "pending", "at": "07:35"}])},
  {case: "an Owner's marker started an hour ago, with no push or question since, waits for the agent",
    want: {"5": ["wait-agent"]},
    github: {"issues": [{"number": 5, "body": marker("owner"; "07:00"; null; null)}]}},
  {case: "a Verifier's marker on the head with no verdict yet waits for the agent",
    want: {"5": ["wait-agent"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "body": marker("verifier"; "07:30"; pr50; null),
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
      }]
    }},
  {case: "a marker with the time oe converted the PR to a draft holds the Issue as one without it does",
    want: {"5": ["wait-agent"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "body": "Some work.\n\n<!-- oe:working role=owner at=2027-01-15T07:30:00Z session=s1 drafted=2027-01-15T07:30:00Z start=\(start_id) -->",
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
      }]
    }},
  {case: "a Verifier's marker on a 64-digit head of a SHA-256 repository with no verdict yet waits for the agent",
    want: {"5": ["wait-agent"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "body": marker("verifier"; "07:30"; sha256_head; null),
        "pull_requests": [{"number": 50, "head_sha": sha256_head, "opened": "07:10", "checks": {"test": "success"}}]
      }]
    }},
  {case: "an Owner's marker whose PR head was pushed after it has its result, so CI decides",
    want: {"5": ["wait-ci"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "body": marker("owner"; "07:00"; null; null),
        "pull_requests": [{"number": 50, "opened": "07:30", "checks": {"test": "in_progress"}}]
      }]
    }},
  {case: "an Owner's marker whose PR head was pushed before it has no result yet",
    want: {"5": ["wait-agent"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "body": marker("owner"; "07:30"; null; null),
        "comments": [
          {"by": "OWNER", "at": "07:15", "body": "<!-- oe:hold -->\nchecks failed"},
          {"by": "OWNER", "at": "07:20", "body": "<!-- oe:answer -->\nFix the test"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "failure"}}]
      }]
    }},
  {case: "a Verifier's marker whose SHA got a verdict has its result",
    want: {"5": ["wait-merge"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "body": marker("verifier"; "07:30"; pr50; null),
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"]}]
      }]
    }},
  {case: "an answer newer than a live marker ends it, so the answer starts the next agent",
    want: {"5": ["start-owner"]},
    github: {
      "issues": [{
        "number": 5,
        "body": marker("owner"; "07:30"; null; null),
        "comments": [
          {"by": "OWNER", "at": "07:10", "body": "<!-- oe:hold -->\nno result"},
          {"by": "OWNER", "at": "07:40", "body": "<!-- oe:answer -->\nTry again"}
        ]
      }]
    }},
  {case: "an Owner's marker whose end was 2 minutes ago with no push or question since is held as ended",
    want: {"5": ["hold", "pr-owner started at 2027-01-15T07:00:00Z, ended at 2027-01-15T07:58:00Z, and gave no result", "owner-no-result"]},
    github: {"issues": [{"number": 5, "body": marker("owner"; "07:00"; null; start_id), "comments": [end_record("07:58")]}]}},
  {case: "an Owner's marker whose end was 1 minute ago with no push or question since waits for the agent",
    want: {"5": ["wait-agent"]},
    github: {"issues": [{"number": 5, "body": marker("owner"; "07:00"; null; start_id), "comments": [end_record("07:59")]}]}},
  {case: "a Verifier's marker whose end was 2 minutes ago with no verdict is held as ended, and 1 minute ago it waits, state 1",
    want: {"5": ["hold"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "updated": "07:58",
        "body": marker("verifier"; "07:30"; pr50; start_id),
        "comments": [end_record("07:58")],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
      }]
    }},
  {case: "a Verifier's marker whose end was 2 minutes ago with no verdict is held as ended, and 1 minute ago it waits, state 2",
    want: {"5": ["wait-agent"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "updated": "07:59",
        "body": marker("verifier"; "07:30"; pr50; start_id),
        "comments": [end_record("07:59")],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
      }]
    }},
  {case: "an ended Owner's marker whose PR head was pushed after its start gives its result and holds nothing, so CI decides",
    want: {"5": ["wait-ci"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "body": marker("owner"; "07:00"; null; start_id),
        "comments": [end_record("07:30")],
        "pull_requests": [{"number": 50, "opened": "07:20", "checks": {"test": "in_progress"}}]
      }]
    }},
  {case: "an ended Verifier's marker whose SHA got a verdict gives its result and holds nothing",
    want: {"5": ["wait-merge"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "body": marker("verifier"; "07:00"; pr50; start_id),
        "comments": [end_record("07:30")],
        "pull_requests": [{"number": 50, "opened": "06:50", "checks": {"test": "success"}, "verdicts": ["success"]}]
      }]
    }},
  {case: "an Owner's marker that started over 2 hours and 10 minutes ago but ended 1 minute ago still waits for the agent",
    want: {"5": ["wait-agent"]},
    github: {"issues": [{"number": 5, "body": marker("owner"; "01:00"; null; start_id), "comments": [end_record("07:59")]}]}},
  {case: "an answer newer than an ended marker starts the next agent, whatever the end time",
    want: {"5": ["start-owner"]},
    github: {
      "issues": [{
        "number": 5,
        "body": marker("owner"; "07:00"; null; start_id),
        "comments": [
          end_record("07:59"),
          {"by": "OWNER", "at": "06:50", "body": "<!-- oe:hold -->\nno result"},
          {"by": "OWNER", "at": "07:30", "body": "<!-- oe:answer -->\nTry again"}
        ]
      }]
    }},
  {case: "a malformed marker line is no marker",
    want: {"5": ["start-owner"]},
    github: {"issues": [{"number": 5, "body": "Work.\n\n<!-- oe:working role=owner at=yesterday -->"}]}},
  {case: "a marker with a well-formed inline end time is no marker, because no oe command writes that field",
    want: {"5": ["start-owner"]},
    github: {"issues": [{"number": 5, "body": "Work.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z ended=2027-01-15T07:30:00Z -->"}]}},
  {case: "a marker whose end time is malformed is no marker",
    want: {"5": ["start-owner"]},
    github: {"issues": [{"number": 5, "body": "Work.\n\n<!-- oe:working role=owner at=2027-01-15T07:00:00Z ended=soon -->"}]}},

  # Row 8: repair signals and the repair cap
  {case: "a failed check on the PR head gets an Owner",
    want: {"5": ["start-owner", "checks failed on bbbbbbb: test"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"lint": "success", "test": "failure"}}]}]}},
  {case: "a PR that conflicts with its base gets an Owner",
    want: {"5": ["start-owner", "PR #50 conflicts with its base"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "conflicting": true}]}]}},
  {case: "a trusted Changes requested review of the head after its push gets an Owner",
    want: {"5": ["start-owner"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "pull_requests": [{
          "number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"],
          "reviews": [{"by": "MEMBER", "at": "07:40", "body": "Rename this"}]
        }]
      }]
    }},
  {case: "a Changes requested review of an older head starts no Owner",
    want: {"5": ["wait-merge"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "pull_requests": [{
          "number": 50, "opened": "07:00", "pushed": "07:40",
          "head_sha": "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
          "checks": {"test": "success"}, "verdicts": ["success"],
          "reviews": [{"by": "MEMBER", "at": "07:20", "sha": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "body": "Rename this"}]
        }]
      }]
    }},
  {case: "a trusted review-thread comment after the head's push gets an Owner",
    want: {"5": ["start-owner"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "pull_requests": [{
          "number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"],
          "thread_comments": [{"by": "COLLABORATOR", "at": "07:40", "body": "This leaks the token"}]
        }]
      }]
    }},
  {case: "a review-thread comment from before the head's push starts no Owner",
    want: {"5": ["wait-merge"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "pull_requests": [{
          "number": 50, "opened": "07:10", "pushed": "07:50", "checks": {"test": "success"}, "verdicts": ["success"],
          "thread_comments": [{"by": "COLLABORATOR", "at": "07:40", "body": "This leaks the token"}]
        }]
      }]
    }},
  {case: "untrusted, resolved, outdated, or bot-answered review threads start no Owner",
    want: {"5": ["wait-merge"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "pull_requests": [{
          "number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"],
          "threads": [
            {"comments": [{"by": "NONE", "at": "07:40", "body": "This leaks the token"}]},
            {"resolved": true, "comments": [{"by": "COLLABORATOR", "at": "07:40", "body": "This leaks the token"}]},
            {"outdated": true, "comments": [{"by": "COLLABORATOR", "at": "07:40", "body": "This leaks the token"}]},
            {"comments": [
              {"by": "COLLABORATOR", "at": "07:40", "body": "This leaks the token"},
              {"login": "coderabbitai", "type": "Bot", "at": "07:50", "body": "Addressed in the latest push."}]}
          ]
        }]
      }]
    }},
  {case: "a review bot's finding starts no Owner",
    want: {"5": ["wait-merge"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "pull_requests": [{
          "number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"],
          "threads": [{"comments": [{"login": "coderabbitai", "type": "Bot", "at": "07:40", "body": "_Potential issue_ | Major\nThis leaks."}]}]
        }]
      }]
    }},
  {case: "a trusted comment on the Issue with no hold or question before it starts no Owner",
    want: {"5": ["wait-merge"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [{"by": "OWNER", "at": "07:40", "body": "Looks good so far"}],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"]}]
      }]
    }},
  {case: "an answer from before the head's push starts no Owner",
    want: {"5": ["wait-merge"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:02", "body": "<!-- oe:question -->\nWhich option?"},
          {"by": "MEMBER", "at": "07:03", "body": "<!-- oe:answer -->\nUse option A"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"]}]
      }]
    }},
  {case: "a trusted plain comment on a question after the head's push leaves the Issue waiting on the person",
    want: {"5": ["wait-answer"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:30", "body": "<!-- oe:question -->\nWhich option?"},
          {"by": "MEMBER", "at": "07:40", "body": "Use option A"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"]}]
      }]
    }},
  {case: "the third commit of the PR with a failed check holds the Issue",
    want: {"5": ["hold", "3 commits of PR #50 had a failed check since the latest answer; still: checks failed on bbbbbbb: test", "repair-cap"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "pull_requests": [{
          "number": 50, "opened": "07:00", "committed": "07:40", "checks": {"test": "failure"},
          "commits": [
            {"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "failure"}},
            {"sha": "2222222222222222222222222222222222222222", "committed": "07:20", "checks": {"test": "success"}},
            {"sha": "3333333333333333333333333333333333333333", "committed": "07:30", "checks": {"lint": "failure"}}
          ]
        }]
      }]
    }},
  {case: "two commits of the PR with a failed check still get an Owner",
    want: {"5": ["start-owner"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "pull_requests": [{
          "number": 50, "opened": "07:00", "committed": "07:40", "checks": {"test": "failure"},
          "commits": [{"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "failure"}}]
        }]
      }]
    }},
  {case: "commits with a failed check before the latest answer do not count toward the cap",
    want: {"5": ["start-owner"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\n3 commits failed"},
          {"by": "OWNER", "at": "07:35", "body": "<!-- oe:answer -->\nKeep going"}
        ],
        "pull_requests": [{
          "number": 50, "opened": "07:00", "committed": "07:50", "pushed": "07:50", "checks": {"test": "failure"},
          "commits": [
            {"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "failure"}},
            {"sha": "2222222222222222222222222222222222222222", "committed": "07:20", "checks": {"test": "failure"}}
          ]
        }]
      }]
    }},

  # Rows 9 and 10: CI on the head
  {case: "a running check on the PR head waits for CI",
    want: {"5": ["wait-ci"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"lint": "success", "test": "in_progress"}}]}]}},
  {case: "a PR head pushed five minutes ago with no checks waits for CI, even when committed long before",
    want: {"5": ["wait-ci"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "committed": "06:00", "pushed": "07:55"}]}]}},
  {case: "a PR head with no checks ten minutes after its push is held",
    want: {"5": ["hold", "no checks on bbbbbbb 1200s after its push", "no-checks"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "pushed": "07:40"}]}]}},
  {case: "a check cancelled in one suite and passed by a later run of the same name in another suite counts as passed",
    want: {"5": ["start-verifier"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "pull_requests": [{"number": 50, "opened": "07:10", "check_runs": [
          {"name": "gate", "result": "cancelled", "suite": 1, "workflow": 7, "started": "07:15"},
          {"name": "gate", "result": "success", "suite": 2, "workflow": 7, "started": "07:16"}
        ]}]
      }]
    }},
  {case: "a check cancelled in one suite while a later run of the same name in another suite is running waits for CI",
    want: {"5": ["wait-ci"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "pull_requests": [{"number": 50, "opened": "07:10", "check_runs": [
          {"name": "gate", "result": "cancelled", "suite": 1, "workflow": 7, "started": "07:15"},
          {"name": "gate", "result": "in_progress", "suite": 2, "workflow": 7, "started": "07:16"}
        ]}]
      }]
    }},
  {case: "a cancelled check with no later run of the same name gets an Owner",
    want: {"5": ["start-owner"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "pull_requests": [{"number": 50, "opened": "07:10", "check_runs": [
          {"name": "gate", "result": "cancelled", "suite": 2, "workflow": 7, "started": "07:16"},
          {"name": "lint", "result": "success", "suite": 1, "started": "07:17"}
        ]}]
      }]
    }},
  {case: "a check cancelled in one workflow and passed by a later run of the same name from another workflow gets an Owner",
    want: {"5": ["start-owner"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "pull_requests": [{"number": 50, "opened": "07:10", "check_runs": [
          {"name": "gate", "result": "cancelled", "suite": 1, "workflow": 7, "started": "07:15"},
          {"name": "gate", "result": "success", "suite": 2, "workflow": 8, "started": "07:16"}
        ]}]
      }]
    }},

  # Rows 8 and 11 to 13: the verdict on the head, and re-run requests
  {case: "with the draft state setting off, a success verdict on a draft waits for the merge", mark_ready: false,
    want: {"5": ["wait-merge"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "draft": true, "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "a head that passed its checks with no verdict gets a Verifier",
    want: {"5": ["start-verifier"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]}]}},
  {case: "a 64-digit head of a SHA-256 repository that passed its checks with no verdict gets a Verifier, as a 40-digit head does",
    want: {"5": ["start-verifier"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "head_sha": sha256_head, "opened": "07:10", "checks": {"test": "success"}}]}]}},
  {case: "pending verify statuses on the head are no verdict, so the head still gets a Verifier",
    want: {"5": ["start-verifier"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["pending", "pending", "pending"]}]}]}},
  {case: "a first failure verdict on the head since the latest answer gets an Owner",
    want: {"5": ["start-owner", "failure verdict on bbbbbbb"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:02", "body": "<!-- oe:question -->\nWhich option?"},
          {"by": "OWNER", "at": "07:05", "body": "<!-- oe:answer -->\nA. Keep it"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["failure", "pending"]}]
      }]
    }},
  {case: "a failure verdict on the head when an earlier commit of the PR had one since the latest answer holds the Issue",
    want: {"5": ["hold", "failure verdict on bbbbbbb", "verify-failed"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:02", "body": "<!-- oe:question -->\nWhich option?"},
          {"by": "OWNER", "at": "07:05", "body": "<!-- oe:answer -->\nA. Keep it"}
        ],
        "pull_requests": [{
          "number": 50, "opened": "07:10", "committed": "07:40", "pushed": "07:40", "checks": {"test": "success"},
          "verdicts": [{"state": "failure", "at": "07:50"}],
          "commits": [{"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "success"},
            "verdicts": [{"state": "failure", "at": "07:20"}]}]
        }]
      }]
    }},
  {case: "a failure verdict on an earlier commit committed before the latest answer does not keep the head's first one from getting an Owner",
    want: {"5": ["start-owner"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:25", "body": "<!-- oe:hold -->\nfailure verdict on 1111111"},
          {"by": "OWNER", "at": "07:30", "body": "<!-- oe:answer -->\nFix the timeout"}
        ],
        "pull_requests": [{
          "number": 50, "opened": "07:00", "committed": "07:40", "pushed": "07:40", "checks": {"test": "success"},
          "verdicts": [{"state": "failure", "at": "07:50"}],
          "commits": [{"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "success"},
            "verdicts": [{"state": "failure", "at": "07:20"}]}]
        }]
      }]
    }},
  {case: "after a re-run request the older failure verdict counts as none, and a Verifier marker older than the request neither waits nor holds",
    want: {"5": ["start-verifier"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "body": marker("verifier"; "07:15"; pr50; null),
        "comments": [
          {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
          {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": [{"state": "failure", "at": "07:20"}]}]
      }]
    }},
  {case: "a Verifier started after a re-run request waits for its own verdict instead of taking the older one as its result",
    want: {"5": ["wait-agent"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "body": marker("verifier"; "07:45"; pr50; null),
        "comments": [
          {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
          {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"},
          "verdicts": [{"state": "pending", "at": "07:45"}, {"state": "failure", "at": "07:20"}]}]
      }]
    }},
  {case: "a failure verdict newer than a re-run request since the latest answer holds the Issue",
    want: {"5": ["hold", "failure verdict on bbbbbbb", "verify-failed"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
          {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"},
          "verdicts": [{"state": "failure", "at": "07:50"}, {"state": "pending", "at": "07:45"}, {"state": "failure", "at": "07:20"}]}]
      }]
    }},
  {case: "a re-run request followed by a failed check on the head gets an Owner, not a Verifier",
    want: {"5": ["start-owner", "checks failed on bbbbbbb: test"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
          {"by": "OWNER", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "failure"}, "verdicts": [{"state": "failure", "at": "07:20"}]}]
      }]
    }},
  {case: "a re-run request does not reset the cap of 3 commits with a failed check",
    want: {"5": ["hold", "3 commits of PR #50 had a failed check since the latest answer; still: checks failed on bbbbbbb: test", "repair-cap"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:45", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
          {"by": "OWNER", "at": "07:50", "body": "<!-- oe:rerun -->\nJudge it again"}
        ],
        "pull_requests": [{
          "number": 50, "opened": "07:00", "committed": "07:40", "checks": {"test": "failure"},
          "commits": [
            {"sha": "1111111111111111111111111111111111111111", "committed": "07:10", "checks": {"test": "failure"}},
            {"sha": "3333333333333333333333333333333333333333", "committed": "07:30", "checks": {"lint": "failure"}}
          ]
        }]
      }]
    }},
  {case: "a re-run request from an untrusted author is no record, so the failure verdict still holds the Issue on its hold",
    want: {"5": ["wait-answer"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:30", "body": "<!-- oe:hold -->\nfailure verdict on bbbbbbb"},
          {"by": "NONE", "at": "07:40", "body": "<!-- oe:rerun -->\nJudge it again"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": [{"state": "failure", "at": "07:20"}]}]
      }]
    }},
  {case: "a re-run request after an answer whose Owner pushed nothing replaces the answer, so the head gets a Verifier",
    want: {"5": ["start-verifier"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "body": marker("owner"; "07:32"; null; start_id),
        "comments": [
          {"by": "OWNER", "at": "07:25", "body": "<!-- oe:hold -->\nWhich option?"},
          {"by": "OWNER", "at": "07:30", "body": "<!-- oe:answer -->\nA. Keep it"},
          end_record("07:40"),
          {"by": "OWNER", "at": "07:45", "body": "<!-- oe:hold -->\npr-owner started at 2027-01-15T07:32:00Z, ended at 2027-01-15T07:40:00Z, and gave no result"},
          {"by": "OWNER", "at": "07:50", "body": "<!-- oe:rerun -->\nJudge it again"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
      }]
    }},
  {case: "an answer newer than the re-run request since the head's push gets an Owner",
    want: {"5": ["start-owner", "an answer since the head's push"]},
    github: {
      "issues": [{
        "number": 5,
        "branch": true,
        "comments": [
          {"by": "OWNER", "at": "07:25", "body": "<!-- oe:hold -->\nWhich option?"},
          {"by": "OWNER", "at": "07:30", "body": "<!-- oe:rerun -->\nJudge it again"},
          {"by": "OWNER", "at": "07:35", "body": "<!-- oe:answer -->\nA. Keep it"}
        ],
        "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}}]
      }]
    }},
  {case: "a success verdict on the head waits for the merge",
    want: {"5": ["wait-merge"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success", "pending"]}]}]}},
  {case: "a success verdict on a PR still a draft holds the Issue, and on a PR ready for review waits for the merge, state 1",
    want: {"5": ["hold", "success verdict on bbbbbbb, but PR #50 is still a draft", "verified-draft"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "draft": true, "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "a success verdict on a PR still a draft holds the Issue, and on a PR ready for review waits for the merge, state 2",
    want: {"5": ["wait-merge"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "draft": false, "checks": {"test": "success"}, "verdicts": ["success"]}]}]}},
  {case: "a head that lacks a merged sibling PR is verified, since the engineer updates the branch",
    want: {"5": ["start-verifier"]},
    github: {
      "issues": [
        {"number": 4, "closed": true, "pull_requests": [{"number": 40, "state": "merged", "opened": "07:05", "merged": "07:30"}]},
        {"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "missing_merges": [40]}]}
      ]
    }},

  # A PR that moved during the read, and reads GitHub cuts short
  {case: "more review threads than one read holds are unreadable at every retry, instead of missing engineer input",
    want: {"5": ["error: [permanent] PR #50 has more review threads than one read holds"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "verdicts": ["success"], "older_threads": 100}]}]}},
  {case: "an open PR whose head the read shows as missing is unreadable, which a retry can clear",
    want: {"5": ["error: PR #50 head unreadable"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "no_head_ref": true}]}]}},
  {case: "a check of a type oe does not know on the PR head is unreadable at every retry",
    want: {"5": ["error: [permanent] unknown check type FutureCheck"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "check_runs": [
      {"name": "gate", "result": "success", "suite": 2, "started": "07:16", "type": "FutureCheck"}]}]}]}},
  {case: "a push during the read leaves only its Issue to be read again",
    want: {"5": ["read-again"], "6": ["start-owner"]},
    github: {
      "issues": [
        {"number": 5, "branch": true, "pull_requests": [{"number": 50, "opened": "07:10", "checks": {"test": "success"}, "pushed_during_read": true}]},
        {"number": 6}
      ]
    }},
  {case: "older PRs left out of the read do not fail it, and the newest one decides the action",
    want: {"5": ["start-verifier"]},
    github: {"issues": [{"number": 5, "branch": true, "pull_requests": [{"number": 15, "opened": "07:10", "checks": {"test": "success"}}], "older_pull_requests": 100}]}},

  # Requests, which oe question --request writes
  {case: "a request newer than the push of the PR's head gets an Owner",
    want: {"5": ["start-owner"]}, github: requested([request("07:30")])},
  {case: "a request older than the push of the PR's head starts no Owner",
    want: {"5": ["start-verifier"]}, github: requested([request("07:05")])},
  {case: "a request from an untrusted author is ignored",
    want: {"5": ["start-verifier"]}, github: requested([request("07:30") + {by: "NONE"}])},
  {case: "an Owner's question followed by a request still waits on the person",
    want: {"5": ["wait-answer"]}, github: requested([{by: "OWNER", at: "07:30", body: "<!-- oe:question -->\nDecision: x"}, request("07:40")])},
  {case: "a request newer than a live working marker neither ends it nor starts an Owner",
    want: {"5": ["wait-agent"]}, github: (requested([request("07:40")]) | .issues[0].body = marker("owner"; "07:20"; null; null))},
  {case: "a re-run request newer than a request withdraws it, so the head gets a Verifier and no Owner",
    want: {"5": ["start-verifier"]},
    github: requested([request("07:30"), {by: "OWNER", at: "07:40", body: "<!-- oe:question -->\nDecision: x"}, rerun("07:50")])},
  (([[], "hold"], [[request("07:50")], "start-owner"]) as [$requests, $action]
    | {case: "a failure verdict newer than a re-run request, with \($requests | length) requests after that, gives \($action)",
      want: {"5": [$action]},
      github: {issues: [{number: 5, branch: true, comments: ([{by: "OWNER", at: "07:30", body: "<!-- oe:hold -->\nfailure verdict"}, rerun("07:40")] + $requests),
        pull_requests: [{number: 50, opened: "07:10", pushed: "07:52", checks: {test: "success"}, verdicts: [{state: "failure", at: "07:55"}]}]}]}},
    {case: "3 commits with a failed check, with \($requests | length) requests after them, give \($action)",
      want: {"5": [$action]},
      github: {issues: [{number: 5, branch: true, comments: $requests,
        pull_requests: [{number: 50, opened: "07:00", committed: "07:40", pushed: "07:40", checks: {test: "failure"},
          commits: [{sha: "1111111111111111111111111111111111111111", committed: "07:10", checks: {test: "failure"}},
            {sha: "3333333333333333333333333333333333333333", committed: "07:30", checks: {lint: "failure"}}]}]}]}}),
  # test-oe-request.bats asks oe question for a request on the same Issues, so the two commands read a marker and a wait alike.
  {case: "an Issue waits on the person, is held by a live marker, or is free after the marker's result",
    want: {"5": ["wait-answer"], "6": ["wait-agent"], "7": ["start-verifier"], "8": ["wait-merge"], "9": ["wait-agent"]},
    github: $request_issues},

  # Whose records count, which test-oe-answer.bats checks for pr-owner's read of the same comments
  ((["OWNER", "wait-answer"], ["MEMBER", "wait-answer"], ["COLLABORATOR", "wait-answer"], ["CONTRIBUTOR", "start-owner"], ["NONE", "start-owner"]) as [$by, $action]
    | {case: "a hold by an author with the association \($by) gives \($action)",
      want: {"5": [$action]}, github: {issues: [{number: 5, branch: true, comments: [{by: $by, at: "07:30", body: "<!-- oe:hold -->\nPR #50 was closed without merging"}]}]}}),
  ((["example", "Bot", "wait-answer"], ["example", "User", "start-owner"]) as [$login, $type, $action]
    | {case: "with the bot example, a hold by \($login), a \($type), gives \($action)", bot: "example",
      want: {"5": [$action]},
      github: {issues: [{number: 5, branch: true,
        comments: [{by: "NONE", login: $login, type: $type, at: "07:30", body: "<!-- oe:hold -->\nPR #50 was closed without merging"}]}]}});

# The verdicts and push times of the open pull requests of $state, read as oe-ready.sh reads them.
def head_facts($state):
  def verdicts($sha): [fake_github($state; "statuses"; $sha) | verdict_lines | split("\t") | {state: .[0], at: .[1]}];
  {pr_heads: ([fake_github($state; "pulls"; "")[] | select(.head.repo.full_name == "o/r") | .head as $head
      | {key: $head.sha, value: {verdicts: verdicts($head.sha),
          pushed: ([fake_github($state; "activity"; $head.ref) | pushed_epoch($head.sha)] | first)}}] | from_entries),
    marker_heads: ([$state.issues[].pull_requests[]?.commits[]?.sha | {key: ., value: {verdicts: verdicts(.)}}] | from_entries)};

# What is wrong with one case, one line for each Issue whose line does not start as wanted, and nothing for a case that holds.
def differences:
  . as $case
  | (head_facts(.github) + {bot: (.bot // ""), mark_ready: (.mark_ready != false)}) as $settings
  | (.want | to_entries[]) as $want
  # Everything the rules print is collected, so an Issue with no line, two lines, or another Issue's line differs from its one wanted line.
  | (try (if $want.key == "Epic" then [fake_github($case.github; "epic"; "") | epic($settings)] | first
      else [fake_github($case.github; "issue"; $want.key) | decide($settings) | split("\t")]
        | if length == 1 and .[0][0] == $want.key then .[0][1:] else . end end)
    catch ["error: \(.)"]) as $got
  | select($got[:$want.value | length] != $want.value)
  | "\($case.case)\n  \($want.key) wants \($want.value | tojson)\n  \($want.key) gives \($got | tojson)";

[cases] as $cases
| ([$cases[] | differences]) as $differences
| $differences[], "\($cases | length) cases, \($differences | length) differ"
