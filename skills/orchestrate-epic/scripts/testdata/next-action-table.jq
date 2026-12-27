# The next-action table in docs/design/orchestrate-epic.md as rules of its own, and every combination of facts to check next_action with.
# test-oe-next-action.bats puts the limits and the program in front of this file.

# The error of a head that moved during the read.
def moved: "PR #50 changed during the read";

# expected gives the first row whose state matches the facts, in the table's order.
# Each rule is written from the table, never from next_action, so a changed row is one edit here.
# A repair signal is a line of .repairs, which issue_state fills; row 8 asks only whether one is present.
def row($row; state; action): select(state) | {row: $row, action: action};
def expected:
  first(
    row("1"; .closed; "done"),
    row("2"; .wait != null; "wait-answer"),
    row("3"; .pr_closed or .pr_merged; "hold"),
    row("4"; .dropped != []; "hold"),
    row("5"; .waiting_on != []; "wait-dependencies"),
    row("before 6, the PR moved during the read"; .head.unreadable == moved; "read-again"),
    row("before 6, the read failed"; .head.unreadable != null; "error: \(.head.unreadable)"),
    row("6"; .working.state == "live"; "wait-agent"),
    row("7"; .working.state == "ended" or .working.state == "expired"; "hold"),
    row("8"; .repairs != []; if .failed_commits >= repair_cap then "hold" else "start-owner" end),
    row("9"; .head.ci == "pending" or (.head.ci == "none" and .head.age < no_checks_grace); "wait-ci"),
    row("10"; .head.ci == "none"; "hold"),
    row("11"; .head.verdict == "none"; "start-verifier"),
    row("12"; .head.verdict == "failure" or .head.verdict == "error" or (.head.verdict == "success" and .head.draft); "hold"),
    row("13"; .head.verdict == "success" and (.head.draft | not); "wait-merge"),
    row("none"; true; "no row matches")
  );

# The facts of the PR, in the shape issue_state gives them. A combination GitHub cannot produce is left out for the reason beside it.
def pull_request:
  # With no PR there is no head and no commit, and the missing PR is itself a repair signal.
  {pr: null, pr_closed: false, pr_merged: false, head: null, failed_commits: 0, repairs: ["no PR yet"]},
  # issue_state reads a head, its commits, and its repair signals only from an open PR, and a PR has one state, so it is never both closed without merging and merged.
  ({pr: 50, pr_closed: true, pr_merged: false}, {pr: 50, pr_closed: false, pr_merged: true}
    | . + {head: null, failed_commits: 0, repairs: []}),
  # An open PR always has a head, because GitHub closes a PR whose branch is deleted.
  ({pr: 50, pr_closed: false, pr_merged: false}
    + ( # A head that could not be read gives no commits and no repair signals.
        {head: {unreadable: (moved, "PR #50 has more review threads than one read holds")}, failed_commits: 0, repairs: []},
        ({head: {
            sha: "abc1234",
            ci: ("pending", "none", "passed", "failed"),
            ci_detail: "",
            age: (no_checks_grace - 1, no_checks_grace, no_checks_grace + 1),
            verdict: ("none", "success", "failure", "error"),
            draft: (false, true)
          }}
          | . + {failed_commits: (repair_cap - 1, repair_cap, repair_cap + 1)}
          # A failed check on the head is itself a repair signal, so it never comes without one.
          | . + {repairs: (if .head.ci == "failed" then ["checks failed"] else [], ["conflicts with its base"] end)})));

def combinations:
  {number: 5, closed: (false, true)}
  + {wait: (null, {kind: ("hold", "question"), url: "https://example.com/1", text: "Which one?"})}
  + {dropped: ([], ["dependency #3 closed as not_planned"])}
  + {waiting_on: ([], ["#4 open"])}
  + {working: (null, {state: ("live", "ended", "expired"), role: ("owner", "verifier"), at: "2027-01-15T02:00:00Z", ended: "2027-01-15T03:00:00Z"})}
  + pull_request;

def actual: try (next_action | split("\t")[1]) catch "error: \(.)";

# Prints how many combinations were compared and how many differ, then the first 10 that differ.
def compare:
  reduce combinations as $facts ({compared: 0, differ: 0, shown: []};
    ($facts | expected) as $want
    | ($facts | actual) as $got
    | .compared += 1
    | if $got == $want.action then .
      else .differ += 1
        | if .differ > 10 then .
          else .shown += ["facts: \($facts | tojson)\n  expected: \($want.action), from row \($want.row)\n  actual: \($got)"] end
      end)
  | "compared \(.compared) combinations, \(.differ) differ", .shown[];
compare
