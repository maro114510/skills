# Command Reference

- Run only `gh` commands here, besides `lang.sh`.
- Write each body with your file-writing tool into a new file outside any repository, and pass the file. Never put a body in shell command text, including a heredoc, because a line in it can end the command and run the rest.
- Put every title in single quotes, so the shell expands nothing in it, and write a `'` inside a title as `'\''`.
- Record the number from the URL each create prints. After a server error, search the exact title once with `gh issue list --repo <owner/repo> --state all --search 'in:title <title text>' --json number,title,url,state` before creating again, because the Issue may exist; do the same to resume an interrupted run. Stop when more than one title matches.
- A failed create does not stop the rest, but never pass a number that does not exist. Drop it from later `--blocked-by` lists and report the relation left out. Create no sub-issue of a failed Issue, and no Verification Issue when any Issue it waits for failed, because an open one starts verification as soon as its blockers close.

Create in this order, omitting `--blocked-by` when there is none and `--parent` without an Epic.

The Epic:

```bash
gh issue create \
  --repo <owner/repo> \
  --title '<Epic title>' \
  --body-file "<Epic body file>"
```

Each implementation Issue, after the ones it depends on:

```bash
gh issue create \
  --repo <owner/repo> \
  --title '<Tn title>' \
  --parent <Epic number> \
  --blocked-by "<numbers of the Issues it depends on, comma-separated>" \
  --body-file "<Tn body file>"
```

Each sub-issue, blocked only by siblings:

```bash
gh issue create \
  --repo <owner/repo> \
  --title '<Tn.m title>' \
  --parent <number of its Tn> \
  --blocked-by "<numbers of the siblings it depends on>" \
  --body-file "<Tn.m body file>"
```

Each person Issue, never with `--parent`:

```bash
gh issue create \
  --repo <owner/repo> \
  --title '<Pn title>' \
  --blocked-by "<numbers of the Issues it waits for>" \
  --body-file "<Pn body file>"
```

Each Verification Issue, never with `--parent`:

```bash
gh issue create \
  --repo <owner/repo> \
  --title '<Vn title>' \
  --blocked-by "<numbers of every implementation Issue of its feature>" \
  --body-file "<Vn body file>"
```

Then replace each token with `#<number>`, or `(creation failed)`, first in each Issue with sub-issues:

```bash
gh issue edit <Tn number> \
  --repo <owner/repo> \
  --body-file "<substituted Tn body file>"
```

and then in the Epic:

```bash
gh issue edit <Epic number> \
  --repo <owner/repo> \
  --body-file "<substituted Epic body file>"
```

Read the relations back, for the Epic and for each Issue with a parent or a blocker. A person Issue and a Verification Issue have no parent. Stop on a mismatch you cannot explain:

```bash
gh api graphql -f owner="<owner>" -f name="<name>" -F number=<number> -f query='
query($owner: String!, $name: String!, $number: Int!) {
  repository(owner: $owner, name: $name) {
    issue(number: $number) {
      parent { number }
      subIssues(first: 100) { totalCount nodes { number title } }
      blockedBy(first: 100) { nodes { number } }
    }
  }
}'
```

Only when `$ARGUMENTS` holds `project <number>`, add each Issue, and never map a wave onto a project field:

```bash
gh project item-add <project number> --owner <owner> --url "<Issue URL>" --format json
```
