# What oe verdict writes into the PR body: the findings block, whose shape oe-verdict.sh describes.
#
# with_findings takes the body, a string, and gives it with its earlier block replaced by the one for the verdict $state on $sha.
#
# | Name | Value |
# |---|---|
# | $findings | The findings as the Verifier gave them, one per line |
# | $state | success or failure |
# | $sha | The PR head the verdict is on |
# | $start, $end | The lines that start and end the block |
# | $cap | Characters of findings the block may hold |
def with_findings($findings; $state; $sha; $start; $end; $cap):
  . as $body
  | ($body | if test("\r\n") then "\r\n" else "\n" end) as $nl
  # The body without any earlier block. held is the text since a start marker, dropped only once its end marker
  # is read, so a start marker whose end marker is gone costs no text a person wrote.
  | (reduce ($body | split($nl)[]) as $line ({out: [], held: []};
      if $line == $start then .out += .held | .held = [$line]
      elif .held == [] then .out += [$line]
      elif $line == $end then .held = []
      else .held += [$line] end) | .out + .held | join($nl) | sub("\\s+$"; "")) as $rest
  | [$findings | split("\n")[] | sub("\r$"; "")
      | select(test("->\\s*unconfirmed([^[:alnum:]_]|$)") or ($state == "failure" and test("->\\s*failed:")))
      # Defangs what would take effect: a reference after a closing keyword, a mention, and an oe marker.
      | gsub("#(?<d>[0-9])"; "#\u2060\(.d)") | gsub("@(?<w>[A-Za-z0-9])"; "@\u2060\(.w)")
      | gsub("<!-- oe:"; "<!-- oe\u2060:")] as $lines
  | if $state == "success" and ($lines | length) == 0 then
      (if ($body | split($nl) | index([$start])) == null then $body else $rest end)
    else
      (reduce $lines[] as $line ({kept: [], size: 0, cut: 0};
        if .cut == 0 and .size + ($line | length) + 1 <= $cap then .kept += [$line] | .size += ($line | length) + 1
        else .cut += 1 end)) as $fit
      # A fence longer than any backtick run inside keeps every line, a task item included, as code.
      | ([$fit.kept[] | scan("`+") | length] | max // 0 | [., 2] | max + 1) as $width
      | ("`" * $width) as $fence
      | ([$start, "<details>", "<summary>Verifier \($state) on \($sha)</summary>", "", $fence]
          + $fit.kept + [$fence]
          + (if $fit.cut > 0 then ["", "\($fit.cut) more lines were cut to fit the PR body."] else [] end)
          + ["", "</details>", $end]) as $block
      | (if $rest == "" then [] else [$rest, ""] end) + $block | join($nl)
    end;
