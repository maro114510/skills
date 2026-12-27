import OrchestrateEpic.Verify

/-!
# The hash check alone

Building this module checks only that the checked text of the Design Docs still has the recorded hash.
It takes seconds, so CI runs it before the search, and a host can run it alone.
-/

open OE

#eval checkHash
