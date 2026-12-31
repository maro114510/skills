#!/usr/bin/env bash
# Creates the approved Issues of one create-github-issues run, with their relations, and reads the relations back from GitHub.
# Usage: create-issues.sh <owner>/<repo> <plan file>
#
# - The plan is {"issues": [{"id", "title", "body_file", "blocked_by"}]}, in any order.
# - An id is Epic, Tn, Tn.m, Pn, or Vn, and names the parent: a Tn has the Epic, if any, a Tn.m has its Tn, and any other has none.
# - blocked_by holds ids of the plan, and may be left out when empty.
# - create-issues.jq holds every rule: the checks, the order, what a failed create leaves out, the token replacement, and the comparison.
# - Every check of the plan and the bodies runs before the first write.
# - Progress is kept in <plan file>.state, so the same command resumes an interrupted run and never creates an Issue twice.
#   Once that file exists, the plan and the body files are not read again.
#
# Output, one line each, with tabs between the fields:
#
# | Line | Meaning |
# |---|---|
# | created, id, #number, title, URL | The Issue exists |
# | failed, id, title, reason | It was not created: the error of gh, or the Issue it needs that was not created |
# | dropped, id, #number, blocker id | The Issue exists without this blocked-by relation, because the blocker was not created |
# | unsaved, id, #number, error | The tokens in its body were not replaced |
# | mismatch, id, #number, difference | A relation on GitHub is not the planned one, or could not be read |
#
# Exit: 0 all created as planned, 1 a line other than created was printed, or the run stopped with an error, 2 bad usage or a failed check, with nothing written.
exit 1
