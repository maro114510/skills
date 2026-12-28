import OrchestrateEpic.HashCheck

/-!
# The checks `lake build` runs

Each `#eval` that throws fails the build.
-/

namespace OE

/-- The counterexamples of the Design Doc as written. None is known. -/
def known : List Known := []

end OE

open OE

#eval checkKnown known .codeFault false {} "The Design Doc as written"
#eval checkKnown known .noFault false {} "The Design Doc as written"
#eval checkKnown known .codeFault true {} "The Design Doc as written"
#eval checkKnown known .noFault true {} "The Design Doc as written"

#eval checkBreakers known
