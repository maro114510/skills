import OrchestrateEpic.Model

/-!
# A state as bytes

The search keeps every state it visits, so it keeps each one as bytes: one per field, with a list after its
length. The bytes are the whole state, not a hash of it, so two states never count as one. The search unpacks
the bytes after every event and compares them with the state, so a field missing here, or a number that does
not fit in a byte, fails the run.
-/

namespace OE

abbrev Unpack := StateM (ByteArray × Nat)

class Pack (α : Type) where
  put : ByteArray → α → ByteArray
  get : Unpack α

export Pack (put)

def byte : Unpack Nat := modifyGet fun (b, i) => ((b.get! i).toNat, (b, i + 1))

instance : Pack Nat where
  put b n := b.push n.toUInt8
  get := byte

instance : Pack Bool where
  put b x := put b x.toNat
  get := return (← byte) == 1

/-- The clock skew, which is -1, 0, or 1. -/
instance : Pack Int where
  put b k := put b (k + 1).toNat
  get := return (← byte : Nat) - 1

instance : Pack Role where
  put b x := put b x.ctorIdx
  get := return if (← byte) == 0 then .owner else .verifier

instance : Pack Kind where
  put b x := put b x.ctorIdx
  get := return match ← byte with | 0 => .change | 1 => .noCode | _ => .request

instance : Pack Ci where
  put b x := put b x.ctorIdx
  get := return match ← byte with | 0 => .pending | 1 => .success | _ => .failure

instance [Pack α] [Pack β] : Pack (α × β) where
  put b x := put (put b x.1) x.2
  get := return (← Pack.get, ← Pack.get)

instance [Pack α] : Pack (Option α) where
  put
    | b, none => put b false
    | b, some x => put (put b true) x
  get := do
    match ← (Pack.get : Unpack Bool) with
    | true => return some (← Pack.get)
    | false => return none

instance [Pack α] : Pack (List α) where
  put b xs := xs.foldl put (put b xs.length)
  get := do (List.replicate (← byte) ()).mapM fun _ => Pack.get

instance : Pack Verdict where
  put b v := put (put (put (put b v.time) v.success) v.src) v.nothing
  get := return { time := ← Pack.get, success := ← Pack.get, src := ← Pack.get, nothing := ← Pack.get }

instance : Pack Commit where
  put b c := put (put (put (put (put (put (put (put (put b c.sha) c.pushedAt) c.src) c.ci) c.fixed) c.mayFail)
    c.rerun) c.verdict) c.meetsRequest
  get := return { sha := ← Pack.get, pushedAt := ← Pack.get, src := ← Pack.get, ci := ← Pack.get,
                  fixed := ← Pack.get, mayFail := ← Pack.get, rerun := ← Pack.get, verdict := ← Pack.get,
                  meetsRequest := ← Pack.get }

instance : Pack Marker where
  put b m := put (put (put (put (put (put (put (put b m.role) m.start) m.startAt) m.sha) m.endAt) m.endedBy)
    m.graceOver) m.expired
  get := return { role := ← Pack.get, start := ← Pack.get, startAt := ← Pack.get, sha := ← Pack.get,
                  endAt := ← Pack.get, endedBy := ← Pack.get, graceOver := ← Pack.get, expired := ← Pack.get }

instance : Pack Agent where
  put b a := put (put (put (put (put (put (put (put b a.id) a.role) a.sha) a.answerAtStart) a.decidedAtStart)
    a.emitted) a.ended) a.meetsRequest
  get := return { id := ← Pack.get, role := ← Pack.get, sha := ← Pack.get, answerAtStart := ← Pack.get,
                  decidedAtStart := ← Pack.get, emitted := ← Pack.get, ended := ← Pack.get,
                  meetsRequest := ← Pack.get }

instance : Pack Question where
  put b q := put (put b q.time) q.src
  get := return { time := ← Pack.get, src := ← Pack.get }

instance : Pack St where
  put b s :=
    let b := put (put (put (put (put (put b s.now) s.skew) s.commits) s.marker) s.agents) s.questions
    let b := put (put (put (put (put (put b s.waitAt) s.answer) s.rerunAt) s.request) s.repairOpen) s.decided
    let b := put (put (put (put b s.completed) s.mergedOpen) s.mergeSuperseded) s.mergeHold
    put (put (put b s.mergeHeld) s.ready) s.personDraft
  get := return { now := ← Pack.get, skew := ← Pack.get, commits := ← Pack.get, marker := ← Pack.get,
                  agents := ← Pack.get, questions := ← Pack.get, waitAt := ← Pack.get, answer := ← Pack.get,
                  rerunAt := ← Pack.get, request := ← Pack.get, repairOpen := ← Pack.get, decided := ← Pack.get,
                  completed := ← Pack.get, mergedOpen := ← Pack.get, mergeSuperseded := ← Pack.get,
                  mergeHold := ← Pack.get, mergeHeld := ← Pack.get, ready := ← Pack.get,
                  personDraft := ← Pack.get }

def pack (s : St) : ByteArray := put (.emptyWithCapacity 64) s

def unpack (b : ByteArray) : St := (Pack.get (b, 0)).1

end OE
