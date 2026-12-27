# The hold questions: what the person decides for each cause of a hold, and the options they have.
# oe hold writes a question from this table, oe ready says which options hold and shows the question again, and oe question records the option chosen,
# so an option's letter and meaning are the same everywhere, and no text read from GitHub becomes an option.
# A subcommand puts this file in front of its own jq program, after oe-marker.jq, oe-facts.jq, and a definition of verify_context.
# oe hold, which only writes a question, defines verify_context and the epoch and dropped of those files as stubs instead.
#
# | Cause | next-action row | Fact the hold keeps |
# |---|---|---|
# | pr-closed | 3 | closed, the PR's number |
# | pr-merged | 3 | pr, the PR's number, on the hidden line of its own that merged_pr in oe-facts.jq reads |
# | dependency-dropped | 4 | dependencies, the numbers of every dependency, joined by commas |
# | owner-no-result | 7 | None |
# | verifier-no-result | 7 | head, the SHA of the PR's head |
# | repair-cap | 8 | None |
# | no-checks | 10 | head |
# | verify-failed | 12 | head |
# | verified-draft | 12 | head |
#
# | Need of an option | Offered when | Recorded as | Recorded when |
# |---|---|---|---|
# | answer | Always | Answer | Always |
# | start-over | The Issue branch exists | Answer | The branch is gone |
# | continue-merged | Always | Answer | The branch is gone, or its head is not the merged PR's |
# | reopen | The closed PR can be reopened, which GitHub allows only while its branch exists | Answer | That PR is open |
# | new-pr | The Issue's PR is an open one that opened after the merge | Answer | It is still the PR the question showed |
# | replace-dependency | Always | Answer | No dependency is dropped, and one is there that the hold did not list |
# | remove-dependency | Always | Answer | No dependency is dropped |
# | rerun | A re-run request is eligible, as oe question's header says | Re-run request | The head is still the hold's and the request is eligible |
# | rerun-checks | As rerun | Re-run request | As rerun, and the head has a check |
# | person | Always | Nothing | Never, because the person closes the Issue or takes over the work on GitHub |
#
# An open PR keeps the merged one from being the Issue's PR, so new-pr never holds when the hold is written: oe ready adds it to the question while the hold is open.

def hold_table:
  {goal: {en: "finish this Issue with a pull request an engineer merges.", ja: "このIssueを、エンジニアがマージするPRで完了する"},
   start_over: {need: "start-over",
     en: ["Start over", "Delete the Issue branch on GitHub, then confirm here; an agent starts the work again."],
     ja: ["最初からやり直す", "GitHubでIssueのブランチを削除し、ここで知らせる。エージェントが作業をやり直す"]},
   judge_again: {need: "rerun",
     en: ["Judge the same revision again", "A new agent checks the same commit; the code stays as it is."],
     ja: ["同じリビジョンをもう一度判定する", "新しいエージェントが同じコミットを検証する。コードは変わらない"]},
   take_over_pr: {need: "person",
     en: ["Take over the PR", "You finish it on GitHub; nothing is recorded, and no agent starts."],
     ja: ["PRを引き取る", "自分でGitHub上で仕上げる。何も記録されず、エージェントは動かない"]}} as $shared
  | {goal: $shared.goal, causes: {
    "pr-closed": {fact: "closed",
      decision: {en: "The pull request closed without merging: should work on this Issue continue?", ja: "PRがマージされずに閉じられました。このIssueの作業を続けますか"},
      stage: {en: "the Issue branch still holds the work.", ja: "作業はIssueのブランチに残っている"},
      options: {
        A: $shared.start_over,
        B: {need: "person",
          en: ["Stop work", "Close the Issue as not planned; Issues that depend on it are then held."],
          ja: ["作業をやめる", "Issueをnot plannedで閉じる。依存するIssueは判断待ちになる"]},
        C: {need: "reopen",
          en: ["Continue the existing PR", "Reopen that PR on GitHub, then confirm here; an agent continues on it."],
          ja: ["既存のPRを続ける", "GitHubでそのPRを再オープンし、ここで知らせる。エージェントが続きを行う"]}}},
    "pr-merged": {fact: "pr",
      decision: {en: "The pull request merged and the Issue is still open: did the merge complete it?", ja: "PRはマージ済みですが、Issueが開いたままです。このマージでIssueは完了しましたか"},
      stage: {en: "the merged work is on the base branch.", ja: "マージした作業はベースブランチに入っている"},
      options: {
        A: {need: "person",
          en: ["Close the completed Issue", "Close it on GitHub; Issues that depend on it can then start."],
          ja: ["完了したIssueを閉じる", "GitHubでIssueを閉じる。依存するIssueが始められる"]},
        B: {need: "continue-merged",
          en: ["Continue the remaining work", "Delete the Issue branch if it is still at the merged PR's head, then confirm here."],
          ja: ["残りの作業を続ける", "IssueのブランチがマージしたPRのheadのままなら削除し、ここで知らせる"]},
        C: {need: "new-pr",
          en: ["Continue on the new PR", "An agent continues on that PR, with any guidance you give."],
          ja: ["新しいPRで続ける", "エージェントが、伝えた方針に沿ってそのPRの続きを行う"]}}},
    "dependency-dropped": {fact: "dependencies",
      decision: {en: "A dependency closed without being completed: how should this Issue go on?", ja: "依存先が完了しないまま閉じられました。このIssueをどう進めますか"},
      stage: {en: "work waits for the Issues this one depends on.", ja: "依存するIssueの完了を待っている"},
      options: {
        A: {need: "replace-dependency",
          en: ["Replace the dropped dependency", "On GitHub, swap it for the Issue that will finish the prerequisite, then confirm here."],
          ja: ["閉じられた依存先を置き換える", "GitHubで、前提を完了させる別のIssueに差し替え、ここで知らせる"]},
        B: {need: "remove-dependency",
          en: ["Remove the dropped dependency", "On GitHub, remove it if the prerequisite is no longer needed, then confirm here."],
          ja: ["閉じられた依存先を外す", "前提が不要なら、GitHubで依存関係から外し、ここで知らせる"]}}},
    "owner-no-result": {fact: null,
      decision: {en: "The agent implementing this Issue gave no result: who should continue the work?", ja: "実装エージェントが結果を残さずに終わりました。誰が作業を続けますか"},
      stage: {en: "an agent was implementing or repairing the work.", ja: "エージェントが実装か修正をしていた"},
      options: {
        A: {need: "answer",
          en: ["Ask an Owner to try again", "A new agent continues the work, with any guidance you give."],
          ja: ["実装エージェントにもう一度任せる", "新しいエージェントが、伝えた方針に沿って作業を続ける"]},
        B: $shared.start_over,
        C: {need: "person",
          en: ["Take over the Issue", "You do the work on GitHub; nothing is recorded, and no agent starts."],
          ja: ["Issueを引き取る", "自分でGitHub上で作業する。何も記録されず、エージェントは動かない"]}}},
    "verifier-no-result": {fact: "head",
      decision: {en: "The agent checking the pull request gave no result: how should verification finish?", ja: "検証エージェントが結果を残さずに終わりました。検証をどう終えますか"},
      stage: {en: "an agent was checking the pull request against the Issue.", ja: "エージェントがPRをIssueの基準で検証していた"},
      options: {
        A: {need: "answer",
          en: ["Have an Owner investigate or change the work", "An implementing agent looks into it, with any guidance you give."],
          ja: ["実装エージェントに調査か修正を任せる", "実装エージェントが、伝えた方針に沿って対応する"]},
        B: $shared.judge_again,
        C: $shared.take_over_pr}},
    "repair-cap": {fact: null,
      decision: {en: "Checks keep failing after repairs: who should repair the pull request, or should work start over?", ja: "修正してもチェックが失敗し続けています。誰がPRを直しますか。それともやり直しますか"},
      stage: {en: "agents have already tried to repair the failed checks.", ja: "失敗したチェックをエージェントがすでに修正しようとした"},
      options: {
        A: {need: "answer",
          en: ["Authorize another repair", "An agent repairs it again; failed commits are counted from this answer on."],
          ja: ["もう一度の修正を認める", "エージェントが再び直す。失敗したコミットはこの回答から数え直す"]},
        B: $shared.start_over,
        C: $shared.take_over_pr}},
    "no-checks": {fact: "head",
      decision: {en: "No checks ran on the pull request: who should address the missing checks?", ja: "PRでチェックが動いていません。誰が対応しますか"},
      stage: {en: "the pull request is pushed and waits for its checks.", ja: "PRはプッシュ済みで、チェックを待っている"},
      options: {
        A: {need: "answer",
          en: ["Have an Owner investigate the missing checks", "An implementing agent looks into it, with any guidance you give."],
          ja: ["実装エージェントにチェックが動かない原因の調査を任せる", "実装エージェントが、伝えた方針に沿って対応する"]},
        B: {need: "rerun-checks",
          en: ["Restore the checks on GitHub and have the same revision judged", "Get checks to run on the same commit, then confirm here; an agent judges it."],
          ja: ["GitHubでチェックを復旧し、同じリビジョンを判定させる", "同じコミットでチェックを動かし、ここで知らせる。エージェントが判定する"]},
        C: $shared.take_over_pr}},
    "verify-failed": {fact: "head",
      decision: {en: "Verification of the pull request failed: how should the failure be addressed?", ja: "PRの検証が失敗しました。どう対応しますか"},
      stage: {en: "the checks are done, and an agent judged the pull request.", ja: "チェックは終わり、エージェントがPRを判定した"},
      options: {
        A: {need: "answer",
          en: ["Have an Owner address the failed criteria", "An implementing agent repairs the PR, with any guidance you give."],
          ja: ["実装エージェントに満たせなかった基準への対応を任せる", "実装エージェントが、伝えた方針に沿ってPRを直す"]},
        B: $shared.judge_again,
        C: $shared.take_over_pr}},
    "verified-draft": {fact: "head",
      decision: {en: "Verification succeeded, but the pull request is still a draft: how should it proceed?", ja: "検証は成功しましたが、PRはドラフトのままです。どう進めますか"},
      stage: {en: "the checks passed, and an agent judged the pull request.", ja: "チェックは通り、エージェントがPRを判定した"},
      options: {
        A: {need: "answer",
          en: ["Have an Owner address remaining work", "An implementing agent continues on the PR, with any guidance you give."],
          ja: ["実装エージェントに残りの作業を任せる", "実装エージェントが、伝えた方針に沿ってPRの続きを行う"]},
        B: $shared.judge_again,
        C: {need: "person",
          en: ["Take over the draft", "You can mark it ready and merge it by hand; nothing is recorded."],
          ja: ["ドラフトを引き取る", "自分でready for reviewにしてマージできる。何も記録されない"]}}}
  }};

# The label of the option $letter of the cause $cause in the language $lang, naming the new PR $new_pr when the option is about it.
def option_label($cause; $letter; $lang; $new_pr):
  hold_table.causes[$cause].options[$letter]
  | "\($letter). \(.[$lang][0])" + (if .need == "new-pr" then " #\($new_pr)" else "" end);

# The option $letter as the question holds it: its label, and an indented line on its effect.
def option_lines($cause; $letter; $lang; $new_pr):
  "- " + option_label($cause; $letter; $lang; $new_pr) + "\n  - " + hold_table.causes[$cause].options[$letter][$lang][1];

# The question of a hold of the cause $cause with the options $letters, a string such as AB, in the decision, context, and option format of skills/shared/question.md.
# The reason quotes check names from GitHub, so it stays on one line, inside a context bullet, where it reads as neither a part nor an option.
def hold_question($cause; $letters; $lang; $reason):
  hold_table as $table
  | $table.causes[$cause] as $c
  | (if $lang == "ja" then {decision: "判断: ", context: "背景:", goal: "目的: ", stage: "段階: ", why: "今聞く理由: ", options: "選択肢:"}
     else {decision: "Decision: ", context: "Context:", goal: "Goal: ", stage: "Stage: ", why: "Why now: ", options: "Options:"} end) as $label
  | [$label.decision + $c.decision[$lang], "",
     $label.context, "- " + $label.goal + $table.goal[$lang], "- " + $label.stage + $c.stage[$lang],
     "- " + $label.why + ($reason | gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "")), "",
     $label.options, ($letters | split("")[] | option_lines($cause; .; $lang; null))]
  | join("\n");

# What a hold record written by oe hold holds, from its body, a string, or null when it has no cause this table knows, as a hold written before the question format.
#
# | Field | Value |
# |---|---|
# | cause | The cause of the hold |
# | pr, closed, head, dependencies | The fact its cause keeps, as a string |
# | lang | The language of its question |
# | letters | The letters of the options its question holds |
def hold_record:
  gsub("\r"; "") | split("\n") as $lines
  | ([range(1; $lines | length) | select($lines[.] | test("^<!-- .* -->$") | not)] | first // ($lines | length)) as $end
  | ([$lines[1:$end][] | scan("(?<= )([a-z]+)=([^ ]+)") | {key: .[0], value: .[1]}] | from_entries) as $fields
  | if ($fields.cause // "") as $cause | hold_table.causes | has($cause) | not then null
    else {cause: $fields.cause, pr: $fields.pr, closed: $fields.closed, head: $fields.head, dependencies: $fields.dependencies,
      lang: (if any($lines[]; startswith("判断: ")) then "ja" else "en" end),
      letters: [$lines[$end:][] | capture("^- (?<letter>[A-D])\\. ") | .letter]} end;

# The facts of an Issue that its hold's options depend on, read by option_offered, option_gone, and option_refusal from $f.
#
# | Field | Value |
# |---|---|
# | branch_head, prs, pr | As issue_pulls in oe-facts.jq gives them |
# | dependencies | Each dependency, with number, state, and stateReason |
# | rerun_head | The head of the Issue's open PR when a re-run request is eligible, or null; only oe ready gives it, because oe question checks the request itself |
# | rerun_unknown | Whether the read could not tell rerun_head |
# $hold is what hold_record gives.
def pr_numbered($f; $number): first($f.prs[] | select((.number | tostring) == $number)) // null;
def has_checks: any((.headRef.target.statusCheckRollup.contexts.nodes // [])[]; .__typename != "StatusContext" or .context != verify_context);

# The number of the open PR that new-pr continues on, or null when there is none.
def new_pr($hold; $f):
  pr_numbered($f; $hold.pr) as $merged
  | if $f.pr.state == "OPEN" and $merged.mergedAt != null and ($f.pr.createdAt | epoch) > ($merged.mergedAt | epoch) then $f.pr.number else null end;

# The letter of the option about the new PR when the cause has one and it holds now, or null.
def new_option($hold; $f):
  if new_pr($hold; $f) == null then null
  else first(hold_table.causes[$hold.cause].options | to_entries[] | select(.value.need == "new-pr") | .key) // null end;

# Whether oe ready offers the option $letter when the hold is written.
def option_offered($hold; $letter; $f):
  hold_table.causes[$hold.cause].options[$letter].need
  | if . == "start-over" then $f.branch_head != null
    elif . == "reopen" then pr_numbered($f; $hold.closed).viewerCanReopen == true
    elif . == "new-pr" then new_pr($hold; $f) != null
    elif . == "rerun" or . == "rerun-checks" then $f.rerun_head != null
    else true end;

# Whether an option that the hold's question holds can no longer be chosen.
# An option whose change the person has made, such as a deleted branch, is still there to confirm.
def option_gone($hold; $letter; $f):
  hold_table.causes[$hold.cause].options[$letter].need
  | if . == "reopen" then pr_numbered($f; $hold.closed) | .state != "OPEN" and .viewerCanReopen != true
    elif . == "rerun" or . == "rerun-checks" then $f.rerun_unknown != true and $f.rerun_head != $hold.head
    else false end;

# Why the option $letter cannot be recorded now, or null when it can. $new_pr is the PR number the shown question named, or an empty string.
# Whether a re-run request is eligible is left to oe question, which checks every re-run request the same way.
def option_refusal($hold; $letter; $new_pr; $f):
  def still_dropped: any($f.dependencies[]; dropped);
  hold_table.causes[$hold.cause].options[$letter].need
  | if . == "start-over" and $f.branch_head != null then "the Issue branch still exists; delete it on GitHub first"
    elif . == "continue-merged" and $f.branch_head != null and $f.branch_head == pr_numbered($f; $hold.pr).headRefOid
    then "the Issue branch is still at the head of merged PR #\($hold.pr); delete it on GitHub first"
    elif . == "reopen" and pr_numbered($f; $hold.closed).state != "OPEN" then "PR #\($hold.closed) is not open; reopen it on GitHub first"
    elif . == "new-pr" and (new_pr($hold; $f) | tostring) != $new_pr then "PR #\($new_pr) is no longer the Issue's open PR"
    elif (. == "replace-dependency" or . == "remove-dependency") and still_dropped
    then "the Issue still depends on an Issue closed without being completed; change its dependencies on GitHub first"
    elif . == "replace-dependency" and all($f.dependencies[]; (.number | tostring) as $n | ($hold.dependencies // "") | split(",") | any(. == $n))
    then "the Issue has no new dependency since the hold; add the replacement on GitHub first, or remove the dropped one if it needs none"
    elif (. == "rerun" or . == "rerun-checks") and ($f.pr.state != "OPEN" or $f.pr.headRefOid != $hold.head)
    then "the PR's head is no longer the one this hold is about"
    elif . == "rerun-checks" and ($f.pr | has_checks | not) then "no checks have appeared on the PR's head; restore them on GitHub first"
    else null end;

# The arguments oe hold takes for the hold $hold, whose letters are not decided yet.
def hold_arguments($hold; $f):
  [hold_table.causes[$hold.cause].options | keys[] | select(. as $letter | option_offered($hold; $letter; $f))] as $letters
  | "--cause \($hold.cause) --options \($letters | join(""))"
    + ({pr: "merged-pr", closed: "closed-pr", head: "head", dependencies: "dependencies"} as $flags
      | hold_table.causes[$hold.cause].fact as $fact
      | if $fact == null or $hold[$fact] == null then "" else " --\($flags[$fact]) \($hold[$fact])" end);

# The question of an open hold as oe ready shows it: $text, the stored one, then the new PR's option when it holds now, and the letters that can no longer be chosen.
def shown_hold($hold; $text; $f):
  ([$hold.letters[] | select(option_gone($hold; .; $f))] | join(", ")) as $gone
  | $text
    + (if new_option($hold; $f) == null then "" else "\n" + option_lines($hold.cause; new_option($hold; $f); $hold.lang; new_pr($hold; $f)) end)
    + (if $gone == "" then "" elif $hold.lang == "ja" then "\n選べなくなった選択肢: \($gone)" else "\nNo longer available: \($gone)." end);
