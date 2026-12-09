import OrchestrateEpic.Verify

/-!
# The hash check alone

Building this module checks only that the checked text of the Design Docs still has the recorded hash.
It takes seconds, so a pull request that changes the Design Docs runs it before merging, while the full
search runs by hand on the pull request branch before merging.
-/

open OE

#eval checkHash
