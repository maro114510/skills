import OrchestrateEpic.Check

/-!
# What `lake build` checks

The build fails when:

- the checked text of the Design Docs no longer has the recorded hash
- the Design Doc as written breaks a property with any event path other than a known counterexample below
- a switch no longer breaks the property it names in its stage, or a property has no switch
- a search stopped for any reason but the bound of its stage
-/

namespace OE

/-! ## The hash of the checked text -/

/-- FNV-1a, 64 bits. -/
def fnv1a (s : String) : UInt64 :=
  s.toUTF8.foldl (fun h b => (h ^^^ b.toUInt64) * 0x100000001b3) 0xcbf29ce484222325

def hex (n : UInt64) : String :=
  let d := Nat.toDigits 16 n.toNat
  String.ofList (List.replicate (16 - d.length) '0' ++ d)

/-- The lines of the `## <title>` section, up to the next `## ` heading. -/
def section? (lines : List String) (title : String) : Option (List String) :=
  match lines.dropWhile (· != s!"## {title}") with
  | [] => none
  | h :: rest => some (h :: rest.takeWhile (!·.startsWith "## "))

/-- design-verification.md: "Checked sections | Every section of `orchestrate-epic.md` that a property
cites: Purpose, Invariants, and Source of Truth", and "of this document's Properties table" -/
def checkedText (epic verification : String) : Except String String := do
  let epicLines := epic.splitOn "\n"
  let mut parts : List String := []
  for title in ["Purpose", "Invariants", "Source of Truth"] do
    match section? epicLines title with
    | some ls => parts := parts ++ ls
    | none => throw s!"orchestrate-epic.md has no section {title}"
  match section? (verification.splitOn "\n") "Properties" with
  | some ls =>
    let table := (ls.dropWhile (!·.startsWith "|")).takeWhile (·.startsWith "|")
    if table.isEmpty then throw "design-verification.md has no Properties table"
    parts := parts ++ table
  | none => throw "design-verification.md has no section Properties"
  return String.intercalate "\n" parts

/-- Update only after reading the changed text and changing the model to match it. -/
def recordedHash : String := "ec081e9a5930be09"

def checkHash : IO Unit := do
  let epic ← IO.FS.readFile "../../docs/design/orchestrate-epic.md"
  let verification ← IO.FS.readFile "../../docs/design/design-verification.md"
  match checkedText epic verification with
  | .error e => throw (IO.userError e)
  | .ok text =>
    let h := hex (fnv1a text)
    if h != recordedHash then
      throw (IO.userError s!"the checked text changed: its hash is {h}, and the model records {recordedHash}. Check the model against the change, then record the new hash in OrchestrateEpic/Verify.lean")
    IO.println s!"checked text hash {h} matches"

/-! ## The runs -/

def View.name : View → String
  | .codeFault => "a person who sees a fault in the code"
  | .noFault => "a person who sees no fault in the code"

/-- `design-verification.md` § The Model: how many agent starts can still write at once, and how far the
search goes. -/
structure Stage where
  writers : Nat
  limit : Nat
  /-- Reaching `limit` fails the build, instead of ending the search as the stage's bound. -/
  exhaustive : Bool
  deriving BEq

/-- Its limit only ends a model that grew out of hand, before it fills the memory of the host. -/
def oneWriter : Stage := { writers := 1, limit := 4000000, exhaustive := true }

def twoWriters : Stage := { writers := 2, limit := 1000000, exhaustive := false }

/-- The graph of a search that ended as its stage allows, or on the first break of `stopOn`. -/
def explored (stage : Stage) (cfg : Config) (stopOn : Option Property := none) : IO Graph := do
  match explore cfg stage.limit stopOn with
  | .error e => throw (IO.userError e)
  | .ok g =>
    let atBound := !stage.exhaustive && g.size ≥ stage.limit
    if g.complete || atBound || g.broken.any (some ·.1 == stopOn) then return g
    throw (IO.userError s!"the search stopped at {g.size} states and did not see every state")

def showPath (path : List String) : String :=
  String.intercalate "\n" ((path.zip (List.range path.length)).map fun (e, i) => s!"  {i + 1}. {e}")

/-- A counterexample in the Design Doc as written, shown in the pull request that found it. -/
structure Known where
  view : View
  skew : Bool
  property : Property
  path : List String
  /-- The Design Doc change that removes this counterexample. -/
  fix : Switches → Switches := id

/-- What a search of `cfg` finds for each property: the labels of the path that breaks it, and whether the
known counterexample's path breaks it, as far as the search can tell. Only these leave the function, so the graph is freed before the
next search starts. -/
def judge (known : List Known) (stage : Stage) (cfg : Config) :
    IO (Nat × Bool × List (Property × Option (List String) × Option Known × Bool)) := do
  let g ← explored stage cfg
  let rows := Property.all.map fun p =>
    let expected := known.find? fun k => k.view == cfg.view && k.skew == cfg.skew && k.property == p
    -- A search that stopped may not reach the path, or not see that no event after it helps.
    let unsettled := !g.complete && (p == .noDeadEnd || p == .startsBounded)
    let replayed := expected.any fun k =>
      match replay cfg g k.path with
      | some path => p.breaksOn cfg g path || unsettled
      | none => !g.complete
    (p, (p.check g).map (labels cfg g), expected, replayed)
  return (g.size, g.complete, rows)

/-- The labels of the path that breaks `p` in a search of `cfg`, with the graph freed on return. -/
def breakPath (p : Property) (stage : Stage) (cfg : Config) (stopOn : Option Property := none) :
    IO (Option (List String)) := do
  let g ← explored stage cfg stopOn
  return (p.check g).map (labels cfg g)

/-- A known counterexample passes only when its path is a run that breaks its property, and its fix makes
the property hold, so it hides no other violation of the property, however short. A search that stopped at
its bound may not settle whether the path breaks the property, and then the fix alone decides. -/
def checkKnown (known : List Known) (stage : Stage) (view : View) (skew : Bool) (sw : Switches)
    (label : String) : IO Unit := do
  let cfg : Config := { view, skew, sw, maxAgents := stage.writers }
  let (size, complete, rows) ← judge known stage cfg
  let extent := if complete then s!"all {size} states" else s!"only the first {size} states"
  let holds := if complete then "holds" else "no break found"
  IO.println s!"{label}, for {view.name}{if skew then ", with clock skew" else ""}, with at most {stage.writers} starts that can still write: {extent}"
  let mut failed := false
  for (p, found, expected, replayed) in rows do
    match found, expected with
    | none, none => IO.println s!"  {holds}: {p.name}"
    | some path, none =>
      failed := true
      IO.println s!"  BREAKS: {p.name}\n{showPath path}"
    | _, some k =>
      if found.isSome && !replayed then
        failed := true
        IO.println s!"  BREAKS: {p.name}, and the known path does not break it\n{showPath (found.getD [])}"
      else if found.isNone && complete then
        failed := true
        IO.println s!"  holds, but a counterexample is recorded as known: {p.name}"
      else
        match ← breakPath p stage { cfg with sw := k.fix sw } with
        | none => match found with
          | some path => IO.println s!"  known counterexample: {p.name}\n{showPath path}"
          | none => IO.println s!"  {holds}, with the known counterexample fixed: {p.name}"
        | some other =>
          failed := true
          IO.println s!"  BREAKS: {p.name}, on a path the known one's fix leaves\n{showPath other}"
  if failed then throw (IO.userError s!"{label}: a property breaks other than as known")

/-- A switch and the property it must break: the property holds on the Design Doc as written and breaks
once the switch is on. -/
structure Breaker where
  name : String
  view : View
  property : Property
  /-- The cheapest stage that can show the break. A late write by a replaced start needs two writers. -/
  stage : Stage := oneWriter
  on : Switches → Switches

def breakers : List Breaker := [
  { name := "Row 6 is gone", view := .noFault, property := .noDoubleStart,
    on := ({ · with ignoreLiveMarker := true }) },
  { name := "oe end writes into any marker", view := .codeFault, property := .resultBelongsToStart,
    stage := twoWriters,
    on := ({ · with endAnyMarker := true }) },
  { name := "Row 8 has no cap", view := .codeFault, property := .startsBounded,
    on := ({ · with noFailureCap := true }) },
  { name := "Known defect: a re-run request loses to an older working marker", view := .noFault,
    property := .inputTakesEffect, on := ({ · with inputKeepsMarker := true }) },
  { name := "Known defect: a late verdict from an older Verifier counts for a newer start", view := .noFault,
    property := .resultBelongsToStart, stage := twoWriters,
    on := ({ · with verdictFromAnyStart := true }) },
  { name := "Known defect: an answer that changes no code loops forever", view := .noFault,
    property := .noDeadEnd, on := ({ · with noRerun := true }) },
  -- The counterexamples this model found in the Design Doc before it was fixed: each switch undoes one fix.
  { name := "Fixed defect: a late push from an expired Owner gives a newer Owner its result",
    view := .codeFault, property := .resultBelongsToStart, stage := twoWriters,
    on := ({ · with ownerResultFromAnyStart := true }) },
  { name := "Fixed defect: a re-run request after an answer that changes no code starts an Owner",
    view := .noFault, property := .inputTakesEffect, on := ({ · with answerOutlivesRerun := true }) },
  { name := "Fixed defect: a head with no verdict takes no re-run request", view := .noFault,
    property := .noDeadEnd, on := ({ · with rerunOnlyOnFailure := true }) },
  { name := "Fixed defect: a draft whose head has a success takes no re-run request", view := .noFault,
    property := .noDeadEnd, on := ({ · with draftTakesNoRerun := true }) },
  { name := "Fixed defect: a success on a draft waits for a merge", view := .noFault,
    property := .noDeadEnd, on := ({ · with draftWaitsMerge := true }) },
  { name := "Fixed defect: a re-run request or an answer that changes no code leaves an older request",
    view := .noFault, property := .noDeadEnd, on := ({ · with requestOutlivesInput := true }) },
  { name := "oe verdict marks ready on a success that verified nothing", view := .codeFault,
    property := .readyOnlyWhenJudged, on := ({ · with markReadyOnAnySuccess := true }) },
  { name := "oe verdict marks ready whatever start the marker holds", view := .codeFault,
    property := .notReadyWhileRepaired, stage := twoWriters,
    on := ({ · with markReadyFromAnyStart := true }) },
  { name := "oe verdict marks ready over the person's draft", view := .codeFault,
    property := .personDraftHolds, on := ({ · with markReadyOverPersonDraft := true }) },
  { name := "Fixed defect: a merged PR whose branch GitHub deleted is no PR", view := .codeFault,
    property := .noRedoAfterMerge, on := ({ · with deletedBranchIsNoPr := true }) },
  { name := "Rejected fix: any answer after the merge releases the merged PR", view := .codeFault,
    property := .noRedoAfterMerge, on := ({ · with anyAnswerReleases := true }) },
  { name := "Rejected fix: an answer to any wait after the merge's hold releases the merged PR",
    view := .codeFault, property := .noRedoAfterMerge, stage := twoWriters,
    on := ({ · with answerAfterMergeHoldReleases := true }) },
  { name := "No answer releases a merged PR", view := .codeFault, property := .noDeadEnd,
    on := ({ · with neverReleases := true }) }
]

/-- The Design Doc with the fix of each known counterexample of the view applied, so a known counterexample
does not hide what a switch breaks. -/
def fixed (known : List Known) (view : View) : Switches :=
  (known.filter fun k => k.view == view && !k.skew).foldl (fun sw k => k.fix sw) {}

/-- `held` names the properties that hold without the switch. -/
def checkBreaker (known : List Known) (held : List Property) (b : Breaker) : IO Unit := do
  if !held.contains b.property then
    throw (IO.userError s!"switch \"{b.name}\": {b.property.name} already breaks without it")
  let cfg : Config := { view := b.view, sw := b.on (fixed known b.view), maxAgents := b.stage.writers }
  match ← breakPath b.property b.stage cfg (stopOn := b.property) with
  | some path => IO.println s!"switch \"{b.name}\" breaks {b.property.name}\n{showPath path}"
  | none => throw (IO.userError s!"switch \"{b.name}\" no longer breaks {b.property.name}")

def checkBreakers (known : List Known) : IO Unit := do
  for p in Property.all do
    if !breakers.any (·.property == p) then throw (IO.userError s!"no switch breaks {p.name}")
  for stage in (breakers.map (·.stage)).eraseDups do
    for view in [View.codeFault, .noFault] do
      let (_, _, rows) ← judge [] stage { view, sw := fixed known view, maxAgents := stage.writers }
      let held := rows.filterMap fun (p, found, _) => if found.isNone then some p else none
      for b in breakers.filter fun b => b.stage == stage && b.view == view do checkBreaker known held b

end OE
