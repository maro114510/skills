# Repository rulesets

| File | Ruleset | Target |
|---|---|---|
| `main.json` | "Protect main" | The `main` branch |
| `tags.json` | "Protect release tags" | Tags that match `v*` |

A ruleset is a repository setting, so a pull request cannot create it: the repository admin applies them.

## Apply

Land the merge policy in the Design Doc on `main` before merging the ruleset changes. [Merge policy](../../docs/design/orchestrate-epic.md#merge-policy-for-this-repository)

Run the script from an up-to-date checkout of `main` after the scoped `.github/CODEOWNERS` file lands there. GitHub reads `CODEOWNERS` from the pull request's base branch, so applying the ruleset while `main` still has the old `*` entry would require owner approval on every pull request. [GitHub's CODEOWNERS documentation](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/about-code-owners#codeowners-file-location)

```bash
bash .github/rulesets/apply.sh maro114510/skills
```

The script creates each ruleset, or updates the one that carries its name, so that rerunning it after an edit to a file is safe. It needs `gh` authenticated as a repository admin.

## What the main ruleset enforces

| Rule | Effect |
|---|---|
| `pull_request` | A change reaches `main` only through a pull request. One that touches a path in `.github/CODEOWNERS` also needs the owner's approval, so an app that approves and merges on its own cannot merge a change to a Design Doc, an ADR, the formal model, a workflow, or these settings. Any other pull request needs no approval |
| `required_status_checks` | The checks below must pass before merge |
| `deletion`, `non_fast_forward` | `main` cannot be deleted or force-pushed |
| Bypass | The Repository admin role bypasses every rule |

Required checks are only jobs of workflows that run on every pull request. A job of a path-filtered workflow, such as lint-mermaid, never starts for a pull request that misses its paths, and a required check that never starts stays pending forever. Add a check here only after confirming its workflow has no `paths:` under `on:`, and apply the ruleset only after that workflow is on `main`, because until then no pull request reports the check and none can merge.

Of the lint-shell workflow only `Shell test gate` is required. Its other jobs skip a documentation-only change, and GitHub counts a skipped required check as passed even when nobody decided the skip, so the gate checks each result.

## What the tag ruleset enforces

| Rule | Effect |
|---|---|
| `creation`, `update`, `deletion` | Only the bypass actor can create, move, or delete a `v*` tag, because the documented installs resolve these tags |
| Bypass | The Repository admin role, the same as for `main`, so the owner can push the Release tag that triggers the release workflow |

## Limits

- The admin bypass also lets the admin merge a pull request whose checks failed, through GitHub's explicit bypass prompt. Nobody else can.
- The owner cannot approve their own pull request, so merging one that touches a `.github/CODEOWNERS` path takes the admin bypass. An agent that acts with the owner's token has the same bypass.
- A push ruleset's "Restrict file paths" rule would block pushes that change `.github/workflows/**`, but GitHub offers push rulesets only for private and internal repositories. This repository is public, so `.github/CODEOWNERS` guards workflow changes at the merge, not at the push: a workflow a pull request changes still runs before the owner reviews it.

## Verify

```bash
gh api repos/maro114510/skills/rules/branches/main
gh api repos/maro114510/skills/rulesets
```

The first lists the rules and the required checks above, and the second lists both rulesets by name.
