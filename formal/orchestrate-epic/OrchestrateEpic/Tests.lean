import OrchestrateEpic.Verify

/-!
# Tests of the checks themselves

Each `#eval` that throws fails the build.
-/

namespace OE.Tests

def expect (name : String) (ok : Bool) (detail : String := "") : IO Unit :=
  if ok then IO.println s!"test passes: {name}"
  else throw (IO.userError s!"test fails: {name}{if detail.isEmpty then "" else s!"\n{detail}"}")

/-- The path along `events` from the start of the Issue, each event picked by its label in `step`, and the
states it reaches. -/
def walk (cfg : Config) (events : List String) : Except String (Graph × Path) := do
  let mut states : Array St := #[normalize init]
  let mut path : Path := []
  for want in events do
    match (step cfg states[states.size - 1]!).find? (·.1.label == want) with
    | none => throw s!"no event {want}"
    | some (e, t) =>
      path := path ++ [(e, states.size)]
      states := states.push t
  return ({ packed := states.map pack, edges := #[], parent := #[] }, path)

end OE.Tests

open OE OE.Tests

#eval show IO Unit from do
  let cfg : Config := { view := .noFault }
  let toMergeHold := [
    "oe ready row 8: start an Owner", "Owner start 1 pushes", "CI on commit 1 succeeds",
    "oe ready row 11: start a Verifier", "start 2 ends, and its watcher runs oe end",
    "marker_grace passes after the marker's end", "start 2 dies without writing", "oe ready row 7: hold the Issue",
    "the person asks for a re-run", "oe ready row 11: start a Verifier",
    "Verifier start 2 writes a success verdict", "start 2 ends, and its watcher runs oe end",
    "the person merges, and the Issue stays open", "oe ready row 3: hold the Issue"]
  match walk cfg toMergeHold with
  | .ok (g, _) =>
    let replies := (step cfg (g.state (g.size - 1))).filter (·.1.isInput)
    match replies with
    | [(.closeCompleted, closed)] =>
      expect "closing the completed Issue ends the run" (closed.completed && (step cfg closed).isEmpty)
    | _ => throw (IO.userError s!"unexpected merge-hold replies: {replies.map (·.1.label)}")
  | .error e => throw (IO.userError e)

-- Three starts that can still write, so the ends of the two older starts, after both wrote, reach the
-- same state.
#eval show IO Unit from do
  let cfg : Config := { view := .codeFault, maxAgents := 3 }
  -- The Verifier, start 2, ends after its verdict, so the two older starts that wrote are Owners 1 and 3.
  -- Once commit 1 is dropped, the state numbers start 3 as 2.
  let toFourthPush := [
    "oe ready row 8: start an Owner", "Owner start 1 pushes", "CI on commit 1 succeeds",
    "oe ready row 11: start a Verifier", "Verifier start 2 writes a failure verdict",
    "start 2 ends, and its watcher runs oe end", "oe ready row 8: start an Owner", "Owner start 3 writes a question",
    "the person answers that the code must change", "oe ready row 8: start an Owner",
    "Owner start 4 pushes"]
  match walk cfg (toFourthPush ++ ["start 1 ends, and its watcher runs oe end"]),
      walk cfg (toFourthPush ++ ["start 2 ends, and its watcher runs oe end"]) with
  | .ok (g1, _), .ok (g, path) =>
    expect "the ends of start 1 and start 3 reach the same state" ((g1.state (g1.size - 1)) == (g.state (g.size - 1)))
    let shown := labels cfg g path
    expect "labels names the end the path took when another end reaches the same state"
      (shown.getLast? == some "start 3 ends, and its watcher runs oe end") (showPath shown)
  | .error e, _ | _, .error e => throw (IO.userError e)

namespace OE.Tests

/-- Whether `checkKnown` passes. -/
def passesKnown (known : List Known) (stage : Stage) (view : View) (sw : Switches) : IO Bool := do
  try checkKnown known stage view false sw "test"; pure true
  catch _ => pure false

/-- Two writers for as many states as the late writes of these tests need. -/
def lateWrites : Stage := { writers := 2, limit := 5000, exhaustive := false }

/-- Whether `checkBreaker` accepts that the switch breaks its property in `stage`. -/
def passesBreaker (stage : Stage) (property : Property) (on : Switches → Switches) : IO Bool := do
  try checkBreaker [] Property.all { name := "test", view := .codeFault, property, stage, on }; pure true
  catch _ => pure false

/-- The six events after which an expired Owner's late write counts for the next Owner. -/
def lateOwnerWrite (write : String) : List String := [
  "oe ready row 8: start an Owner, start 1",
  "marker_ttl passes since the marker's start",
  "oe ready row 7: hold the Issue",
  "the person answers that the code must change",
  "oe ready row 8: start an Owner, start 2",
  write]

def ownerFixUndone : Switches → Switches := ({ · with ownerResultFromAnyStart := false })

/-- The labels of the events that can happen after `events`. -/
def nextLabels (cfg : Config) (events : List String) : IO (List String) :=
  match walk cfg events with
  | .ok (g, _) => pure ((step cfg (g.state (g.size - 1))).map (·.1.label))
  | .error e => throw (IO.userError e)

/-- The events up to the push of the first commit after a repair starts, which is commit 2. -/
def toRepairPush : List String := [
  "oe ready row 8: start an Owner", "Owner start 1 pushes", "CI on commit 1 succeeds",
  "oe ready row 11: start a Verifier", "Verifier start 2 writes a failure verdict",
  "oe ready row 8: start an Owner", "Owner start 3 pushes"]

/-- A check fails, oe reruns it, and it fails again. -/
def failsTwice (commit : String) : List String := [
  s!"CI on commit {commit} fails", "oe ready row 8: rerun the failed check", s!"CI on commit {commit} fails"]

/-- The events up to row 8's hold on its cap, after three commits in a row failed their check twice. -/
def toCap : List String :=
  toRepairPush ++ failsTwice "2" ++ ["oe ready row 8: start an Owner", "Owner start 4 pushes"] ++
    failsTwice "3" ++ ["oe ready row 8: start an Owner", "Owner start 5 pushes"] ++
    failsTwice "4" ++ ["oe ready row 8: hold the Issue"]

end OE.Tests

#eval show IO Unit from do
  let next ← nextLabels { view := .noFault } toRepairPush
  expect "CI can fail on the first commit after a repair starts for a person who sees no fault"
    (next.contains "CI on commit 2 fails") (toString next)

#eval show IO Unit from do
  let reads (events : List String) : IO (List String) :=
    return (← nextLabels { view := .noFault } events).filter (·.startsWith "oe ready")
  let failed ← reads (toRepairPush ++ ["CI on commit 2 fails"])
  expect "oe reruns a check that failed once" (failed == ["oe ready row 8: rerun the failed check"])
    (toString failed)
  let failedTwice ← reads (toRepairPush ++ failsTwice "2")
  expect "a check that fails again after oe's rerun starts an Owner"
    (failedTwice == ["oe ready row 8: start an Owner"]) (toString failedTwice)
  let passed ← reads (toRepairPush ++ (failsTwice "2").dropLast ++ ["CI on commit 2 succeeds"])
  expect "a check that passes after oe's rerun starts no Owner"
    (passed == ["oe ready row 11: start a Verifier"]) (toString passed)
  let asked ← reads (toRepairPush ++ ["CI on commit 2 fails", "the person requests a change",
    "oe ready row 8: rerun the failed check"])
  expect "a change the person asked for starts an Owner while the rerun goes on"
    (asked == ["oe ready row 8: start an Owner"]) (toString asked)

#eval show IO Unit from do
  for view in [View.noFault, .codeFault] do
    let next ← nextLabels { view } toCap
    expect s!"{view.name} can rerun the failed check while the Issue waits on them"
      (next.contains "the person reruns the failed check on commit 4") (toString next)
  let next ← nextLabels { view := .noFault }
    (toCap ++ ["the person reruns the failed check on commit 4", "CI on commit 4 succeeds",
      "the person asks for a re-run"])
  expect "a check that passes after the person's rerun lets the head be judged"
    (next.contains "oe ready row 11: start a Verifier") (toString next)

#eval show IO Unit from do
  let next ← nextLabels { view := .codeFault } ["oe ready row 8: start an Owner", "Owner start 1 pushes"]
  expect "CI cannot fail on the commit that opens the PR"
    (next.contains "CI on commit 1 succeeds" && !next.contains "CI on commit 1 fails") (toString next)

#eval show IO Unit from do
  let next ← nextLabels { view := .codeFault } [
    "oe ready row 8: start an Owner", "Owner start 1 writes a question",
    "the person answers that the code must change", "oe ready row 8: start an Owner",
    "Owner start 2 pushes", "CI on commit 1 succeeds", "oe ready row 11: start a Verifier",
    "marker_ttl passes since the marker's start", "the person requests a change"]
  expect "a request does not turn an expired Verifier's success into a failure"
    (next.contains "Verifier start 2 writes a success verdict" &&
      !next.contains "Verifier start 2 writes a failure verdict") (toString next)

#eval show IO Unit from do
  let next ← nextLabels { view := .noFault } [
    "oe ready row 8: start an Owner", "Owner start 1 pushes", "CI on commit 1 succeeds",
    "oe ready row 11: start a Verifier", "marker_ttl passes since the marker's start",
    "oe ready row 7: hold the Issue", "the person asks for a re-run", "the person requests a change",
    "oe ready row 8: start an Owner", "marker_ttl passes since the marker's start",
    "the person requests a change", "Owner start 3 pushes", "CI on commit 1 succeeds",
    "oe ready row 11: start a Verifier", "marker_ttl passes since the marker's start",
    "oe ready row 7: hold the Issue", "the person asks for a re-run", "oe ready row 11: start a Verifier"]
  expect "cancelling a request leaves the old Verifier's failure and lets the next Verifier succeed"
    (next.contains "Verifier start 2 writes a failure verdict" &&
      !next.contains "Verifier start 2 writes a success verdict" &&
      next.contains "Verifier start 3 writes a success verdict" &&
      !next.contains "Verifier start 3 writes a failure verdict") (toString next)

#eval show IO Unit from do
  let next ← nextLabels { view := .noFault } ([
    "oe ready row 8: start an Owner", "Owner start 1 pushes", "CI on commit 1 succeeds",
    "the person requests a change", "oe ready row 8: start an Owner", "Owner start 2 pushes"] ++
    failsTwice "1" ++ ["oe ready row 8: start an Owner", "Owner start 2 pushes"] ++
    failsTwice "2" ++ ["oe ready row 8: start an Owner", "Owner start 3 pushes"] ++
    failsTwice "3" ++ ["the person requests a change", "oe ready row 8: start an Owner",
    "Owner start 4 writes a question", "the person asks for a re-run"])
  expect "row 8 counts the three failed checks again when a re-run cancels the latest request"
    (next.contains "oe ready row 8: hold the Issue") (toString next)

-- Two defects break "A result belongs to its start", and the known counterexample is only the shorter.
#eval show IO Unit from do
  let sw : Switches := { ownerResultFromAnyStart := true, verdictFromAnyStart := true }
  let known := [{ view := .noFault, skew := false, property := .resultBelongsToStart,
                  path := lateOwnerWrite "Owner start 1 pushes", fix := ownerFixUndone : Known }]
  expect "checkKnown fails when a known counterexample hides another violation of its property"
    !(← passesKnown known lateWrites .noFault sw)

-- The late question is as short as the late push, which the search finds first.
#eval show IO Unit from do
  let sw : Switches := { ownerResultFromAnyStart := true }
  let known := [{ view := .noFault, skew := false, property := .resultBelongsToStart,
                  path := lateOwnerWrite "Owner start 1 writes a question", fix := ownerFixUndone : Known }]
  expect "checkKnown passes on a known counterexample as short as the one the search finds"
    (← passesKnown known lateWrites .noFault sw)

-- The path stops before the late write, so it breaks nothing.
#eval show IO Unit from do
  let sw : Switches := { ownerResultFromAnyStart := true }
  let known := [{ view := .noFault, skew := false, property := .resultBelongsToStart,
                  path := (lateOwnerWrite "Owner start 1 pushes").dropLast ++ ["start 1 ends, and its watcher runs oe end"],
                  fix := ownerFixUndone : Known }]
  expect "checkKnown fails on a known path that does not break its property"
    !(← passesKnown known lateWrites .noFault sw)

-- With one writer and no switch every property holds for a person who sees a fault, so only the limits of
-- the stages below decide.
#eval show IO Unit from do
  expect "an exhaustive stage fails when its limit stops the search"
    !(← passesKnown [] { writers := 1, limit := 1000, exhaustive := true } .codeFault {})
  expect "a bounded stage passes at its bound, and takes no state it did not search for a dead end"
    (← passesKnown [] { writers := 1, limit := 1000, exhaustive := false } .codeFault {})

#eval show IO Unit from do
  let on : Switches → Switches := ({ · with ownerResultFromAnyStart := true })
  expect "a switch passes in the stage that shows its break"
    (← passesBreaker lateWrites .resultBelongsToStart on)
  expect "a switch that breaks nothing in its exhaustive stage fails"
    !(← passesBreaker oneWriter .resultBelongsToStart on)
  expect "a switch whose break lies beyond the bound of its stage fails"
    !(← passesBreaker { lateWrites with limit := 100 } .resultBelongsToStart on)

-- 1000 states settle nothing about a dead end.
#eval show IO Unit from do
  let stage : Stage := { writers := 2, limit := 1000, exhaustive := false }
  let unfixed : Known := { view := .noFault, skew := false, property := .noDeadEnd, path := [] }
  expect "a bounded stage passes when a known counterexample lies beyond its bound"
    (← passesKnown [unfixed] stage .noFault {})
  expect "an exhaustive stage fails when a counterexample is recorded as known and the property holds"
    !(← passesKnown [{ unfixed with view := .codeFault }] oneWriter .codeFault {})
