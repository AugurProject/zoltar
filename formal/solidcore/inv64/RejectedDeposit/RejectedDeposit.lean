import CombinedDeposit

set_option autoImplicit false

namespace Inv64.RejectedDeposit

open DepositRead
open CombinedDeposit (Route route_owner)
open CanonicalRescue (TokenState maxWord)

structure Snapshot where
  context : Context
  storage : Storage
  prices : Prices
  rep : TokenState

inductive Rejection where
  | stale
  | arithmetic
  | short
  deriving DecidableEq

-- The two literal require failures, with checked arithmetic between them.
def guard (prices : Prices) (position : Position) (amount : Nat) : Option Rejection :=
  if position.maxPrice < prices.liquidationSlot then
    if ¬ prices.market.fresh then some .stale
    else if ¬ replacementFits prices.market position amount then some .arithmetic
    else if maxHealthy (position.rep + amount) position.commitment prices.market.multiplier <
        prices.conservativeSlot then some .short
    else none
  else none

def settledStorage (s : Storage) (p : Prefix) : Storage :=
  ⟨fun owner => if owner = p.owner then p.settled.account else s.owners owner,
    fun id => if id = (s.owners p.owner).id then p.settled.leaf else s.leaves id,
    p.settled.cash⟩

def operationEntry (s : Snapshot) (r : Route) : Snapshot :=
  match r with
  | .direct _ => s
  | .sponsored attempt => { s with context := { s.context with reportOwner := attempt.sponsor } }

structure Failure where
  reason : Rejection
  committed : Snapshot

def revertCall (entry tentative : Snapshot) (reason : Rejection) : Failure :=
  ⟨reason, commitAttempt entry (some tentative) false⟩

-- A sponsored self-call first rolls back to the installed sponsor slot.
-- executeReportOperation then bubbles the same payload through its own call frame.
def enclosingCall (entry : Snapshot) (r : Route) (inner : Failure) : Failure :=
  match r with
  | .direct _ => inner
  | .sponsored _ => revertCall entry inner.committed inner.reason

structure Trace where
  owner : Nat
  read : Position
  tentative : Snapshot
  inner : Failure
  outer : Failure

-- Projection of the rejected live branch shared by both public selectors.
-- The other branches and successful continuation are outside this projection.
def run (s : Snapshot) (r : Route) (fees : Nat → Nat) (amount : Nat) : Option Trace := do
  let checkpoint := withCheckpointFees s.storage fees
  let p ← depositPrefix s.context checkpoint r.entry amount
  if p.settled.account.id = 0 then none else
    let read := accountOf p.settled.account.id p.settled.leaf
    let reason ← guard s.prices read amount
    let entry := operationEntry s r
    let tentative := { entry with
      storage := settledStorage checkpoint p
      context := { entry.context with entered := true } }
    let inner := revertCall entry tentative reason
    some ⟨p.owner, read, tentative, inner, enclosingCall s r inner⟩

structure LiveInputs (s : Snapshot) (fees : Nat → Nat) (owner : Nat) : Prop where
  pointer : (s.storage.owners owner).id ≠ 0
  node : (s.storage.leaves (s.storage.owners owner).id).node ≠ 0
  live : (s.storage.leaves (s.storage.owners owner).id).retired = false
  commitment : (s.storage.leaves (s.storage.owners owner).id).commitment ≠ 0
  words : (s.storage.owners owner).free ≤ maxWord ∧ s.storage.cash.free ≤ maxWord ∧
    (s.storage.owners owner).fees + fees (s.storage.owners owner).id ≤ maxWord
  distressed : (positions s.storage owner).maxPrice < s.prices.liquidationSlot

structure EntryInputs (s : Snapshot) (r : Route) (amount : Nat) : Prop where
  auth : r.authorized s.context s.prices.market
  ready : s.context.initialized = true
  idle : s.context.entered = false
  openUniverse : s.context.importing = false ∧ s.context.forkTime = 0
  allowed : r.owner ≠ s.context.forkAuthority ∧ r.owner ≠ s.context.adapter ∧ 0 < amount

structure RollsBack (s : Snapshot) (r : Route) (fees : Nat → Nat)
    (reason : Rejection) (out : Trace) : Prop where
  effectiveOwner : out.owner = r.owner
  sameRead : out.read = positions s.storage r.owner
  sameId : out.read.id = (s.storage.owners r.owner).id
  credited : (out.tentative.storage.owners r.owner).fees =
    (s.storage.owners r.owner).fees + fees out.read.id
  claimed : (out.tentative.storage.leaves out.read.id).fees = 0
  beforeTransfer : out.tentative.rep = s.rep
  innerReason : out.inner.reason = reason
  outerReason : out.outer.reason = reason
  innerRestored : out.inner.committed = operationEntry s r
  restored : out.outer.committed = s
  position : positions out.outer.committed.storage r.owner = out.read
  started : liquidationStarted out.outer.committed.prices.market out.read =
    liquidationStarted s.prices.market (positions s.storage r.owner)
  elapsed : liquidationElapsed out.outer.committed.prices.market out.read =
    liquidationElapsed s.prices.market (positions s.storage r.owner)

private theorem rejects {s : Snapshot} {r : Route} {fees : Nat → Nat} {amount : Nat}
    {reason : Rejection} (entry : EntryInputs s r amount) (live : LiveInputs s fees r.owner)
    (fails : guard s.prices (positions s.storage r.owner) amount = some reason) :
    ∃ out, run s r fees amount = some out ∧ RollsBack s r fees reason out := by
  have sender := (route_owner entry.auth entry.ready entry.idle).1
  obtain ⟨active, fork⟩ := entry.openUniverse
  obtain ⟨authority, adapter, positive⟩ := entry.allowed
  obtain ⟨free, total, sum⟩ := live.words
  let a := s.storage.owners r.owner
  let l := s.storage.leaves a.id
  let checkpoint := withCheckpointFees s.storage fees
  let p : Prefix := ⟨r.owner,
    ⟨{ a with fees := a.fees + fees a.id }, s.storage.cash, { l with fees := 0 }⟩⟩
  have hp : depositPrefix s.context checkpoint r.entry amount = some p := by
    simp [depositPrefix, sender, active, fork, authority, adapter, positive, settle, claim,
      p, a, l, checkpoint, withCheckpointFees, live.pointer, live.node, live.live,
      live.commitment, free, total, sum]
  have hs := live_read (prefix_settles hp).2.1 (show p.settled.account.id ≠ 0 from live.pointer)
  have read : accountOf p.settled.account.id p.settled.leaf = positions s.storage r.owner :=
    hs.2.2.2.2.2.2.2
  have idEq : (positions s.storage r.owner).id = a.id := by
    simp [positions, accountOf, a, live.node]
  let op := operationEntry s r
  let tentative := { op with
    storage := settledStorage checkpoint p
    context := { op.context with entered := true } }
  let inner := revertCall op tentative reason
  let out : Trace :=
    ⟨r.owner, positions s.storage r.owner, tentative, inner, enclosingCall s r inner⟩
  have innerEq : inner = ⟨reason, op⟩ := by
    exact congrArg (Failure.mk reason) (DepositRead.suffix_rollback op (some tentative))
  have outerEq : enclosingCall s r inner = ⟨reason, s⟩ := by
    rw [innerEq]
    cases r <;> rfl
  refine ⟨out, ?_, ⟨rfl, rfl, idEq, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩⟩
  · have pointer : p.settled.account.id ≠ 0 := live.pointer
    simp [run, checkpoint, hp, pointer, read, fails, out, inner, tentative, op, p]
  · simp [out, tentative, settledStorage, checkpoint, withCheckpointFees, p, a, idEq]
  · simp [out, tentative, settledStorage, checkpoint, withCheckpointFees, p, a, idEq]
  · cases r <;> rfl
  · exact congrArg Failure.reason innerEq
  · exact congrArg Failure.reason outerEq
  · exact congrArg Failure.committed innerEq
  · exact congrArg Failure.committed outerEq
  · simp [out, outerEq]
  · simp [out, outerEq]
  · simp [out, outerEq]

theorem stale {s : Snapshot} {r : Route} {fees : Nat → Nat} {amount : Nat}
    (entry : EntryInputs s r amount) (live : LiveInputs s fees r.owner)
    (expired : s.prices.market.validUntil ≤ s.prices.market.now) :
    ∃ out, run s r fees amount = some out ∧ RollsBack s r fees .stale out := by
  apply rejects entry live
  simp [guard, live.distressed, Market.fresh, Nat.not_lt_of_ge expired]

theorem undersized {s : Snapshot} {r : Route} {fees : Nat → Nat} {amount : Nat}
    (entry : EntryInputs s r amount) (live : LiveInputs s fees r.owner)
    (fresh : s.prices.market.fresh)
    (fits : replacementFits s.prices.market (positions s.storage r.owner) amount)
    (short : amount < requiredPrincipal (positions s.storage r.owner).commitment
      s.prices.conservativeSlot s.prices.market.multiplier - (positions s.storage r.owner).rep) :
    ∃ out, run s r fees amount = some out ∧ RollsBack s r fees .short out := by
  have positive : 0 < (positions s.storage r.owner).commitment := by
    simpa [positions, accountOf, live.node, live.live] using Nat.pos_of_ne_zero live.commitment
  have below : maxHealthy ((positions s.storage r.owner).rep + amount)
      (positions s.storage r.owner).commitment s.prices.market.multiplier <
        s.prices.conservativeSlot := by
    apply Nat.lt_of_not_ge
    change ¬ s.prices.conservativeSlot ≤ maxHealthy ((positions s.storage r.owner).rep + amount)
      (positions s.storage r.owner).commitment s.prices.market.multiplier
    rw [backing_iff positive fits.2.1]
    omega
  apply rejects entry live
  simp [guard, live.distressed, fresh, fits, below]

end Inv64.RejectedDeposit
