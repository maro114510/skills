# Command Reference

## Tool permission contract

This skill runs only `gh` commands and two scripts, keeping its command surface narrow and predictable regardless of harness.

- Never add a top-level variable assignment, function, loop, or non-`gh` utility such as `mktemp`, `awk`, `printf`, `echo`, `grep`, or `cat`.
- A command that does not start with `gh` falls outside this contract. The two exceptions are Step 0's `lang.sh` and Step 5's `create-issues.sh`, run directly because their path differs per install.
- Write each body and the plan with your file-writing tool, the one step here besides these commands, and pass the file. Never put a body or a title in shell command text, including a heredoc, because a line in it can end the command and run the rest.
- Choose the file's path yourself: a new file for every body and plan, outside any repository, in the scratch directory your harness gives you or else `/tmp`, named `<owner>-<repo>-<8 random characters>-<Tn or other id>.md`, or `-plan.json` for the plan. Choose another name when the file exists. Leave the files there, because removing one takes a non-`gh` command.

## Step 5: Creating Issues

Write the plan, with one entry for the Epic, if any, and for every `Tn`, `Tn.m`, `Pn`, and `Vn`:

```json
{"issues": [
  {"id": "Epic", "title": "<Epic title>", "body_file": "<Epic body file>"},
  {"id": "T2", "title": "<T2 title>", "body_file": "<T2 body file>", "blocked_by": ["T1"]}
]}
```

- `blocked_by` holds the ids in the Issue's `depends_on` or `blocked_by`. Leave it out when there are none.
- The id gives the parent, so the plan names none.
- Leave the `{{Tn}}` and `{{Tn.m}}` tokens in the bodies.

Run the script, with a time limit of at least 10 minutes. It makes the pre-creation checks that need no judgment, creates every Issue in dependency order with its relations, replaces the tokens, and reads the relations back from GitHub:

```bash
bash <skill-dir>/scripts/create-issues.sh <owner/repo> "<plan file>"
```

| Result | Action |
|---|---|
| Exit 0 | Every Issue was created as planned. Use the printed numbers and URLs from here on |
| Exit 2 | Nothing was created. Treat each printed problem as a failed check of Step 4.6 |
| Exit 1, with an `unsaved` or `mismatch` line | Stop before Step 6. Recover as below, then run the same command again until no such line is left |
| Exit 1, with only `failed` and `dropped` lines beside the `created` ones | Continue. Report each line in Step 6, so the user knows which dependency was never wired |
| Exit 1 with an error, or a run that was interrupted | Run the same command again with the plan unchanged. It goes on where the run ended. When it cannot tell whether an Issue was created, stop |

| Mismatch | Recovery |
|---|---|
| Extra sub-issue: a number no `Tn` owns | Detach, close, unlist |
| Missing sub-issue | Re-attach with `addSubIssue` |
| Any other | None: show it to the user and stop |

The line holds the parent's node id, and the extra sub-issue's.

Extra:

```bash
gh api graphql -F epicId="<parent node id>" -F dupId="<duplicate node id>" -f query='
mutation($epicId: ID!, $dupId: ID!) {
  removeSubIssue(input: { issueId: $epicId, subIssueId: $dupId }) { issue { number } }
}'

gh issue close <duplicate number> --repo <owner/repo> --comment "Duplicate of #<canonical number> — detached from the Epic."
```

If project automation added the duplicate, delete its project item with `gh project item-delete <project number> --owner <owner> --id <item-id>`.

Missing:

```bash
gh api graphql -F epicId="<parent node id>" -F tnId="<Tn node id>" -f query='
mutation($epicId: ID!, $tnId: ID!) {
  addSubIssue(input: { issueId: $epicId, subIssueId: $tnId }) { issue { number } }
}'
```

### 5.7 Link the Epic and every Issue to a project, only when asked

Run only when Step 1 recorded a project number; otherwise skip. `gh issue create` has no `--project` flag, so linking happens after creation.

`gh project` needs the `project` scope; add it with `gh auth refresh -s project`. That command fails while `GITHUB_TOKEN` is exported and needs `--hostname` when it cannot prompt, so ask the user to unset `GITHUB_TOKEN` in their shell and rerun. If the keyring already carries the scope, `gh project` works without that step.

Add the Epic and every child by the URL on its `created` line, one command per Issue:

```bash
gh project item-add <project number> --owner <owner> --url "<Issue URL>" --format json
```

- Auto-add workflows can pull in Issues the skill never created, and a closed duplicate lands as `Done`, reading as finished work. Remove such items with `gh project item-delete <project number> --owner <owner> --id <item-id>`.
- Never map this run's Wave numbers onto a `Stage` or `Wave` field; that is the program's vocabulary. Leave it unset and keep waves in the Epic body. Set only a user-requested field with `gh project item-edit --id <item> --project-id <project-id> --field-id <field-id> --single-select-option-id <option-id>`, ids from `gh project view` and `gh project field-list --format json`.

## Step 6: Completion report

See the "Step 6: Completion Report" template in `references/templates.md`.
