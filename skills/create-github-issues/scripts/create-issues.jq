# The rules of create-issues.sh, whose header describes the plan and the output lines.
#
# The state is {issues: [...]} in creation order. An Issue there holds id, title, body, blocked_by, kind, parent, and children, and then
# started before its create, and url or error after it.
# The heading names in both languages are those of references/templates.md § Output Language.

def kind:
  if .id == "Epic" then "epic"
  elif .id | test("^T[0-9]+$") then "task"
  elif .id | test("^T[0-9]+\\.[0-9]+$") then "subtask"
  elif .id | test("^P[0-9]+$") then "person"
  elif .id | test("^V[0-9]+$") then "verification"
  else null end;

def entry($id): .issues[] | select(.id == $id);
def number: .url | capture("/(?<n>[0-9]+)$").n | tonumber;
# The Issues of the ids that were created.
def created($ids): .issues[] | select(.url and (.id | IN($ids[])));

# Gives each Issue the round in which all its blockers have been placed. An Issue in a cycle or behind one gets none.
def waves:
  reduce range(length) as $round (.;
    map(select(.wave).id) as $placed
    | map(if .wave == null and .blocked_by - $placed == [] then .wave = $round else . end));

# The state of a plan whose Issues hold their bodies.
def prepared:
  any(.issues[]; .id == "Epic") as $epic
  | .issues | map(.blocked_by //= [] | .kind = kind
      | .parent = if .kind == "task" and $epic then "Epic" elif .kind == "subtask" then .id | split(".")[0] else null end)
  | . as $all | map(.id as $id | .children = [$all[] | select(.parent == $id).id])
  | waves
  | sort_by((.kind as $kind | ["epic", "task", "subtask", "person", "verification"] | index($kind)),
      (if .kind == "subtask" then .parent[1:] | tonumber else 0 end), .wave)
  | {issues: .};

# --- the checks before the first write ---

# The text cut at the lines that open or close a code block, so every second piece is a block.
def pieces: "\n" + . | split("\n```") | to_entries[];
def outside_blocks: [pieces | select(.key % 2 == 0).value] | join("\n");
def diagrams: pieces | select(.key % 2 == 1).value | select(startswith("mermaid"));

# The lines from a heading of the level to the next one of its level or above.
def section($level; $names):
  [foreach (outside_blocks | split("\n")[]) as $line (false;
      if $line | test("^#{1,\($level)} ") then $line | test("^#+ (\($names))\\s*$") else . end;
      if . then $line else empty end)];

def tokens: [scan("\\{\\{(T[0-9]+(?:\\.[0-9]+)?)\\}\\}")[0]] | unique;

def item: test("^([-*+]|[0-9]+[.)]) ");
# Whether a Verification Issue body holds only the heading, the list, and the marker.
def only_behavior:
  [capture("^\\s*## (Expected behavior|期待する動作)\\s*\\n(?<list>.*)\\n<!-- created-by: create-github-issues -->\\s*$"; "p").list | split("\n")[]]
  | any(.[]; item) and all(.[]; item or test("^(\\s|$)"));

# One line for each reason not to create the Issues, or nothing.
def problems:
  .issues as $all
  | ($all | group_by(.id)[] | select(length > 1) | "\(.[0].id): the id is used \(length) times"),
    ($all[] | . as $issue | "\(.id): " + (
      (select(.kind == null) | "the id is not Epic, Tn, Tn.m, Pn, or Vn"),
      (select((.title // "") | test("^[^\\n\\t]+$") | not) | "its title is not one line"),
      (select(.kind == "subtask" and all($all[]; .id != $issue.parent)) | "\(.parent) is not in the plan"),
      # A Tn.m may wait only for its siblings.
      ((.blocked_by - [$all[] | select(
          if $issue.kind == "task" then .kind == "task"
          elif $issue.kind == "subtask" then .parent == $issue.parent
          else $issue.kind != "epic" and (.kind == "task" or .kind == "subtask") end).id])[]
        | "it cannot be blocked by \(.)"),
      (select(.wave == null) | "it has no place in the order, because its blockers form a cycle or are not in the plan"),
      (select(.kind == "verification" and any($all[]; .kind == "epic")) | "an Epic has no Verification Issue"),
      (select(.kind == "verification" and (.body | only_behavior | not))
        | "its body holds more than the heading, the list, and the marker"),
      # The line that points to a document with the full list is prose, so it does not count as an item.
      (select(.kind == "task" or .kind == "subtask") | select(.children == []) | .body
        | ((["Requirements", 2, "Requirements|要件"], ["Specs", 2, "Specs|仕様"], ["Verification", 3, "Verification|検証方法"]) as [$name, $level, $names]
            | section($level; $names) | map(select(item)) | length | select(. > 5) | "\($name) has \(.) items, more than 5"),
          (section(3; "Verification|検証方法")[] | select(test("^#{4,} ")) | "Verification has the subheading \(.)")),
      # An unescaped quote ends the label, and the diagram fails to render.
      (select(.children != []) | .body | diagrams | split("\n")[] | select(gsub("\\[\"[^\"]*\"\\]"; "") | contains("[\""))
        | "a Mermaid label holds a raw quote: \(.)"),
      # Only a body with children has its tokens replaced, and only by the numbers of its own children.
      # The diagram or table is the only place that names each child, so a child without a dependency needs its node or row too.
      ((.body | tokens) - .children | select(. != []) | "its body holds tokens that are not its children: \(join(", "))"),
      (.children - (.body | tokens) | select(. != []) | "its body names no token for \(join(", "))")));

# --- the creates ---

# What to do with an Issue: settled, started, ready, or the reason it cannot be created.
# Nothing can be made under a missing parent. A Verification Issue waits for all its blockers, because an open one starts verification
# as soon as those it has close. Any other Issue goes without a blocker that was not created.
def progress($id):
  . as $state | entry($id)
  | if .url or .error then "settled"
    elif .started then "started"
    else
      ([.parent // empty] + (if .kind == "verification" then .blocked_by else [] end)) as $needs
      | first($state.issues[] | select((.id | IN($needs[])) and (.url | not)) | "\(.id) was not created: \(.title)") // "ready"
    end;

# The parent's number, the blockers' numbers, and the title, one a line, the first two empty when there is none.
def step($id):
  . as $state | entry($id) | ([.parent], .blocked_by | . as $ids | [$state | created($ids) | number] | join(",")), .title;

# The URL of the one Issue found with the title of Issue $id, leaving out the other Issues of this run. Nothing when there is none or several.
def recovered($id; $found):
  entry($id).title as $title | [.issues[].url] as $known
  | [$found[] | select(.title == $title and (.url | IN($known[]) | not)).url] | select(length == 1)[0];

# The body with each child's token replaced.
def replaced($id):
  . as $state | entry($id)
  | reduce .children[] as $child (.body;
      split("{{\($child)}}") | join($state | entry($child) | if .url then "#\(number)" else "(creation failed)" end));

# --- the readback and the report ---

def related: .children != [] or .blocked_by != [] or .kind == "person" or .kind == "verification";

# One line for each relation of the Issue on GitHub that is not the planned one. The node ids are for removeSubIssue and addSubIssue.
def mismatches($id; $actual):
  . as $state | entry($id)
  | def numbers($ids): [$state | created($ids) | number] | sort;
    def list: map("#\(.)") | join(", ") | if . == "" then "none" else . end;
    (numbers(.blocked_by) as $want | [$actual.blockedBy.nodes[].number] | sort | select(. != $want)
      | "blocked by \(list), not by \($want | list)"),
    (select((.kind == "person" or .kind == "verification") and $actual.parent != null) | "has the parent #\($actual.parent.number), not none"),
    (numbers(.children) as $want
      | ($actual.subIssues.nodes[] | select(.number | IN($want[]) | not) | "\($actual.id) has the extra sub-issue #\(.number), \(.id)"),
        ($want - [$actual.subIssues.nodes[].number] | .[] | "\($actual.id) lacks the sub-issue #\(.)"));

def report:
  . as $state | .issues[]
  | if .url then
      ["created", .id, "#\(number)", .title, .url],
      (.blocked_by[] as $blocker | select($state | entry($blocker).url | not) | ["dropped", .id, "#\(number)", $blocker])
    else ["failed", .id, .title, .error] end
  | join("\t");
