# The state of the fake GitHub for tests/github-shapes.sh, in the form fake-github.jq reads.
# It holds the items the script reads on the real GitHub, by the same numbers, with every field filled that a finished item can fill.
# Values differ from the real ones on purpose: only shapes are compared.

def sha($digit): $digit * 40;
def check_run: {name: "ci", result: "success", suite: 1, started: "07:20", workflow: 1};
# A pull request whose head holds both kinds of check.
def checked: . + {check_runs: [check_run], statuses: {review: "success"}};

{issues: [
  {number: 326, closed: true},
  {number: 328, closed: true, blocked_by: [{number: 326, state: "completed"}, {number: 327, state: "not_planned"}]},
  {number: 1223, closed: true, body: "Text", comments: [{by: "OWNER", at: "07:30", body: "Text", login: "me"}],
    pull_requests: [{number: 1303, state: "merged", opened: "07:10", merged: "07:50",
      commits: [range(4) | {sha: sha("\(. + 5)"), committed: "07:00"} | checked],
      reviews: [{by: "OWNER", at: "07:30", body: "Text"}], approvals: [{by: "OWNER"}],
      threads: [{comments: [{by: "OWNER", at: "07:30", body: "Text", login: "me"}]}]} | checked]},
  {number: 1176, closed: true,
    pull_requests: [{number: 1190, state: "merged", opened: "07:10", merged: "07:50",
      commits: [range(25) | {sha: sha("\(. % 10)"), committed: "07:00"} | checked]} | checked]},
  # Open, because the fake lists the pushes and the commit of an open pull request only.
  {number: 1051, closed: true,
    pull_requests: [{number: 1109, opened: "07:10", body: "Text", verdicts: [{state: "success", at: "07:20", description: "Text"}]}]}
]}
