# The rules of tests/github-shapes.sh: what counts as a difference between the shapes of two answers.
#
# - A shape is the set of paths in an answer, each with the types seen there. No finding holds a value.
# - A path writes a list's items as [] and tells the two kinds of check apart, as in .nodes[]<CheckRun>.name,
#   because a query selects different keys for each.
# - A place that one side never filled says nothing about the shape below it, so it is a finding too, unless $known lists it.

def paths_of($path; $parent):
  {path: $path, parent: $parent, type: type},
  if type == "array" then .[] | paths_of($path + "[]"; $path)
  elif type == "object" then
    (if .__typename == "CheckRun" or .__typename == "StatusContext" then "\($path)<\(.__typename)>" else $path end) as $at
    | (if $at != $path then {path: $at, parent: $path, type: "object"} else empty end),
      (to_entries[] | .key as $key | .value | paths_of("\($at).\($key)"; $at))
  else empty end;

# shape reduces the answers to one read to {path: {parent, types}}.
def shape:
  reduce (.[] | paths_of(""; null)) as $p ({}; .[$p.path] |= {parent: $p.parent, types: ((.types // []) + [$p.type] | unique)});

# compare gives the findings between two shapes. A GraphQL answer holds exactly what the query selects, so both sides must hold the same.
# A REST answer holds more than oe reads, so only the fake's paths are looked up in it.
def compare($kind; $real; $fake):
  # Whether the side $side holds the thing that $path would be in, filled.
  def holder($side; $path; $parent):
    ($side[$parent].types // []) | index(if $path | endswith("[]") then "array" else "object" end) != null;
  def filled($side; $path): ($side[$path].types // []) - ["null"];
  def named: if . == "real" then "GitHub" else "the fake" end;
  {real: $real, fake: $fake} as $sides
  | ((if $kind == "rest" then [] else $real | keys end) + ($fake | keys) | unique[]) as $path
  | [("real", "fake") | select($sides[.] | has($path) | not)] as $without
  | if $without != [] then
      ($without[0] | . as $side | $sides[$side]) as $side
      | (($real[$path] // $fake[$path]).parent) as $parent
      # A holder that is missing, null, or of another type has a finding of its own.
      | select(holder($side; $path; $parent))
      | {path: $path, finding: (if $path | endswith("[]") or endswith(">") then "not compared: never filled in" else "missing in" end
          + " " + ($without[0] | named))}
    else
      [("real", "fake") | select(filled($sides[.]; $path) == [])] as $empty
      | if $empty != [] then {path: $path, finding: "not compared: only null in \($empty | map(named) | join(" and "))"}
        elif filled($real; $path) != filled($fake; $path) then
          {path: $path, finding: "\(filled($real; $path) | join(" or ")) in GitHub, \(filled($fake; $path) | join(" or ")) in the fake"}
        else empty end
    end;

# findings compares two lists of reads, {read, kind, answers}, that hold the same reads in the same order.
# $known lists the {read, path} that no finished item can fill.
def findings($real; $fake; $known):
  if [$real[].read] != [$fake[].read] then error("the two sides hold different reads") else . end
  | range($real | length) as $i
  | $real[$i].read as $read
  | compare($real[$i].kind; $real[$i].answers | shape; $fake[$i].answers | shape)
  | .path as $path
  | select((.finding | startswith("not compared")) and any($known[]; .read == $read and .path == $path) | not)
  | {read: $read} + .;

# sample picks, from the merged pull requests read newest first, the first on the branch of an Issue whose head, and a commit before it,
# still hold both kinds of check, the head at least two check runs, because one read starts after the first.
# It gives the Issue, the pull request, and the position of the head among its commits.
def sample($prefix):
  def kinds: [.commit.statusCheckRollup.contexts.nodes[]?.__typename];
  def both: index("CheckRun") != null and index("StatusContext") != null;
  first(.data.repository.pullRequests.nodes[]
    | (.headRefName | select(startswith($prefix)) | ltrimstr($prefix) | select(test("^[0-9]+$"))) as $issue
    | [.commits.nodes[] | kinds] as $commits
    | select($commits | length > 1 and (.[-1] | both and (map(select(. == "CheckRun")) | length > 1)) and any(.[:-1][]; both))
    | "\($issue) \(.number) \(.commits.totalCount)");
