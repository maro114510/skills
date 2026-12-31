# Builds what GitHub returns for Verification Issue 9 of o/r, and the parts of it that a test changes.

def url($n): "https://github.com/o/r/issues/\($n)";

# An Issue that blocks the Verification Issue, in state $state: open, or its close reason, with body $body.
def blocker($n; $state; $body):
  {number: $n, url: url($n), body: $body}
  + (if $state == "open" then {state: "OPEN", stateReason: null} else {state: "CLOSED", stateReason: $state} end);
def blocker($n; $state): blocker($n; $state; "Add greet");
def repair($n; $state): blocker($n; $state; "## Observed instead\n\nnothing\n\n<!-- feature-verify:repair -->");

# An open Issue whose author's association is $association and whose body marks it as the one that writes the guide.
def guide_issue($n; $association):
  {number: $n, html_url: url($n), author_association: $association, body: "Write it\n\n<!-- feature-verify:guide -->"};

def two_behaviors: "## Expected behavior\n\n- `greet Ann` prints `Hello, Ann`\n- `greet` alone exits 2";

# How GitHub shows that body.
def two_behaviors_html: "<h2>Expected behavior</h2>\n<ul>\n<li><code class=\"notranslate\">greet Ann</code> prints <code class=\"notranslate\">Hello, Ann</code></li>\n<li><code class=\"notranslate\">greet</code> alone exits 2</li>\n</ul>";

# The response, where $change replaces fields of the Issue, and blockers holds the Issues that block it.
def response($change):
  ({blockers: [blocker(3; "COMPLETED")], more_blockers: 0, owner: {__typename: "User", login: "o"}} + $change) as $c
  | {data: {viewer: {login: "me"}, repository: {
      owner: $c.owner, defaultBranchRef: {name: "main"},
      issue: ({url: url(9), state: "OPEN", body: two_behaviors, bodyHTML: two_behaviors_html, parent: null, author: {__typename: "User", login: "writer"}}
        + ($c | del(.blockers, .more_blockers, .owner))
        + {blockedBy: {totalCount: (($c.blockers | length) + $c.more_blockers), nodes: $c.blockers}})}}};
