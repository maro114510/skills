import Std.Data.HashMap
import OrchestrateEpic.Pack

/-!
# The nine properties and the search

The properties are those of `docs/design/design-verification.md` § Properties. Each check returns the
shortest event path, from the start of the Issue, to the state that breaks it.
-/

namespace OE

inductive Property
  | noDoubleStart
  | resultBelongsToStart
  | inputTakesEffect
  | noDeadEnd
  | startsBounded
  | readyOnlyWhenJudged
  | notReadyWhileRepaired
  | personDraftHolds
  | noRedoAfterMerge
  deriving BEq, Repr, DecidableEq

def Property.all : List Property :=
  [.noDoubleStart, .resultBelongsToStart, .inputTakesEffect, .noDeadEnd, .startsBounded,
   .readyOnlyWhenJudged, .notReadyWhileRepaired, .personDraftHolds, .noRedoAfterMerge]

def Property.name : Property → String
  | .noDoubleStart => "No double start"
  | .resultBelongsToStart => "A result belongs to its start"
  | .inputTakesEffect => "A person's input takes effect"
  | .noDeadEnd => "No dead end"
  | .startsBounded => "Starts are bounded"
  | .readyOnlyWhenJudged => "Ready only when judged"
  | .notReadyWhileRepaired => "Not ready while repaired"
  | .personDraftHolds => "The person's draft holds"
  | .noRedoAfterMerge => "No redo after a merge"

/-! ## The properties of one event

Seven properties hold or break on one event, from `s` to `t`, so the search checks them as it goes. The start
of the Issue has no marker and no PR, so it breaks none of them. -/

/-- "No agent starts while the working marker is live" -/
def doubleStart (cfg : Config) (s : St) (e : Event) : Bool := e.isStart && markerLive cfg s

/-- "A push, a question, or a verdict gives a result, or ends a marker, only for the start that produced
it" -/
def foreignResult (cfg : Config) (t : St) : Bool :=
  t.marker.any fun m => m.endedBy.any (· != m.start) || (resultSources cfg t m).any (· != m.start)

/-- "After an answer or a re-run request, the next read starts the agent it asks for, unless a fact newer
than the input, or a fact about the Issue, its dependencies, the PR's state, or CI, decides first".
The read right after the input has no fact newer than it. The facts about CI are a pending or failed check
on the head and the cap on failed checks. -/
def inputIgnored (cfg : Config) (e : Event) (t : St) : Bool :=
  let ignored (asked : Action) : Bool :=
    let d := decide cfg t
    let ciFact := (head? t).any (fun h => h.ci != .success) || (d.row == 8 && d.action == .hold)
    -- DD row 3 reads the PR's state: a PR merged with the Issue open.
    let prFact := d.row == 3
    d.action != asked && !ciFact && !prFact
  match e with
  | .answer _ => ignored .startOwner
  | .rerun => ignored .startVerifier
  | _ => false

/-- "oe marks a PR ready for review only on a head with a success verdict that verified something" -/
def readiedUnjudged (s t : St) : Bool := !s.ready && t.ready && !(headVerdict t).any (·.verified)

/-- "From the start of an Owner until the next Verifier start, the PR is not ready for review by oe": the
marker is an Owner's from its start until a Verifier's start replaces it. -/
def readyWhileRepaired (t : St) : Bool := t.ready && t.marker.any (·.role == .owner)

/-- "A PR whose latest conversion to a draft the person made is never marked ready by oe" -/
def readyOverPersonDraft (t : St) : Bool := t.ready && t.personDraft

/-- "After a PR merges with the Issue open, no agent starts until the person answers the hold oe wrote for
that merge, or a PR from the branch opens": `mergedOpen` stays set until either. -/
def redoAfterMerge (s : St) (e : Event) : Bool := e.isStart && s.mergedOpen

/-- Whether the event `e` from `s` to `t` breaks the property. The last two need the whole graph. -/
def Property.brokenBy (cfg : Config) (s : St) (e : Event) (t : St) : Property → Bool
  | .noDoubleStart => doubleStart cfg s e
  | .resultBelongsToStart => foreignResult cfg t
  | .inputTakesEffect => inputIgnored cfg e t
  | .readyOnlyWhenJudged => readiedUnjudged s t
  | .notReadyWhileRepaired => readyWhileRepaired t
  | .personDraftHolds => readyOverPersonDraft t
  | .noRedoAfterMerge => redoAfterMerge s e
  | .noDeadEnd | .startsBounded => false

/-! ## The search -/

structure Graph where
  /-- Every state found, as `pack` writes it. -/
  packed : Array ByteArray
  /-- Outgoing events of each state, by state index. A search that stopped has none for the last states. -/
  edges : Array (Array (Event × Nat))
  /-- The event that first reached each state in breadth-first order, so a path back is a shortest one. -/
  parent : Array (Option (Nat × Event))
  /-- For each property an event broke, the first such event in breadth-first order, from one state to the
  other. -/
  broken : List (Property × Nat × Event × Nat) := []

def Graph.size (g : Graph) : Nat := g.packed.size

def Graph.state (g : Graph) (i : Nat) : St := unpack g.packed[i]!

/-- Whether the search took every event of state `i`. -/
def Graph.expanded (g : Graph) (i : Nat) : Bool := i < g.edges.size

/-- Whether the graph holds every reachable state. -/
def Graph.complete (g : Graph) : Bool := g.edges.size == g.size

def Graph.out (g : Graph) (i : Nat) : Array (Event × Nat) := g.edges.getD i #[]

/-- Breadth-first search over the reachable states. It stops once it found `limit` states, or once an event
broke `stopOn`. -/
def explore (cfg : Config) (limit : Nat) (stopOn : Option Property := none) : Except String Graph := Id.run do
  let s0 := pack (normalize init)
  let mut index : Std.HashMap ByteArray Nat := Std.HashMap.emptyWithCapacity.insert s0 0
  let mut packed : Array ByteArray := #[s0]
  let mut parent : Array (Option (Nat × Event)) := #[none]
  let mut edges : Array (Array (Event × Nat)) := #[]
  let mut broken : List (Property × Nat × Event × Nat) := []
  let mut i := 0
  while i < packed.size && packed.size < limit && !broken.any (some ·.1 == stopOn) do
    let s := unpack packed[i]!
    let mut out : Array (Event × Nat) := #[]
    for (e, t) in step cfg s do
      let b := pack t
      if unpack b != t then return .error s!"packing loses a state: {repr t}"
      let j := index[b]?.getD packed.size
      if j == packed.size then
        index := index.insert b j
        packed := packed.push b
        parent := parent.push (some (i, e))
      out := out.push (e, j)
      for p in Property.all do
        if p.brokenBy cfg s e t && !broken.any (·.1 == p) then broken := (p, i, e, j) :: broken
    edges := edges.push out
    i := i + 1
  return .ok { packed, edges, parent, broken }

/-- A path as the events taken and the state each one reaches. -/
abbrev Path := List (Event × Nat)

def Graph.pathTo (g : Graph) (j : Nat) : Path := Id.run do
  let mut path : Path := []
  let mut k := j
  for _ in [0:g.size] do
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
    for (e, v) in g.out u do
      if !ok e || prev.contains v || v == src then continue
      prev := prev.insert v (u, e)
      if v == dst then
        let mut path : Path := []
        let mut k := dst
        for _ in [0:g.size] do
          match prev[k]? with
          | some (p, e') => path := (e', k) :: path; k := p; if k == src then break
          | none => break
        return some path
      queue := queue.push v
  return none

/-- The events a path to completion may use: agent results, CI results, time passing, and the person's
replies the view allows. An agent dying and the clock moving are left out, since nobody can count on them.
A request is no reply, so it is left out too. -/
def Event.helps : Event → Bool
  | .agentDies _ | .skewTo _ | .personDrafts | .request => false
  | _ => true

/-- An Issue can reach completion through a closing merge or by the person closing it when the merge
hold asks whether any work remains. The graph contains only the replies allowed by the chosen view. A state
whose events the search did not take may complete, so a search that stopped reports no false dead end. -/
def canComplete (g : Graph) : Array Bool := Id.run do
  let n := g.size
  let mut back : Array (Array Nat) := Array.replicate n #[]
  for i in [0:n] do
    for (e, j) in g.out i do
      if e.helps then back := back.modify j (·.push i)
  let mut good : Array Bool := (Array.range n).map fun i => !g.expanded i || (g.state i).completed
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
def deadEnd (g : Graph) (good : Array Bool) (i : Nat) : Bool := !good[i]! && !(g.state i).personDraft

def noDeadEnd (g : Graph) : Option Path :=
  let good := canComplete g
  (List.range g.size).find? (deadEnd g good) |>.map g.pathTo

/-- Strongly connected components over the events that are not the person's input, by Kosaraju's
algorithm, iterative so a long path does not overflow the stack. -/
def components (g : Graph) : Array Nat := Id.run do
  let n := g.size
  let fwd (i : Nat) : Array Nat := ((g.out i).filter (!·.1.isInput)).map (·.2)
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
def startsBounded (g : Graph) : Option Path := Id.run do
  let comp := components g
  for i in [0:g.size] do
    for (e, j) in g.out i do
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
        (renumber raw e').label == e.label && normalize t == g.state j) with
    | some (e', t) =>
      let started := if e'.isStart then s!", start {nextId raw}" else ""
      out := out.push (e'.label ++ started); raw := t
    | none => out := out.push e.label; raw := g.state j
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
      match g.packed.findIdx? (· == pack (normalize t)) with
      | none => return none
      | some j => path := path ++ [(renumber raw e, j)]; raw := t
  return some path

/-- Whether `path`, from the start of the Issue, ends where it breaks `p`. -/
def Property.breaksOn (p : Property) (cfg : Config) (g : Graph) (path : Path) : Bool :=
  -- Each event with the state it leaves.
  let steps := (0 :: path.map (·.2)).zip path
  match p with
  | .noDeadEnd => deadEnd g (canComplete g) (path.getLast?.map (·.2) |>.getD 0)
  | .startsBounded =>
    -- A start whose two ends lie in one component of events that are not the person's input.
    let comp := components g
    steps.any fun (i, (e, j)) => e.isStart && comp[i]! == comp[j]!
  | p => steps.getLast?.any fun (i, (e, j)) => p.brokenBy cfg (g.state i) e (g.state j)

/-- A shortest path that breaks `p`. -/
def Property.check (p : Property) (g : Graph) : Option Path :=
  match p with
  | .noDeadEnd => OE.noDeadEnd g
  | .startsBounded => OE.startsBounded g
  | p => (g.broken.find? (·.1 == p)).map fun (_, i, e, j) => g.pathTo i ++ [(e, j)]

end OE
