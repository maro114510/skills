# Cases of the rules in create-issues.jq, which test-create-issues.bats puts in front of this file, so one jq start decides them all.
# Each case is {name, got, want}, where got collects all output of the rule.

def marker: "<!-- created-by: create-github-issues -->";
def bullets($count): [range($count) | "- item \(.)"] | join("\n");
def leaf($requirements; $verification):
  "## Background\n\nWhy.\n\n## Requirements\n\n\($requirements)\n\n## Acceptance Criteria\n\n### Target State\nDone.\n\n### Verification\n\n\($verification)\n\n\(marker)\n";
def good_leaf: leaf(bullets(5); bullets(5) + "\n\nThe plan holds the full list.");
def diagram($label): "## Plan\n\n```mermaid\nflowchart LR\n  T1[\"\($label)\"] --> T2[\"{{T2}} b\"]\n```\n\n\(marker)\n";
def epic: {id: "Epic", body: diagram("{{T1}} a #quot;b#quot;")};
def unplaced: "it has no place in the order, because its blockers form a cycle or are not in the plan";
def behavior($text): "## Expected behavior\n\n\($text)\n\n\(marker)\n";

def plan($issues): {issues: [$issues[] | {title: "title of \(.id)", body: good_leaf} + .]} | prepared;
def rejects($name; $issues; $want): {name: $name, got: [plan($issues) | problems], want: $want};
def rejects_body($name; $body; $want): rejects($name; [{id: "T1", body: $body}]; $want);

# A state in which the ids of $failed were not created, and the others are numbered from 101 in creation order.
def after($issues; $failed):
  plan($issues) | .issues |= [to_entries[] | .key as $key | .value
    | if .id | IN($failed[]) then .error = "HTTP 422" else .url = "https://github.com/o/r/issues/\(101 + $key)" end];
def progress_of($issues; $failed; $id): after($issues; $failed) | (entry($id) |= del(.url)) | [progress($id)];
def on_github($blockers; $parent; $children):
  {id: "I_1", parent: (if $parent then {number: $parent} else null end), blockedBy: {nodes: [$blockers[] | {number: .}]},
   subIssues: {nodes: [$children[] | {id: "I_\(.)", number: .}]}};

[
rejects("an Epic with a quoted title, its children, a person Issue, and full lists pass";
  [epic, {id: "T1"}, {id: "T2", blocked_by: ["T1"]}, {id: "P1", blocked_by: ["T1", "T2"]}]; []),
rejects("a container, its children, and a Verification Issue pass";
  [{id: "T1", body: "| 1 | {{T1.1}} |\n| 2 | {{T1.2}} | {{T1.1}} |\n"}, {id: "T1.1"}, {id: "T1.2", blocked_by: ["T1.1"]},
   {id: "V1", blocked_by: ["T1.1", "T1.2"], body: behavior("- `greet` prints:\n  ```\n  # list\n  ```\n\n- second")}]; []),
rejects_body("list items in a code block and of another section are not counted";
  leaf(bullets(5) + "\n\n```\n" + bullets(3) + "\n## Requirements\n```"; "None."); []),

rejects("ids and titles"; [{id: "T1"}, {id: "T1", title: null}, {id: "X1", title: "a\nb"}];
  ["T1: the id is used 2 times", "X1: the id is not Epic, Tn, Tn.m, Pn, or Vn", "X1: its title is not one line", "T1: its title is not one line"]),
rejects("a grandchild without its container"; [{id: "T3.1"}]; ["T3.1: T3 is not in the plan"]),
rejects("blockers that no relation may name";
  [{id: "T1", body: "{{T1.1}}"}, {id: "T1.1", blocked_by: ["T2"]}, {id: "T2"}, {id: "T3", blocked_by: ["T1.1"]}, {id: "P1", blocked_by: ["P2"]}, {id: "P2"}];
  ["T3: it cannot be blocked by T1.1", "T1.1: it cannot be blocked by T2", "P1: it cannot be blocked by P2"]),
rejects("a cycle and an unknown blocker"; [{id: "T1", blocked_by: ["T2"]}, {id: "T2", blocked_by: ["T1"]}, {id: "T3", blocked_by: ["T9"]}];
  ["T1: \(unplaced)", "T2: \(unplaced)", "T3: it cannot be blocked by T9", "T3: \(unplaced)"]),
rejects("a Verification Issue under an Epic"; [{id: "Epic", body: ""}, {id: "V1", body: behavior("- a")}];
  ["V1: an Epic has no Verification Issue"]),
(("Built by a new parser.\n\n- a", "No list.", "- a\n\n## Notes") as $text
  | rejects("a Verification Issue body with more than a list: \($text)"; [{id: "V1", body: behavior($text)}];
      ["V1: its body holds more than the heading, the list, and the marker"])),
rejects_body("six requirements and six checks"; leaf(bullets(6); bullets(6));
  ["T1: Requirements has 6 items, more than 5", "T1: Verification has 6 items, more than 5"]),
rejects_body("six items under Japanese headings"; "## 要件\n\(bullets(6))\n## 仕様\n\(bullets(6))\n## 受け入れ条件\n### 検証方法\n\(bullets(6))\n";
  ["T1: Requirements has 6 items, more than 5", "T1: Specs has 6 items, more than 5", "T1: Verification has 6 items, more than 5"]),
rejects_body("a subheading splits the checks"; leaf("- a"; "- a\n\n#### By hand\n\n- b"); ["T1: Verification has the subheading #### By hand"]),
rejects("a raw quote and an escaped one in a Mermaid label";
  [{id: "Epic", body: (diagram("{{T1}} a \"b\"") + diagram("a \\\"b\\\" c"))}, {id: "T1"}, {id: "T2"}];
  ["Epic: a Mermaid label holds a raw quote:   T1[\"{{T1}} a \"b\"\"] --> T2[\"{{T2}} b\"]",
   "Epic: a Mermaid label holds a raw quote:   T1[\"a \\\"b\\\" c\"] --> T2[\"{{T2}} b\"]"]),
rejects("tokens that do not match the children"; [epic, {id: "T1", body: "{{T1.1}} {{T2}}"}, {id: "T1.1", body: "{{T1.1}}"}, {id: "T3"}];
  ["Epic: its body holds tokens that are not its children: T2", "Epic: its body names no token for T3",
   "T1: its body holds tokens that are not its children: T2", "T1.1: its body holds tokens that are not its children: T1.1"]),

{name: "creation order: the Epic, each Tn after its blockers, each container's children, then the rest",
 got: [plan([{id: "V1", blocked_by: ["T2"]}, {id: "P1"}, {id: "T10.1"}, {id: "T2.1", blocked_by: ["T2.2"]}, {id: "T2.2"}, {id: "T10"},
   {id: "T2", blocked_by: ["T3"]}, {id: "T3"}, {id: "Epic"}]).issues[].id],
 want: ["Epic", "T10", "T3", "T2", "T2.2", "T2.1", "T10.1", "P1", "V1"]},

([{id: "Epic"}, {id: "T1"}, {id: "T2", blocked_by: ["T1"]}, {id: "T1.1"}, {id: "P1", blocked_by: ["T1.1"]}] as $issues
  | {name: "a failed blocker holds up neither a task nor a person Issue",
     got: [progress_of($issues; ["T1"]; "T2"), progress_of($issues; ["T1.1"]; "P1")], want: [["ready"], ["ready"]]},
    {name: "a failed parent holds up its children",
     got: progress_of($issues; ["T1"]; "T1.1"), want: ["T1 was not created: title of T1"]},
    {name: "a failed Epic holds up its children and no person Issue",
     got: [("T1", "P1") as $id | progress_of($issues; ["Epic"]; $id)[]], want: ["Epic was not created: title of Epic", "ready"]}),
{name: "a failed blocker holds up a Verification Issue",
 got: progress_of([{id: "T1"}, {id: "T2"}, {id: "V1", blocked_by: ["T1", "T2"]}]; ["T2"]; "V1"), want: ["T2 was not created: title of T2"]},

# Epic #101, T1 #102, T2 not created, T3 #104, P1 #105.
(after([epic, {id: "T1"}, {id: "T2"}, {id: "T3", blocked_by: ["T1", "T2"]}, {id: "P1", blocked_by: ["T3", "T1"]}]; ["T2"]) as $state
  | {name: "relations as planned, in any order and without the failed create",
     got: [$state | mismatches("Epic"; on_github([]; null; [104, 102])), mismatches("T3"; on_github([102]; 101; [])),
       mismatches("P1"; on_github([102, 104]; null; []))], want: []},
    {name: "a missing blocker and an unplanned one",
     got: [$state | mismatches("T3"; on_github([]; 101; [])), mismatches("P1"; on_github([102, 104, 9]; null; []))],
     want: ["blocked by none, not by #102", "blocked by #9, #102, #104, not by #102, #104"]},
    {name: "a person Issue with a parent",
     got: [$state | mismatches("P1"; on_github([102, 104]; 101; []))], want: ["has the parent #101, not none"]},
    {name: "an extra sub-issue and a missing one",
     got: [$state | mismatches("Epic"; on_github([]; null; [102, 9]))],
     want: ["I_1 has the extra sub-issue #9, I_9", "I_1 lacks the sub-issue #104"]})
]
