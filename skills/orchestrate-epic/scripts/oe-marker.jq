# The working marker of an Issue and whether it is live, shared by every oe subcommand that reads it.
# A subcommand puts this file in front of its own jq program, after the oe_bot definition and oe-records.jq,
# with now_s, marker_ttl, and marker_grace defined as oe-ready.jq lists them.

def epoch: sub("\\.[0-9]+"; "") | fromdateiso8601;

# The working marker oe start writes as the last line of that form in the Issue body, or null.
# A line that does not hold every field in this form is no marker.
# Older markers may carry their end time inline. New markers carry a unique start ID.
def marker_pattern:
  "^<!-- oe:working role=(?<role>owner|verifier) at=(?<at>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z)( sha=(?<sha>[0-9a-f]{40}|[0-9a-f]{64}))?( session=(?<session>[^ ]+))?( start=(?<id>[0-9a-f]{32}))?( ended=(?<ended>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z))? -->$";
def working_marker:
  [gsub("\r"; "") | split("\n")[] | sub("[ \t]+$"; "") | select(test(marker_pattern)) | capture(marker_pattern)]
  | last
  | if . == null or (.role == "verifier" and .sha == null) then null else . end;

# GitHub timestamps the end record. Keep the first timestamp even if simultaneous retries both write a record.
def end_time($id):
  if $id == null then null
  else [.[] | select(record("end") and .body == (marker("end") + "\n<!-- start=\($id) -->")) | .createdAt] | min
  end;

# The state of the working marker $marker, from working_marker or null, as an object, or null when it no longer holds the Issue.
# $result tells whether the agent gave its result, and $answered_at and $rerun_at are the epoch seconds of the latest answer and re-run request, or null.
#
# - An answer or a re-run request newer than the marker's start ends it, so it starts the next agent.
# - A marker that gave its result holds nothing, whether or not it has an end time.
# - With an end time, it stays live until marker_grace passes since its end, and ended with no result after that.
# - With no end time, it stays live until marker_ttl passes since its start, and expired with no result after that.
def working_state($marker; $comments; $result; $answered_at; $rerun_at):
  if $marker == null then null
  else
    ($marker.at | epoch) as $started
    | ($marker.ended // ($comments | end_time($marker.id))) as $ended
    | if ($answered_at != null and $answered_at > $started) or ($rerun_at != null and $rerun_at > $started) then null
      elif $result then null
      elif $ended != null then
        if now_s - ($ended | epoch) < marker_grace then {state: "live", role: $marker.role, at: $marker.at, ended: $ended}
        else {state: "ended", role: $marker.role, at: $marker.at, ended: $ended} end
      elif now_s - $started < marker_ttl then {state: "live", role: $marker.role, at: $marker.at}
      else {state: "expired", role: $marker.role, at: $marker.at} end
  end;
