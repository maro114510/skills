# Change Units

create-github-issues owns this definition. Other skills reference this file and never restate it.

A unit is a group of commits that a reviewer verifies as one kind of thing, never a single commit. A test and the code it drives are one unit although they are committed separately.

Split into units only for one of these reasons:

1. A structure change from a behavior change or a bug fix
2. A mechanical bulk change, such as a rename or a format run, from hand-written logic
3. Changes in different areas. The areas are documentation that describes the system, such as Design Docs, ADRs, plans, and runbooks; infrastructure, such as Terraform; deploy configuration and feature flags; schemas and contracts, such as DDL and proto; and other code. Tests and generated files belong to the area of the code they come from, and an instruction file that is the product, such as a SKILL.md, is code
4. Changes that do not depend on each other. Changes that apply one requirement to several targets and verify each target the same way, such as one size limit across many skills, are one unit; a target whose verification differs, even by one added check, is its own unit
5. Changes that must be reverted separately

Never split for size alone, a test from the code it drives, or a new function or type from its first usage. About 200 to 400 lines of production code is a guide to look for a seam among the reasons above, not a limit.

Order the units structure change, behavior change, cleanup, and never before a unit they depend on.
