# Test Policy

Rules for writing, changing, and deleting tests, after Takuto Wada and Kent Beck's Canon TDD.

- Write the test first and see it fail at its assertion before changing production code; for a missing interface, first commit a minimal stub as `refactor:`. A test that passes first is wrong, or its cause is misunderstood.

  | Change | The failing test | Commits |
  |---|---|---|
  | Behavior added, changed, or removed | Asserts what a caller sees afterward, such as the removed option being rejected | `test:`, then `feat:` |
  | Bug fix | Sets the condition the defect needs, not only the input that showed it, and fails for the reported reason. One that passes disproves the finding or the premise | `test:`, then `fix:` |
  | Structure only | None. A test that pins behavior not yet covered passes first, so show it can fail with a deliberate break in a temporary copy | `refactor:` |

- Every commit after a passing change is green, and refactoring never changes an assertion.
- Never delete or loosen an assertion, or delete a failing test, to reach green. Delete a test only when its behavior is removed or another test covers it, with `Removed-Test: <name> -- <where the coverage lives>` on that commit.
- Never take an expected value from the code under test. Write it as a literal.
- Test through the public interface, never internal structure or call sequences.
- Set every precondition the outcome depends on visibly inside the test, time and randomness included, and share no mutable state between tests. Each test passes alone and in shuffled order.
- Name each test for its precondition, action, and expected outcome.
- Write no test for code with almost no responsibility of its own, a change no public interface shows, an agent instruction file, or when no suitable framework exists. Settle those as [evidence.md](evidence.md) says.
