import Std.Data.HashMap

/-!
# One Issue of orchestrate-epic

The model holds one Issue, as `docs/design/design-verification.md` § Scope says, and is written from
`docs/design/orchestrate-epic.md` alone. Each rule quotes the Design Doc text it encodes, marked `DD:`.

Times: every event GitHub records takes the next time `now + 4`. A time the host writes, the start time
of the working marker, is that time plus `5 * skew`, so with a skew it lands after the next event or
before the previous one. No two records share a time, so "newer than" is never a tie.
-/

namespace OE

inductive Role | owner | verifier
  deriving BEq, Hashable, Repr, DecidableEq

/-- What an answer asks for, or `request` when the latest of them is a request, which an Owner reads as
DD: "It counts as an answer for ... what the next Owner reads". -/
inductive Kind | change | noCode | request
  deriving BEq, Hashable, Repr, DecidableEq

/-- The view the person keeps for "No dead end" in `design-verification.md` § Properties. -/
inductive View | codeFault | noFault
  deriving BEq, Hashable, Repr, DecidableEq

inductive Ci | pending | success | failure
  deriving BEq, Hashable, Repr, DecidableEq

structure Verdict where
  time : Nat
  success : Bool
  src : Nat
  /-- DD: "A success verified something when the Verifier observed at least one criterion" fails. -/
  nothing : Bool := false
  deriving BEq, Hashable, Repr

def Verdict.verified (v : Verdict) : Bool := v.success && !v.nothing

structure Commit where
  sha : Nat
  pushedAt : Nat
  src : Nat
  ci : Ci
  /-- Pushed by an Owner that started after an answer asking for a code change. -/
  fixed : Bool
  /-- Its check can fail: it is the first commit pushed after a repair starts. -/
  mayFail : Bool
  /-- Its failed check was rerun, by oe or by the person: DD: "GitHub counts the attempts of a run, whoever
  reran it". -/
  rerun : Bool := false
  /-- The latest verify status other than pending. -/
  verdict : Option Verdict
  /-- Pushed by an Owner that read every request not cancelled since, so DD: "each request in it is judged
  as a criterion" passes on it. -/
  meetsRequest : Bool := true
  deriving BEq, Hashable, Repr

/-- DD: "One hidden line at the end of the Issue body, holding the role, the start time, a unique start ID,
the SHA for a Verifier", and DD: "The end time is the GitHub timestamp of the first trusted end record for
the current start ID" -/
structure Marker where
  role : Role
  start : Nat
  startAt : Nat
  sha : Option Nat
  endAt : Option Nat
  /-- The start whose end record gave `endAt`. -/
  endedBy : Option Nat
  /-- DD: "stays live for `marker_grace` after the end" has passed. -/
  graceOver : Bool
  /-- DD: "`marker_ttl` passes since its start time" has passed. -/
  expired : Bool
  deriving BEq, Hashable, Repr

/-- An agent start that can still write its result or end. -/
structure Agent where
  id : Nat
  role : Role
  sha : Option Nat
  /-- The latest answer or request when it started, which the Owner reads on the Issue. -/
  answerAtStart : Option Kind
  /-- The decisions section was not empty when it started. -/
  decidedAtStart : Bool
  emitted : Bool
  ended : Bool
  /-- For an Owner, its next push meets the current requests. For a Verifier, its SHA meets the requests
  it read at the start. -/
  meetsRequest : Bool := true
  deriving BEq, Hashable, Repr

structure Question where
  time : Nat
  src : Nat
  deriving BEq, Hashable, Repr

structure St where
  now : Nat := 10
  skew : Int := 0
  /-- The PR's commits, oldest first; the head is the last. Empty while no PR exists. -/
  commits : List Commit := []
  marker : Option Marker := none
  agents : List Agent := []
  questions : List Question := []
  /-- The latest hold or question. -/
  waitAt : Option Nat := none
  answer : Option (Nat × Kind) := none
  rerunAt : Option Nat := none
  /-- The latest request not cancelled. DD: "A record the session writes from a change the person asks for
  in its conversation" -/
  request : Option Nat := none
  /-- An Owner started on an open PR, and no commit was pushed since. -/
  repairOpen : Bool := false
  /-- DD: "An answer, a request, or a re-run request recorded through oe appends its decision to a decisions
  section of the Issue body", and "it takes precedence over the criteria it contradicts". A request adds a
  change and contradicts no criterion, so only an answer that changes no code and a re-run request set it. -/
  decided : Bool := false
  /-- The Issue was closed as completed, by the merge or by the person afterward. -/
  completed : Bool := false
  /-- A merge left the Issue open, GitHub deleted the PR's branch, and neither an answer released the PR nor
  a new PR opened since. It stays set after a switch drops the PR, so "No redo after a merge" still sees
  the merge. -/
  mergedOpen : Bool := false
  /-- A new PR superseded an unanswered merge. The model bounds outstanding merges to one. -/
  mergeSuperseded : Bool := false
  /-- The wait the person answers next is the hold row 3 wrote for that merge. -/
  mergeHold : Bool := false
  /-- Row 3 wrote its hold for that merge, whatever wait came after it. -/
  mergeHeld : Bool := false
  /-- DD: "An Owner opens every PR as a draft, and oe marks it ready for review only on a judged head" -/
  ready : Bool := false
  /-- The person made the PR's latest conversion to a draft. -/
  personDraft : Bool := false
  deriving BEq, Hashable, Repr, Inhabited

/-- A switch changes one rule. All off is the Design Doc as written. -/
structure Switches where
  /-- Breaks "No double start": row 6 is gone. -/
  ignoreLiveMarker : Bool := false
  /-- Breaks "A result belongs to its start": an end record counts for whatever start the marker holds. -/
  endAnyMarker : Bool := false
  /-- Breaks "Starts are bounded": row 8 never holds on the cap. -/
  noFailureCap : Bool := false
  /-- Known defect: a re-run request that loses to an older working marker. -/
  inputKeepsMarker : Bool := false
  /-- Known defect: a late verdict from an older Verifier counted for a newer start. It restores the defect
  by undoing the Design Doc's fix for it: a verdict gives a Verifier's marker its result whoever wrote it. -/
  verdictFromAnyStart : Bool := false
  /-- Known defect: an answer that changes no code loops forever for a person who sees no fault. -/
  noRerun : Bool := false
  /-- Restores a defect the Design Doc fixed: a push or a question gives an Owner's marker its result
  whoever wrote it. -/
  ownerResultFromAnyStart : Bool := false
  /-- Restores a defect the Design Doc fixed: an answer stays a repair signal after a re-run request newer
  than it. -/
  answerOutlivesRerun : Bool := false
  /-- Restores a defect the Design Doc fixed: oe question accepts a re-run request only while the head has
  a failure verdict. -/
  rerunOnlyOnFailure : Bool := false
  /-- Breaks "Ready only when judged": oe verdict marks the PR ready on a success that verified nothing. -/
  markReadyOnAnySuccess : Bool := false
  /-- Breaks "Not ready while repaired": oe verdict marks the PR ready whatever start the marker holds. -/
  markReadyFromAnyStart : Bool := false
  /-- Breaks "The person's draft holds": oe verdict marks the PR ready over the person's conversion. -/
  markReadyOverPersonDraft : Bool := false
  /-- Restores a defect the Design Doc fixed: a draft whose head has a success that verified something takes
  no re-run request, so once an Owner start converts it, nothing marks it ready again. -/
  draftTakesNoRerun : Bool := false
  /-- Restores a defect the Design Doc fixed: a success that oe did not mark ready, such as one that verified
  nothing or a late one from a replaced start, waits for a merge at row 13 though the PR stays a draft. -/
  draftWaitsMerge : Bool := false
  /-- Restores a defect the Design Doc fixed: a re-run request or an answer that changes no code leaves an
  older request in place, so a person who sees no fault cannot withdraw it. -/
  requestOutlivesInput : Bool := false
  /-- Restores a defect the Design Doc fixed: a merged PR whose branch GitHub deleted is no PR, so an Owner
  starts the Issue over. -/
  deletedBranchIsNoPr : Bool := false
  /-- A rejected fix: any answer after the merge releases the merged PR, including one to a hold or a question
  written before it. -/
  anyAnswerReleases : Bool := false
  /-- A rejected fix: an answer to any wait after the merge's hold releases the merged PR, such as one to an
  Owner's question written after that hold. -/
  answerAfterMergeHoldReleases : Bool := false
  /-- Breaks "No dead end": no answer releases a merged PR, so the Issue is held at row 3 for good. -/
  neverReleases : Bool := false
  deriving BEq, Hashable, Repr

structure Config where
  view : View
  /-- Clock skew between the host and GitHub is an event. -/
  skew : Bool := false
  sw : Switches := {}
  /-- Agent starts that can still write a result at once; a start past it drops the oldest, which never writes. -/
  maxAgents : Nat := 2
  deriving Repr

/-! ## Reading the state -/

def newer (t : Nat) : Option Nat → Bool
  | none => true
  | some u => t > u

def answerAt (s : St) : Option Nat := s.answer.map (·.1)

/-- The latest answer or request. DD: "It counts as an answer for the repair signals, row 8's cap, the
failure verdict's once, and what the next Owner reads, never for row 2 or a marker" -/
def countedAt (s : St) : Option Nat :=
  match answerAt s, s.request with
  | some a, some r => some (max a r)
  | a, r => a <|> r

/-- What the next Owner reads: the kind of the latest answer, or `request` when a request is newer. -/
def countedKind (s : St) : Option Kind :=
  match s.answer, s.request with
  | some (a, k), some r => if r > a then some .request else some k
  | some (_, k), none => some k
  | none, some _ => some .request
  | none, none => none

def head? (s : St) : Option Commit := s.commits.getLast?

def commit? (s : St) (sha : Nat) : Option Commit := s.commits.find? (·.sha == sha)

/-- DD: "A SHA's verdict is its latest verify status other than pending that is newer than the latest
re-run request, so the request is used once and an older verdict counts as none. Both times are GitHub's" -/
def verdictOf (s : St) (c : Commit) : Option Verdict :=
  match c.verdict with
  | some v => if newer v.time s.rerunAt then some v else none
  | none => none

def headVerdict (s : St) : Option Verdict := (head? s).bind (verdictOf s)

/-- The starts whose records give the marker its result. -/
def resultSources (cfg : Config) (s : St) (m : Marker) : List Nat :=
  let srcs := match m.role with
    | .owner =>
      -- DD: "An Owner's marker gives its result when an open PR from the branch has a head pushed after
      -- the start time, or the Issue gets a question after it"
      let push := match head? s with
        | some h => if h.pushedAt > m.startAt then [h.src] else []
        | none => []
      let srcs := push ++ (s.questions.filter (·.time > m.startAt)).map (·.src)
      -- DD: "A push, a question, or a verdict gives a marker its result only when the start the marker
      -- records wrote it"
      if cfg.sw.ownerResultFromAnyStart then srcs else srcs.filter (· == m.start)
    | .verifier =>
      -- DD: "A Verifier's marker gives its result when its SHA gets a verdict, as Counting reads it"
      match m.sha.bind (commit? s) |>.bind (verdictOf s) with
      | some v => if !cfg.sw.verdictFromAnyStart && v.src != m.start then [] else [v.src]
      | none => []
  srcs

inductive MarkerState | live | endedNoResult | over
  deriving BEq, Repr

def markerState (cfg : Config) (s : St) (m : Marker) : MarkerState :=
  -- DD: "A marker that gives its result never holds the Issue, whether or not it has an end time"
  if !(resultSources cfg s m).isEmpty then .over
  -- DD: "An answer or a re-run request newer than a marker ends it, so it starts the next agent instead
  -- of holding the Issue again"
  else if !cfg.sw.inputKeepsMarker &&
      ((answerAt s).any (· > m.startAt) || s.rerunAt.any (· > m.startAt)) then .over
  else match m.endAt with
    -- DD: "A marker with an end time and no result stays live for `marker_grace` after the end, ... and ended
    -- with no result after that"
    | some _ => if m.graceOver then .endedNoResult else .live
    -- DD: "A marker with no end time is live until it gives its result or `marker_ttl` passes since its start
    -- time, and expired with no result after that"
    | none => if m.expired then .endedNoResult else .live

def markerLive (cfg : Config) (s : St) : Bool :=
  s.marker.any (markerState cfg s · == .live)

/-! ## The next-action table -/

inductive Action | done | waitPerson | waitAgent | hold | startOwner | startVerifier | rerunCi | waitCi | waitMerge
  deriving BEq, Repr

def Action.name : Action → String
  | .done => "mark it done"
  | .waitPerson => "wait on the person"
  | .waitAgent => "wait for the agent"
  | .hold => "hold the Issue"
  | .startOwner => "start an Owner"
  | .startVerifier => "start a Verifier"
  | .rerunCi => "rerun the failed check"
  | .waitCi => "wait for CI"
  | .waitMerge => "wait for an engineer to merge"

structure Decision where
  row : Nat
  action : Action
  deriving BEq, Repr

/-- DD: "no re-run request came since the latest answer", where a request counts as an answer. -/
def rerunSinceAnswer (s : St) : Bool :=
  match s.rerunAt, countedAt s with
  | some r, some a => r > a
  | some _, none => true
  | none, _ => false

/-- Commits of the PR pushed since the latest answer or request, which row 8's cap and the once read. -/
def sinceAnswer (s : St) : List Commit := s.commits.filter (newer ·.pushedAt (countedAt s))

def failedCheck (c : Commit) : Bool := c.ci == .failure

/-- DD: "Repair signals", other than "A check on the PR's head SHA failed" -/
def signalBesidesCheck (cfg : Config) (s : St) : Bool :=
  match head? s with
  -- DD: "No PR exists yet"
  | none => true
  | some h =>
    -- DD: "The PR's head SHA has a failure verdict, no re-run request came since the latest answer, and
    -- no other commit of the PR committed since the latest answer had a failure verdict"
    ((headVerdict s).any (!·.success) && !rerunSinceAnswer s &&
      !((sinceAnswer s).any fun c => c.sha != h.sha && (verdictOf s c).any (!·.success))) ||
    -- DD: "Since the PR's head was pushed, one of these was given" and "An answer recorded through oe, unless
    -- a re-run request came after it", where a request counts as an answer
    ((countedAt s).any (· > h.pushedAt) && (cfg.sw.answerOutlivesRerun || !rerunSinceAnswer s))

/-- DD: "Repair signals" -/
def repairSignal (cfg : Config) (s : St) : Bool :=
  (head? s).any failedCheck || signalBesidesCheck cfg s

/-- DD: "Row 8 does so when failed checks are the only repair signal and each belongs to a GitHub Actions run
on its first attempt". A head has one check, so waiting for the rest of its run is not modeled. -/
def rerunAllowed (cfg : Config) (s : St) : Bool :=
  (head? s).any (fun h => failedCheck h && !h.rerun) && !signalBesidesCheck cfg s

/-- DD: "For each Issue, oe ready reads this table from the top and outputs the action of the first row
that matches." Rows 4 and 5 are absent: the Issue has no dependency. Of row 3, only a PR merged with the
Issue open is kept: the person closes no PR, as "No dead end" assumes. The conflict signal and rows 9 and 10 on a head with no checks are absent, since
no property cited needs them. -/
def decide (cfg : Config) (s : St) : Decision :=
  -- DD row 1: "The Issue is closed | Mark it done"
  if s.completed then ⟨1, .done⟩
  -- DD row 2: "A hold or a question is newer than the latest answer and the latest re-run request | Wait
  -- on the person"
  else if s.waitAt.any (fun w => newer w (answerAt s) && newer w s.rerunAt) then ⟨2, .waitPerson⟩
  -- DD row 3: "The PR was closed without merging, or merged with the Issue open | Hold the Issue"
  else if s.mergedOpen && (head? s).isSome then ⟨3, .hold⟩
  -- DD row 6: "The working marker is live | Wait for the agent"
  else if !cfg.sw.ignoreLiveMarker && markerLive cfg s then ⟨6, .waitAgent⟩
  -- DD row 7: "The working marker ended or expired with no result | Hold the Issue"
  else if s.marker.any (markerState cfg s · == .endedNoResult) then ⟨7, .hold⟩
  -- DD row 8: "A repair signal below is present | Rerun the failed checks when Check rerun below allows it.
  -- Otherwise hold the Issue when `repair_cap` commits of the PR since the latest answer had a failed check.
  -- Otherwise start an Owner". The model takes `repair_cap` as 3.
  else if repairSignal cfg s then
    if rerunAllowed cfg s then ⟨8, .rerunCi⟩
    else if !cfg.sw.noFailureCap && ((sinceAnswer s).filter failedCheck).length ≥ 3 then ⟨8, .hold⟩
    else ⟨8, .startOwner⟩
  else match head? s with
    | none => ⟨8, .startOwner⟩
    | some h =>
      -- DD row 9: "A check on the PR's head SHA is pending ... | Wait for CI"
      if h.ci == .pending then ⟨9, .waitCi⟩
      else match verdictOf s h with
        -- DD row 11: "The PR's head SHA has no verdict | Start a Verifier"
        | none => ⟨11, .startVerifier⟩
        -- DD row 12: "The PR's head SHA has a failure verdict | Hold the Issue"
        | some v =>
          -- DD row 12: "The PR's head SHA has a failure verdict, or a success verdict while the PR is still a
          -- draft | Hold the Issue". A success that verified nothing leaves the PR a draft.
          if !v.success then ⟨12, .hold⟩
          else if !cfg.sw.draftWaitsMerge && !s.ready then ⟨12, .hold⟩
          -- DD row 13: "The PR's head SHA has a success verdict, and the PR is ready for review | Wait for
          -- an engineer to merge"
          else ⟨13, .waitMerge⟩

/-- DD: "oe question accepts it while the Issue waits on the person and the PR's head has no success
verdict that verified something, as Counting reads it, or the PR is a draft" -/
def rerunAccepted (cfg : Config) (s : St) : Bool :=
  -- DD: "oe question refuses it while the Issue's PR is merged"
  !cfg.sw.noRerun && (decide cfg s).action == .waitPerson && (head? s).isSome && !s.mergedOpen &&
    (if cfg.sw.rerunOnlyOnFailure then (headVerdict s).any (!·.success)
     else !(headVerdict s).any (·.verified) || (!cfg.sw.draftTakesNoRerun && !s.ready))

/-! ## Events -/

inductive Event
  | read (d : Decision)
  | push (agent : Nat)
  | question (agent : Nat)
  | verdict (agent : Nat) (success : Bool) (nothing : Bool)
  | personDrafts
  | agentEnd (agent : Nat)
  | agentDies (agent : Nat)
  | ci (sha : Nat) (success : Bool)
  | personRerunsCi (sha : Nat)
  | grace
  | expire
  | answer (k : Kind)
  | rerun
  | request
  /-- `closes` is false when the PR's closing reference does not close the Issue, such as `Related`. -/
  | merge (closes : Bool)
  | closeCompleted
  | skewTo (k : Int)
  deriving Repr

/-- The person's own inputs, which "Starts are bounded" counts between. DD: "Engineer input is only ... an
answer or a request the session records through oe" -/
def Event.isInput : Event → Bool
  | .answer _ | .rerun | .request | .merge _ | .closeCompleted | .personDrafts | .personRerunsCi _ => true
  | _ => false

def Event.isStart : Event → Bool
  | .read ⟨_, .startOwner⟩ | .read ⟨_, .startVerifier⟩ => true
  | _ => false

def Event.label : Event → String
  | .read d => s!"oe ready row {d.row}: {d.action.name}"
  | .push a => s!"Owner start {a} pushes"
  | .question a => s!"Owner start {a} writes a question"
  | .verdict a ok nothing =>
    s!"Verifier start {a} writes a {if ok then "success" else "failure"} verdict{if nothing then " that verified nothing" else ""}"
  | .personDrafts => "the person converts the PR to a draft"
  | .agentEnd a => s!"start {a} ends, and its watcher runs oe end"
  | .agentDies a => s!"start {a} dies without writing"
  | .ci sha ok => s!"CI on commit {sha} {if ok then "succeeds" else "fails"}"
  | .personRerunsCi sha => s!"the person reruns the failed check on commit {sha}"
  | .grace => "marker_grace passes after the marker's end"
  | .expire => "marker_ttl passes since the marker's start"
  | .answer k => match k with
    | .change => "the person answers that the code must change"
    | .noCode => "the person answers that no code changes"
    | .request => "the person requests a change"
  | .rerun => "the person asks for a re-run"
  | .request => "the person requests a change"
  | .merge closes => if closes then "the person merges" else "the person merges, and the Issue stays open"
  | .closeCompleted => "the person closes the completed Issue"
  | .skewTo k => if k > 0 then "the host clock runs ahead of GitHub" else "the host clock runs behind GitHub"

def tick (s : St) : St × Nat := ({ s with now := s.now + 4 }, s.now + 4)

/-- A time the host writes. -/
def stamp (s : St) (t : Nat) : Nat := ((t : Int) + 5 * s.skew).toNat

def nextId (s : St) : Nat :=
  let ids := s.agents.map (·.id) ++ s.marker.toList.map (·.start)
  ids.foldl max 0 + 1

def nextSha (s : St) : Nat := (s.commits.map (·.sha)).foldl max 0 + 1

def setAgent (s : St) (a : Agent) : St :=
  let agents := s.agents.map fun b => if b.id == a.id then a else b
  { s with agents := agents.filter fun b => !(b.emitted && b.ended) }

def setHead (s : St) (h : Commit) : St :=
  { s with commits := s.commits.dropLast ++ [h] }

/-- The Issue has no PR, so the next Owner opens a new one. -/
def dropPr (s : St) : St :=
  { s with commits := [], ready := false, personDraft := false, repairOpen := false }

/-- DD: "oe start | Runs every step that starts an Owner or a Verifier for one Issue, writes the working
marker" -/
def start (cfg : Config) (s : St) (role : Role) : St :=
  let (s, t) := tick s
  let id := nextId s
  let head := if role == .verifier then head? s else none
  let sha := head.map (·.sha)
  let a : Agent := { id, role, sha, answerAtStart := countedKind s, decidedAtStart := s.decided,
                     emitted := false, ended := false, meetsRequest := head.all (·.meetsRequest) }
  let kept := if s.agents.length ≥ cfg.maxAgents then s.agents.drop 1 else s.agents
  -- DD: "oe start converts a PR that is ready for review back to a draft when it starts an Owner, and
  -- writes the time of the conversion into the marker", so the latest conversion is oe's, not the person's.
  let ready := s.ready && role != .owner
  { s with agents := kept ++ [a], ready,
           repairOpen := s.repairOpen || (role == .owner && (head? s).isSome),
           marker := some { role, start := id, startAt := stamp s t, sha, endAt := none, endedBy := none,
                            graceOver := false, expired := false } }

/-- The Owner pushes only what the person's view allows. -/
def mayPush (cfg : Config) (a : Agent) : Bool :=
  match cfg.view with
  -- design-verification.md: "answers that no code changes, after which the Owner pushes nothing"
  | .noFault => a.answerAtStart != some .noCode
  | .codeFault => true

/-- The verdict a Verifier reaches on the commit it judges. -/
def passes (cfg : Config) (a : Agent) (c : Commit) : Bool :=
  -- DD: "each request in it is judged as a criterion"
  a.meetsRequest && match cfg.view with
  | .codeFault => c.fixed
  -- DD: "The Issue body's decisions section takes precedence over the criteria it contradicts"
  | .noFault => a.decidedAtStart

def agentEvents (cfg : Config) (s : St) (a : Agent) : List (Event × St) :=
  let writes : List (Event × St) :=
    if a.emitted then [] else
    match a.role with
    | .owner =>
      let push :=
        if mayPush cfg a then
          -- DD: Counting selects the latest open PR. The earlier merge still has no answer.
          let s := if s.mergedOpen then
              { dropPr s with mergedOpen := false, mergeSuperseded := true, mergeHold := false, mergeHeld := false }
            else s
          let (s', t) := tick s
          -- A push from an Owner a request started is not `fixed`, a conservative reading for codeFault.
          let c : Commit := { sha := nextSha s', pushedAt := t, src := a.id, ci := .pending,
                              fixed := a.answerAtStart == some .change, mayFail := s'.repairOpen,
                              verdict := none, meetsRequest := a.meetsRequest }
          [(.push a.id, setAgent { s' with commits := s'.commits ++ [c], repairOpen := false }
            { a with emitted := true })]
        else []
      let q :=
        let (s', t) := tick s
        -- A question becomes the wait the person answers, so the answer is not to the merge's hold.
        (.question a.id, setAgent { s' with questions := s'.questions ++ [⟨t, a.id⟩], waitAt := some t,
                                            mergeHold := false }
          { a with emitted := true })
      push ++ [q]
    | .verifier =>
      match head? s with
      -- DD: "A verdict is written as a commit status on the SHA that was checked, and is not written once
      -- that SHA is no longer the PR's head"
      | some h =>
        if a.sha == some h.sha then
          let ok := passes cfg a h
          let (s', t) := tick s
          let write (nothing : Bool) : Event × St :=
            -- DD: "oe verdict marks the PR ready for review right after it writes a success that verified
            -- something, when the Verifier's start is still the marker's start and the person did not make
            -- the PR's latest conversion to a draft"
            let mark := ok && (!nothing || cfg.sw.markReadyOnAnySuccess) &&
              (cfg.sw.markReadyFromAnyStart || s'.marker.any (·.start == a.id)) &&
              (cfg.sw.markReadyOverPersonDraft || !s'.personDraft)
            let s'' := setHead s' { h with verdict := some { time := t, success := ok, src := a.id, nothing } }
            (.verdict a.id ok nothing,
              setAgent { s'' with ready := s''.ready || mark } { a with emitted := true })
          -- Any success may have verified nothing.
          if ok then [write false, write true] else [write false]
        else []
      | none => []
  let ending : List (Event × St) :=
    if a.ended then [] else
    let (s', t) := tick s
    -- DD: "The end time is the GitHub timestamp of the first trusted end record for the current start ID",
    -- and "If a successor starts during the write, the record still belongs to the earlier start ID"
    let marker := s'.marker.map fun m =>
      if (m.start == a.id || cfg.sw.endAnyMarker) && m.endAt.isNone then
        { m with endAt := some t, endedBy := some a.id }
      else m
    [(.agentEnd a.id, setAgent { s' with marker } { a with ended := true })]
  -- DD: "When the host stops with its agents, or a watcher is killed in a way it cannot catch", no end is
  -- recorded. The marker may also expire while such an agent still runs, which `expire` allows at any time.
  -- The run record that keeps a second start off the same host is not modeled: it only delays a start.
  let dies : List (Event × St) :=
    if a.emitted then [] else [(.agentDies a.id, { s with agents := s.agents.filter (·.id != a.id) })]
  writes ++ ending ++ dies

/-- A rerun sets the head's check pending, so it can succeed or fail again. DD: "The failed checks of that SHA
then count as they are" after a refused rerun, which is the state a rerun that fails again leaves. -/
def rerunCheck (s : St) : St :=
  match head? s with
  | some h => setHead (tick s).1 { h with ci := .pending, rerun := true }
  | none => s

def sessionEvents (cfg : Config) (s : St) : List (Event × St) :=
  let d := decide cfg s
  match d.action with
  | .rerunCi => [(.read d, rerunCheck s)]
  | .startOwner => [(.read d, start cfg s .owner)]
  | .startVerifier => [(.read d, start cfg s .verifier)]
  -- DD: "oe hold writes that question on the Issue as a hold record".
  -- The question's wording and lettered options use the same answer and re-run events.
  | .hold => let (s', t) := tick s
    [(.read d, { s' with waitAt := some t,
                         mergeHold := d.row == 3, mergeHeld := s'.mergeHeld || d.row == 3 })]
  | _ => []

/-- A check can fail for a cause outside the code, whatever the person's view, but only on a commit
`mayFail` marks, which keeps the state space small. -/
def ciEvents (s : St) : List (Event × St) :=
  s.commits.foldr (init := []) fun c acc =>
    if c.ci != .pending then acc else
    let set (r : Ci) : St := let (s', _) := tick s
      { s' with commits := s'.commits.map fun (d : Commit) => if d.sha == c.sha then { d with ci := r } else d }
    [(Event.ci c.sha true, set .success)] ++
    (if c.mayFail then [(Event.ci c.sha false, set .failure)] else []) ++ acc

def clockEvents (cfg : Config) (s : St) : List (Event × St) :=
  let marker := match s.marker with
    | some m =>
      if m.endAt.isSome && !m.graceOver then
        let (s', _) := tick s; [(.grace, { s' with marker := some { m with graceOver := true } })]
      else if m.endAt.isNone && !m.expired then
        let (s', _) := tick s; [(.expire, { s' with marker := some { m with expired := true } })]
      else []
    | none => []
  -- The host clock drifts once, ahead of or behind GitHub, and stays there.
  let skew := if cfg.skew && s.skew == 0 then [-1, 1].map fun k => (Event.skewTo k, { s with skew := k })
    else []
  marker ++ skew

/-- DD: "A re-run request, or an answer that no code changes, newer than a request cancels that request".
Every request is older than the input, so a push or a new Verifier has no request to meet. -/
def cancelRequest (cfg : Config) (s : St) : St :=
  if cfg.sw.requestOutlivesInput then s else
  { s with request := none,
           agents := s.agents.map fun a => if a.role == .owner then { a with meetsRequest := true } else a,
           commits := s.commits.map ({ · with meetsRequest := true }) }

/-- DD: "A merged PR is released once its head is no longer the branch's head and an answer recorded through
oe answers the hold row 3 wrote for that merge". GitHub deleted the branch on the merge, so that answer
releases it, and the model drops it then. -/
def release (cfg : Config) (s : St) : St :=
  if !s.mergedOpen || cfg.sw.neverReleases then s
  else if s.mergeHold then { dropPr s with mergedOpen := false, mergeHold := false, mergeHeld := false }
  else if cfg.sw.answerAfterMergeHoldReleases && s.mergeHeld then dropPr s
  else if cfg.sw.anyAnswerReleases then dropPr s
  else s

/-- design-verification.md: At a merge hold, the person closes completed work or asks to continue it.
At other waits, the person's view determines whether to ask for changes, ask for a re-run, or answer no code. -/
def personEvents (cfg : Config) (s : St) : List (Event × St) :=
  let replies :=
    -- DD: "The Issue waits on the person at row 2 until a newer answer or re-run request counts."
    if (decide cfg s).action != .waitPerson then [] else
    let answer (k : Kind) := let (s', t) := tick s
      let s' := if k == .noCode then cancelRequest cfg s' else s'
      -- DD: "It may carry a decision, which goes into the decisions section as an answer's does"
      let s' := release cfg s'
      (Event.answer k, { s' with answer := some (t, k), decided := s'.decided || k == .noCode })
    -- Either person can ask for the initial code. A merge can still exist with no head in a broken model.
    if (head? s).isNone && !s.mergedOpen then [answer .change] else
    match cfg.view with
    | .codeFault => [answer .change]
    | .noFault =>
      if s.mergeHold then
        -- DD Hold Questions, option A: close the completed Issue on GitHub.
        [(.closeCompleted, { s with completed := true })]
      else if rerunAccepted cfg s then
        let (s', t) := tick s
        [(.rerun, { cancelRequest cfg s' with rerunAt := some t, decided := true })]
      else [answer .noCode]
  -- DD: "A person can rerun a check on GitHub at any time", whatever their view. Only while the Issue waits on
  -- them, as design-verification.md § Scope says, which keeps the state space small.
  let rerunCi := (head? s).toList.filterMap fun h =>
    if failedCheck h && (decide cfg s).action == .waitPerson then some (.personRerunsCi h.sha, rerunCheck s)
    else none
  -- DD: "Approves and merges a PR that oe marked ready for review"
  -- A merge that leaves the Issue open happens on a repository that deletes the branch on merge, the case
  -- in which the branch no longer tells which PR is the Issue's.
  let merge := if !s.completed && !s.mergedOpen && s.ready then
      let closes := (Event.merge true, { s with completed := true })
      if s.mergeSuperseded then [closes] else
        let (s', _) := tick s
        let dropped := if cfg.sw.deletedBranchIsNoPr then dropPr s' else s'
        [closes, (Event.merge false, { dropped with mergedOpen := true, mergeHold := false, mergeHeld := false })]
    else []
  -- DD: "Converts a PR to a draft to hold it". GitHub converts only a PR that is ready for review.
  let hold := if (head? s).isSome && !s.mergedOpen && !s.personDraft && s.ready then
      [(Event.personDrafts, { s with ready := false, personDraft := true })]
    else []
  -- DD: "oe question accepts it only while the Issue does not wait on the person and its working marker is
  -- not live". Earlier Owners and commits miss the request. A Verifier keeps the criteria it read.
  let request :=
    if (decide cfg s).action == .waitPerson || markerLive cfg s then [] else
    let (s', t) := tick s
    [(Event.request, { s' with request := some t,
                               agents := s'.agents.map fun a =>
                                 if a.role == .owner then { a with meetsRequest := false } else a,
                               commits := s'.commits.map ({ · with meetsRequest := false }) })]
  replies ++ rerunCi ++ merge ++ hold ++ request

/-! ## Keeping the state space finite

Records that no rule can read again are dropped, what an agent can no longer read is forgotten,
identities are renumbered by their order, and times keep only the order the rules read, so two states
that differ only there are one state. -/

def prune (s : St) : St :=
  let headSha := (head? s).map (·.sha)
  let markerSha := s.marker.bind (·.sha)
  let current (c : Commit) := some c.sha == headSha || some c.sha == markerSha
  -- Row 8 reads at most the three latest failed checks. Measure from the answer here because a re-run
  -- can cancel a newer request and make earlier failed checks count again.
  let failed := s.commits.filter fun c => !current c && failedCheck c && newer c.pushedAt (answerAt s)
  let recentFailed := (failed.drop (failed.length - 3)).map (·.sha)
  -- The once rule reads failure verdicts since the latest answer or request. A re-run also invalidates
  -- earlier verdicts, so cancelling a request cannot bring those verdicts back.
  let commits := s.commits.filter fun c => current c || recentFailed.contains c.sha ||
    (newer c.pushedAt (countedAt s) && (verdictOf s c).any (!·.success))
  let shas := commits.map (·.sha)
  let agents := s.agents.map fun a => if a.sha.any (!shas.contains ·) then { a with sha := none } else a
  let questions := match s.marker with
    | some m => s.questions.filter (·.time > m.startAt)
    | none => []
  -- A request older than the latest answer is read by no rule: `countedAt` and `countedKind` take the
  -- answer. Whether an agent read it and a commit met it stays in their own fields.
  let request := s.request.filter fun r => !(answerAt s).any (· > r)
  { s with commits, agents, questions, request }

def rank (xs : List Nat) : Nat → Nat :=
  let sorted := (xs.eraseDups).mergeSort (· ≤ ·)
  fun x => (sorted.idxOf x) + 1

/-- The times the rules compare with each other: the latest answer, the latest re-run request, the latest
request, and the marker's start. Every other time is compared only with some of these. -/
def pivots (s : St) : List Nat :=
  (answerAt s).toList ++ s.rerunAt.toList ++ s.request.toList ++ s.marker.toList.map (·.startAt)

/-- The number `normalize` gives each start identity of a pruned state. -/
def idRank (s : St) : Nat → Nat :=
  rank (s.agents.map (·.id) ++ s.marker.toList.flatMap (fun m => m.start :: m.endedBy.toList) ++
    s.commits.flatMap (fun c => c.src :: c.verdict.toList.map (·.src)) ++ s.questions.map (·.src))

def shaRank (s : St) : Nat → Nat := rank (s.commits.map (·.sha))

/-- What an agent can still read. An Owner reads the answer and the requests, and a Verifier the decisions
and the head it judges, and only before it writes; after that only its identity counts, for its end. -/
def forget (headSha : Option Nat) (a : Agent) : Agent :=
  if a.emitted then
    { a with role := .owner, sha := none, answerAtStart := none, decidedAtStart := false, meetsRequest := true }
  else match a.role with
    | .owner => { a with decidedAtStart := false }
    -- A Verifier whose SHA is no longer the head never writes its verdict.
    | .verifier => if a.sha == headSha then { a with answerAtStart := none }
      else { a with sha := none, answerAtStart := none, decidedAtStart := false, meetsRequest := true }

def normalize (s : St) : St :=
  let s := prune s
  let id := idRank s
  let sha := shaRank s
  let answer := answerAt s
  let request := s.request
  let start := s.marker.map (·.startAt)
  -- A new time is newer than every time of the state, or, written by a host behind GitHub, older only
  -- than the latest event's. So the latest event's time and a start time ahead of it keep their distance
  -- from `now`, and an older time keeps only the order the rules read: a pivot its place among the
  -- pivots, and any other time its place among the pivots it is compared with.
  let lows := ((pivots s).filter (· < s.now)).mergeSort (· ≤ ·)
  let now := 3 * lows.length + 3
  let pivot (x : Nat) : Nat := if x < s.now then 3 * (lows.idxOf x + 1) else x + now - s.now
  let time (ps : List (Option Nat)) (x : Nat) : Nat :=
    if x < s.now then
      match (ps.reduceOption.filter (· < x)).max? with
      | some p => pivot p + 1
      | none => 0
    else x + now - s.now
  let headSha := (head? s).map (·.sha)
  { s with
    now
    commits := s.commits.map fun c =>
      -- A push is compared with the latest answer or request, and the head's also with the marker's start.
      -- Only a new Verifier of the head reads whether it meets the requests.
      let isHead := some c.sha == headSha
      let compared := if isHead then [answer, request, start] else [answer, request]
      { c with sha := sha c.sha, pushedAt := time compared c.pushedAt, src := id c.src,
               verdict := c.verdict.map fun v => { v with time := time [s.rerunAt] v.time, src := id v.src },
               -- Only the rule for a failed or pending check on the head reads whether it was rerun.
               rerun := c.rerun && isHead && c.ci != .success
               meetsRequest := c.meetsRequest || !isHead }
    -- No rule reads the end time, only whether there is one.
    marker := s.marker.map fun m =>
      { m with start := id m.start, startAt := pivot m.startAt, sha := m.sha.map sha,
               endAt := m.endAt.map fun _ => 0, endedBy := m.endedBy.map id }
    agents := s.agents.map fun a =>
      let a := forget headSha a
      { a with id := id a.id, sha := a.sha.map sha }
    questions := s.questions.map fun q => { time := time [start] q.time, src := id q.src }
    waitAt := s.waitAt.map (time [answer, s.rerunAt])
    answer := s.answer.map fun (x, k) => (pivot x, k)
    rerunAt := s.rerunAt.map pivot
    request := request.map pivot }

/-- Every event that can happen next, before renumbering. -/
def rawStep (cfg : Config) (s : St) : List (Event × St) :=
  if s.completed then [] else
  sessionEvents cfg s ++ s.agents.flatMap (agentEvents cfg s) ++ ciEvents s ++ clockEvents cfg s ++
    personEvents cfg s

def step (cfg : Config) (s : St) : List (Event × St) :=
  (rawStep cfg s).map fun (e, t) => (e, normalize t)

/-- An event of `rawStep` on `s`, numbered as `step` on `normalize s` numbers it. -/
def renumber (s : St) : Event → Event :=
  let s := prune s
  let id := idRank s
  fun
  | .push a => .push (id a)
  | .question a => .question (id a)
  | .verdict a ok nothing => .verdict (id a) ok nothing
  | .agentEnd a => .agentEnd (id a)
  | .agentDies a => .agentDies (id a)
  | .ci sha ok => .ci (shaRank s sha) ok
  | .personRerunsCi sha => .personRerunsCi (shaRank s sha)
  | e => e

def init : St := {}

end OE
