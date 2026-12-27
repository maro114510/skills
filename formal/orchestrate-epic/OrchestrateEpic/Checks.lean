import OrchestrateEpic.HashCheck

/-!
# The checks `lake build` runs

Each `#eval` that throws fails the build.
-/

namespace OE

/-- The counterexamples in the Design Doc as written. None is known. -/
def known : List Known := []

end OE

open OE

#eval checkKnown known oneWriter .codeFault false {} "The Design Doc as written"
#eval checkKnown known oneWriter .noFault false {} "The Design Doc as written"
#eval checkKnown known oneWriter .codeFault true {} "The Design Doc as written"
#eval checkKnown known oneWriter .noFault true {} "The Design Doc as written"

#eval checkKnown known twoWriters .codeFault false {} "The Design Doc as written"
#eval checkKnown known twoWriters .noFault false {} "The Design Doc as written"
#eval checkKnown known twoWriters .codeFault true {} "The Design Doc as written"
#eval checkKnown known twoWriters .noFault true {} "The Design Doc as written"

#eval checkBreakers known
