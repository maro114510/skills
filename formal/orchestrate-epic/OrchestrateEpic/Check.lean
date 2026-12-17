import Std.Data.HashMap
import OrchestrateEpic.Model

/-!
# The search and the nine properties

The properties are those of `docs/design/design-verification.md` § Properties. Each check returns the
shortest event path, from the start of the Issue, to the state that breaks it.
-/

namespace OE

structure Graph where
  states : Array St
  /-- Outgoing events of each state, by state index. -/
  edges : Array (Array (Event × Nat))
  /-- The event that first reached each state in breadth-first order, so a path back is a shortest one. -/
  parent : Array (Option (Nat × Event))

/-- Breadth-first search over every reachable state. Fails past `limit` states. -/
def explore (cfg : Config) (limit : Nat := 400000) : Except String Graph := Id.run do
  let s0 := normalize init
  let mut index : Std.HashMap St Nat := Std.HashMap.emptyWithCapacity.insert s0 0
  let mut states : Array St := #[s0]
  let mut parent : Array (Option (Nat × Event)) := #[none]
  let mut edges : Array (Array (Event × Nat)) := #[]
  let mut i := 0
  while i < states.size do
    if states.size > limit then return .error s!"more than {limit} states"
    let s := states[i]!
    let mut out : Array (Event × Nat) := #[]
    for (e, t) in step cfg s do
      match index[t]? with
      | some j => out := out.push (e, j)
      | none =>
        let j := states.size
        index := index.insert t j
        states := states.push t
        parent := parent.push (some (i, e))
        out := out.push (e, j)
    edges := edges.push out
    i := i + 1
  return .ok { states, edges, parent }

/-- A path as the events taken and the state each one reaches. -/
abbrev Path := List (Event × Nat)

def Graph.pathTo (g : Graph) (j : Nat) : Path := Id.run do
  let mut path : Path := []
  let mut k := j
  for _ in [0:g.states.size] do
    match g.parent[k]! with
    | some (p, e) => path := (e, k) :: path; k := p
    | none => break
  return path

/-- A shortest path from `src` to `dst` over the events `ok` allows. -/
def Graph.pathBetween (g : Graph) (ok : Event → Bool) (src dst : Nat) : Option Path := Id.run do
  let mut prev : Std.HashMap Nat (Nat × Event) := {}
  let mut queue : Array Nat := #[src]
  let mut i := 0
  while i < queue.size do
    let u := queue[i]!
    i := i + 1
    for (e, v) in g.edges[u]! do
      if !ok e || prev.contains v || v == src then continue
      prev := prev.insert v (u, e)
      if v == dst then
        let mut path : Path := []
        let mut k := dst
        for _ in [0:g.states.size] do
          match prev[k]? with
          | some (p, e') => path := (e', k) :: path; k := p; if k == src then break
          | none => break
        return some path
      queue := queue.push v
  return none

inductive Property
  | noDoubleStart
  | markerRecordsMatch
  | inputTakesEffect
  | noDeadEnd
  | startsBounded
  | readyOnlyWhenJudged
  | notReadyWhileRepaired
  | personDraftHolds
  | noRedoAfterMerge
  deriving BEq, Repr, DecidableEq

def Property.all : List Property :=
  [.noDoubleStart, .markerRecordsMatch, .inputTakesEffect, .noDeadEnd, .startsBounded,
   .readyOnlyWhenJudged, .notReadyWhileRepaired, .personDraftHolds, .noRedoAfterMerge]

def Property.name : Property → String
  | .noDoubleStart => "No double start"
  | .markerRecordsMatch => "Working markers use matching records"
  | .inputTakesEffect => "A person's input takes effect"
  | .noDeadEnd => "No dead end"
  | .startsBounded => "Starts are bounded"
  | .readyOnlyWhenJudged => "Ready only when judged"
  | .notReadyWhileRepaired => "Not ready while repaired"
  | .personDraftHolds => "The person's draft holds"
  | .noRedoAfterMerge => "No redo after a merge"

/-- The first state in breadth-first order where `bad` holds, with the event that leads out of it. -/
def firstEdge (g : Graph) (bad : St → Event → Nat → Bool) : Option Path := Id.run do
  for i in [0:g.states.size] do
    for (e, j) in g.edges[i]! do
      if bad g.states[i]! e j then return some (g.pathTo i ++ [(e, j)])
  return none

def firstState' (g : Graph) (bad : Nat → Bool) : Option Path := Id.run do
  for i in [0:g.states.size] do
    if bad i then return some (g.pathTo i)
  return none

def firstState (g : Graph) (bad : St → Bool) : Option Path := firstState' g (bad g.states[·]!)

/-- "No agent starts while the working marker is live" -/
def doubleStart (cfg : Config) (_g : Graph) (s : St) (e : Event) (_j : Nat) : Bool :=
  e.isStart && markerLive cfg s

def noDoubleStart (cfg : Config) (g : Graph) : Option Path := firstEdge g (doubleStart cfg g)

/-- An Owner result and a marker end are tied to the start ID. A Verifier result is tied to the
marker SHA and the verdict that Counting admits. -/
def mismatchedMarkerRecords (cfg : Config) (s : St) : Bool :=
  s.marker.any fun m =>
    let results := resultSources cfg s m
    m.endedBy.any (· != m.start) || match m.role with
    | .owner => results.any (· != m.start)
    | .verifier =>
      let expected := (m.sha.bind (commit? s)).bind (verdictOf s)
      results != (expected.map (·.src)).toList

def markerRecordsMatch (cfg : Config) (g : Graph) : Option Path :=
  firstState g (mismatchedMarkerRecords cfg)

/-- "After an answer or a re-run request, the next read starts the agent it asks for, unless a fact newer
than the input, or a fact about the Issue, its dependencies, the PR's state, or CI, decides first".
The read right after the input has no fact newer than it. The facts about CI are a pending or failed check
on the head and the cap on failed checks. -/
def inputIgnored (cfg : Config) (g : Graph) (_s : St) (e : Event) (j : Nat) : Bool :=
  let t := g.states[j]!
  let d := decide cfg t
  let ciFact := (head? t).any (fun h => h.ci != .success) || (d.row == 8 && d.action == .hold)
  -- DD row 3 reads the PR's state: a PR merged with the Issue open.
  let prFact := d.row == 3
  match e with
  | .answer _ => d.action != .startOwner && !ciFact && !prFact
  | .rerun => d.action != .startVerifier && !ciFact && !prFact
  | _ => false

def inputTakesEffect (cfg : Config) (g : Graph) : Option Path := firstEdge g (inputIgnored cfg g)

/-- The events a path to completion may use: agent results, CI results, time passing, and the person's
replies the view allows. An agent dying and the clock moving are left out, since nobody can count on them.
A request is no reply, so it is left out too. -/
def Event.helps : Event → Bool
  | .agentDies _ | .skewTo _ | .personDrafts | .request => false
  | _ => true

/-- An Issue can reach completion through a closing merge or by the person closing it when the merge
hold asks whether any work remains. The graph contains only the replies allowed by the chosen view. -/
def canComplete (g : Graph) : Array Bool := Id.run do
  let n := g.states.size
  let mut back : Array (Array Nat) := Array.replicate n #[]
  for i in [0:n] do
    for (e, j) in g.edges[i]! do
      if e.helps then back := back.modify j (·.push i)
  let mut good : Array Bool := g.states.map (·.completed)
  let mut queue : Array Nat := (Array.range n).filter (good[·]!)
  let mut k := 0
  while k < queue.size do
    let v := queue[k]!
    k := k + 1
    for u in back[v]! do
      if !good[u]! then
        good := good.set! u true
        queue := queue.push u
  return good

/-- "A state after the person ... converted the PR to a draft is the person's own decision and is not
checked" -/
def deadEnd (g : Graph) (good : Array Bool) (i : Nat) : Bool := !good[i]! && !g.states[i]!.personDraft

def noDeadEnd (_cfg : Config) (g : Graph) : Option Path :=
  let good := canComplete g
  firstState' g (deadEnd g good)

/-- "oe marks a PR ready for review only on a head with a success verdict that verified something" -/
def readiedUnjudged (_g : Graph) (s : St) (_e : Event) (t : St) : Bool :=
  !s.ready && t.ready && !(headVerdict t).any (·.verified)

def readyOnlyWhenJudged (g : Graph) : Option Path :=
  firstEdge g fun s e j => readiedUnjudged g s e g.states[j]!

/-- "From the start of an Owner until the next Verifier start, the PR is not ready for review by oe": the
marker is an Owner's from its start until a Verifier's start replaces it. -/
def readyWhileRepaired (s : St) : Bool := s.ready && s.marker.any (·.role == .owner)

/-- "A PR whose latest conversion to a draft the person made is never marked ready by oe" -/
def readyOverPersonDraft (s : St) : Bool := s.ready && s.personDraft

/-- "After a PR merges with the Issue open, no agent starts until the person answers the hold oe wrote for
that merge, or a PR from the branch opens": `mergedOpen` stays set until either. -/
def redoAfterMerge (s : St) (e : Event) (_j : Nat) : Bool := e.isStart && s.mergedOpen

/-- Strongly connected components over the events that are not the person's input, by Kosaraju's
algorithm, iterative so a long path does not overflow the stack. -/
def components (g : Graph) : Array Nat := Id.run do
  let n := g.states.size
  let fwd (i : Nat) : Array Nat := (g.edges[i]!.filter (!·.1.isInput)).map (·.2)
  let mut back : Array (Array Nat) := Array.replicate n #[]
  for i in [0:n] do
    for j in fwd i do back := back.modify j (·.push i)
  let mut seen : Array Bool := Array.replicate n false
  let mut order : Array Nat := #[]
  for r in [0:n] do
    if seen[r]! then continue
    seen := seen.set! r true
    let mut stack : Array (Nat × Nat) := #[(r, 0)]
    while h : stack.size > 0 do
      let (u, k) := stack[stack.size - 1]
      let next := fwd u
      if k < next.size then
        stack := stack.set! (stack.size - 1) (u, k + 1)
        let v := next[k]!
        if !seen[v]! then
          seen := seen.set! v true
          stack := stack.push (v, 0)
      else
        order := order.push u
        stack := stack.pop
  let mut comp : Array Nat := Array.replicate n n
  let mut c := 0
  for r in order.reverse do
    if comp[r]! != n then continue
    comp := comp.set! r c
    let mut stack : Array Nat := #[r]
    while h : stack.size > 0 do
      let u := stack[stack.size - 1]
      stack := stack.pop
      for v in back[u]! do
        if comp[v]! == n then
          comp := comp.set! v c
          stack := stack.push v
    c := c + 1
  return comp

/-- "Between two inputs from the person, the number of agent starts is bounded": no cycle of events that
are not the person's input holds a start. The path ends by going round that cycle once. -/
def startsBounded (_cfg : Config) (g : Graph) : Option Path := Id.run do
  let comp := components g
  for i in [0:g.states.size] do
    for (e, j) in g.edges[i]! do
      if e.isStart && comp[i]! == comp[j]! then
        let back := (g.pathBetween (!·.isInput) j i).getD []
        return some (g.pathTo i ++ [(e, j)] ++ back)
  return none

/-- The labels of a path, replayed from the start without renumbering, so a start or a commit keeps one
number along the whole path. -/
def labels (cfg : Config) (g : Graph) (path : Path) : List String := Id.run do
  let mut raw := init
  let mut out : Array String := #[]
  for (e, j) in path do
    -- Two events can reach one state, so match the event the path took, not only the state.
    match (rawStep cfg raw).find? (fun (e', t) =>
        (renumber raw e').label == e.label && normalize t == g.states[j]!) with
    | some (e', t) =>
      let started := if e'.isStart then s!", start {nextId raw}" else ""
      out := out.push (e'.label ++ started); raw := t
    | none => out := out.push e.label; raw := g.states[j]!
  return out.toList

/-- The path in `g` whose labels are `shown`, or none when no run of the model prints them. -/
def replay (cfg : Config) (g : Graph) (shown : List String) : Option Path := Id.run do
  let mut raw := init
  let mut path : Path := []
  for want in shown do
    let label (e : Event) := e.label ++ (if e.isStart then s!", start {nextId raw}" else "")
    match (rawStep cfg raw).find? (label ·.1 == want) with
    | none => return none
    | some (e, t) =>
      match g.states.findIdx? (· == normalize t) with
      | none => return none
      | some j => path := path ++ [(renumber raw e, j)]; raw := t
  return some path

/-- Whether `path`, from the start of the Issue, ends where it breaks `p`. -/
def Property.breaksOn (p : Property) (cfg : Config) (g : Graph) (path : Path) : Bool :=
  let ends := path.getLast?.map (·.2) |>.getD 0
  let lastEdge (bad : St → Event → Nat → Bool) : Bool :=
    match path.reverse with
    | (e, j) :: rest => bad g.states[(rest.head?.map (·.2)).getD 0]! e j
    | [] => false
  match p with
  | .noDoubleStart => lastEdge (doubleStart cfg g)
  | .markerRecordsMatch => mismatchedMarkerRecords cfg g.states[ends]!
  | .inputTakesEffect => lastEdge (inputIgnored cfg g)
  | .noDeadEnd => deadEnd g (canComplete g) ends
  | .readyOnlyWhenJudged => lastEdge fun s e j => readiedUnjudged g s e g.states[j]!
  | .notReadyWhileRepaired => readyWhileRepaired g.states[ends]!
  | .personDraftHolds => readyOverPersonDraft g.states[ends]!
  | .noRedoAfterMerge => lastEdge redoAfterMerge
  | .startsBounded =>
    -- A start whose two ends lie in one component of events that are not the person's input.
    let comp := components g
    let froms := 0 :: path.map (·.2)
    (froms.zip path).any fun (i, (e, j)) => e.isStart && comp[i]! == comp[j]!

def Property.check (p : Property) (cfg : Config) (g : Graph) : Option Path :=
  match p with
  | .noDoubleStart => OE.noDoubleStart cfg g
  | .markerRecordsMatch => OE.markerRecordsMatch cfg g
  | .inputTakesEffect => OE.inputTakesEffect cfg g
  | .noDeadEnd => OE.noDeadEnd cfg g
  | .startsBounded => OE.startsBounded cfg g
  | .readyOnlyWhenJudged => OE.readyOnlyWhenJudged g
  | .notReadyWhileRepaired => firstState g readyWhileRepaired
  | .personDraftHolds => firstState g readyOverPersonDraft
  | .noRedoAfterMerge => firstEdge g redoAfterMerge

end OE
