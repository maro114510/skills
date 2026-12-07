import OrchestrateEpic.Verify

/-!
# The hash check alone

Building this module checks only that the checked text of the Design Docs still has the recorded hash.
It takes seconds, so a pull request that changes the Design Docs runs it before merging, while the full
search runs on demand and after the merge.
-/

open OE

#eval checkHash
