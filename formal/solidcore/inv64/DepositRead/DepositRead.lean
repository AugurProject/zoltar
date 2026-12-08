import SupplyHistory

set_option autoImplicit false

namespace Inv64.DepositRead

open CanonicalRescue (maxWord TokenState Observation Binding project ordinaryRescue)

inductive Entry where
  | direct (sender : Nat)
  | report (sender sponsor : Nat)

-- For a report, sender is the outer caller. For a direct entry it is msg.sender.
structure Context where
  ledger : Nat
  feed : Nat
  reportOwner : Nat
  initialized : Bool
  entered : Bool
  importing : Bool
  forkTime : Nat
  forkAuthority : Nat
  adapter : Nat

def capitalOwner (ledger sender reportOwner : Nat) : Nat :=
  if sender = ledger ∧ reportOwner ≠ 0 then reportOwner else sender

def resolve (c : Context) (entry : Entry) : Option Nat :=
  if !c.initialized || c.entered then none else
    match entry with
    | .direct sender => some (capitalOwner c.ledger sender c.reportOwner)
    | .report sender sponsor =>
      if sender = c.feed ∧ c.reportOwner = 0 ∧ sponsor ≠ 0
      then some (capitalOwner c.ledger c.ledger sponsor) else none

theorem resolve_direct (c : Context) (sender : Nat) (ready : c.initialized = true)
    (idle : c.entered = false) (externalCall : sender ≠ c.ledger) :
    resolve c (.direct sender) = some sender := by
  simp [resolve, capitalOwner, ready, idle, externalCall]

theorem resolve_report (c : Context) (sender sponsor : Nat) (ready : c.initialized = true)
    (idle : c.entered = false) (auth : sender = c.feed) (vacant : c.reportOwner = 0)
    (nonzero : sponsor ≠ 0) : resolve c (.report sender sponsor) = some sponsor := by
  simp [resolve, capitalOwner, ready, idle, auth, vacant, nonzero]

structure Account where
  id : Nat
  free : Nat
  fees : Nat

structure Cash where
  free : Nat
  retired : Nat

-- healthEpoch(id) walks from the leaf to the root, retaining the largest tag.
def pathEpoch (stored : Nat) (ancestors : List Nat) : Nat :=
  ancestors.foldl max stored

theorem push_preserves_epoch (stored parent : Nat) (above : List Nat) :
    pathEpoch (max stored parent) (0 :: above) = pathEpoch stored (parent :: above) := by
  simp [pathEpoch]

-- Fees include the credits pushed by _touch. healthEpoch is the effective
-- path maximum, so a pushed ancestor tag can change the stored leaf tag
-- while preserving the epoch supplied to accountOf.
structure Leaf where
  node : Nat
  owner : Nat
  rep : Nat
  commitment : Nat
  price : Nat
  retired : Bool
  claimed : Bool
  fees : Nat
  healthEpoch : Nat
  mutationEpoch : Nat

structure Claim where
  rep : Nat
  fees : Nat
  commitment : Nat

def claim (l : Leaf) : Option (Claim × Leaf) :=
  if l.node = 0 then none else
    let pay := l.retired && !l.claimed
    some (⟨if pay then l.rep else 0, l.fees, if l.retired then 0 else l.commitment⟩,
      { l with fees := 0, claimed := l.claimed || pay })

def accountOf (id : Nat) (l : Leaf) : Position :=
  if l.node = 0 then ⟨id, 0, 0, 0, 0, 0, 0⟩ else
    ⟨id, l.owner, if l.retired then 0 else l.rep, if l.retired then 0 else l.commitment,
      l.price, l.healthEpoch, l.mutationEpoch⟩

structure Storage where
  owners : Nat → Account
  leaves : Nat → Leaf
  cash : Cash

structure Settlement where
  account : Account
  cash : Cash
  leaf : Leaf

def settle (s : Storage) (owner : Nat) : Option Settlement := do
  let a := s.owners owner
  let l := s.leaves a.id
  if a.id = 0 then some ⟨a, s.cash, l⟩ else
    let (out, touched) ← claim l
    if a.free + out.rep ≤ maxWord ∧ s.cash.free + out.rep ≤ maxWord ∧
        out.rep ≤ s.cash.retired ∧ a.fees + out.fees ≤ maxWord then
      some ⟨⟨if out.commitment = 0 then 0 else a.id, a.free + out.rep, a.fees + out.fees⟩,
        ⟨s.cash.free + out.rep, s.cash.retired - out.rep⟩, touched⟩
    else none

structure Prefix where
  owner : Nat
  settled : Settlement

def depositPrefix (c : Context) (s : Storage) (entry : Entry) (amount : Nat) : Option Prefix := do
  let owner ← resolve c entry
  if !c.importing && c.forkTime == 0 && owner != c.forkAuthority &&
      amount > 0 && owner != c.adapter then
    let settled ← settle s owner
    some ⟨owner, settled⟩
  else none

theorem prefix_settles {c : Context} {s : Storage} {entry : Entry} {amount : Nat} {p : Prefix}
    (h : depositPrefix c s entry amount = some p) :
    resolve c entry = some p.owner ∧ settle s p.owner = some p.settled ∧ 0 < amount := by
  simp only [depositPrefix, Option.bind_eq_bind] at h
  cases hr : resolve c entry with
  | none => simp [hr] at h
  | some owner =>
    simp only [hr, Option.bind_some] at h
    split at h
    next valid =>
      cases hs : settle s owner with
      | none => simp [hs] at h
      | some settled =>
        simp only [hs, Option.bind_some, Option.some.injEq] at h
        subst p
        simp_all
    next => contradiction

theorem live_read {s : Storage} {owner : Nat} {out : Settlement}
    (settled : settle s owner = some out) (nonzero : out.account.id ≠ 0) :
    let a := s.owners owner
    let l := s.leaves a.id
    out.account.id = a.id ∧ l.node ≠ 0 ∧ l.retired = false ∧ 0 < l.commitment ∧
    out.account.free = a.free ∧ out.account.fees = a.fees + l.fees ∧
    out.cash = s.cash ∧ accountOf out.account.id out.leaf = accountOf a.id l := by
  simp only [settle, Option.bind_eq_bind] at settled
  split at settled
  next zero =>
    injection settled with eq
    subst out
    exact (nonzero zero).elim
  next original =>
    simp only [claim] at settled
    split at settled
    · contradiction
    next node =>
      cases retired : (s.leaves (s.owners owner).id).retired <;>
        simp only [retired, Bool.false_eq_true, Bool.true_and, Bool.false_and, ite_false,
          ite_true, Option.bind_some] at settled
      · split at settled
        next =>
          simp only [Option.some.injEq] at settled
          subst out
          by_cases zero : (s.leaves (s.owners owner).id).commitment = 0
          · simp [zero] at nonzero
          · simp [zero, node, retired, accountOf, Nat.pos_of_ne_zero zero]
        next => contradiction
      · cases paid : (s.leaves (s.owners owner).id).claimed <;>
          simp [paid] at settled <;>
          obtain ⟨_, eq⟩ := settled <;>
          subst out <;>
          exact (nonzero rfl).elim

structure Prices where
  market : Market
  liquidationSlot : Nat
  conservativeSlot : Nat

-- Receipt correspondence for the accepted report and the subsequent cache.
def Prices.coherent (p : Prices) : Prop :=
  p.liquidationSlot = liquidation p.market.price p.market.uncertainty ∧
  p.conservativeSlot = repair p.market.price p.market.uncertainty

-- The nested mulDiv calls each require a word-sized quotient.
def replacementFits (m : Market) (p : Position) (amount : Nat) : Prop :=
  p.rep + amount ≤ maxWord ∧ 0 < m.multiplier ∧
  (p.rep + amount) * bps / m.multiplier ≤ maxWord ∧
  maxHealthy (p.rep + amount) p.commitment m.multiplier ≤ maxWord

instance (m : Market) (p : Position) (amount : Nat) :
    Decidable (replacementFits m p amount) := by
  unfold replacementFits
  infer_instance

def replacement (m : Market) (before : Position) (amount : Nat) (liquidationSlot : Nat) : Position :=
  let rep := before.rep + amount
  let maxPrice := maxHealthy rep before.commitment m.multiplier
  { before with rep, maxPrice, mutationEpoch :=
      if before.commitment = 0 ∨ (m.fresh ∧ liquidationSlot ≤ maxPrice)
      then m.epoch else before.mutationEpoch }

-- This selects the scoped rescue branch. Other deposit branches still exist.
def rescueRead (prices : Prices) (p : Prefix) (amount : Nat) : Option (Position × Position) :=
  let id := p.settled.account.id
  let before := accountOf id p.settled.leaf
  if id ≠ 0 ∧ before.maxPrice < prices.liquidationSlot ∧ prices.market.fresh ∧
      replacementFits prices.market before amount ∧
      prices.conservativeSlot ≤ maxHealthy (before.rep + amount) before.commitment prices.market.multiplier
  then some (before, replacement prices.market before amount prices.liquidationSlot)
  else none

def positions (s : Storage) : Nat → Position :=
  fun owner => accountOf (s.owners owner).id (s.leaves (s.owners owner).id)

-- Only effective fee observations are refreshed by the accounting checkpoint.
-- The receipt supplies the fees after the checkpoint and root-to-leaf push.
def withCheckpointFees (s : Storage) (fees : Nat → Nat) : Storage :=
  { s with leaves := fun id => { s.leaves id with fees := fees id } }

theorem checkpoint_preserves_positions (s : Storage) (fees : Nat → Nat) :
    positions (withCheckpointFees s fees) = positions s := rfl

theorem read_executes {c : Context} {s : Storage} {entry : Entry} {amount : Nat}
    {p : Prefix} {prices : Prices}
    (hp : depositPrefix c s entry amount = some p)
    (pointer : p.settled.account.id ≠ 0)
    (distressed : (positions s p.owner).maxPrice < prices.liquidationSlot)
    (fresh : prices.market.fresh)
    (fits : replacementFits prices.market (positions s p.owner) amount)
    (backs : prices.conservativeSlot ≤
      maxHealthy ((positions s p.owner).rep + amount) (positions s p.owner).commitment
        prices.market.multiplier) :
    rescueRead prices p amount = some
      (positions s p.owner, replacement prices.market (positions s p.owner) amount
        prices.liquidationSlot) := by
  have same := (live_read (prefix_settles hp).2.1 pointer).2.2.2.2.2.2.2
  change accountOf p.settled.account.id p.settled.leaf = positions s p.owner at same
  simp [rescueRead, same, pointer, distressed, fresh, fits, backs]

def healed (m : Market) (before : Position) (amount : Nat) : Position :=
  { before with
    rep := before.rep + amount
    maxPrice := maxHealthy (before.rep + amount) before.commitment m.multiplier
    mutationEpoch := m.epoch }

-- Sufficient entry-to-branch conditions expressed in the original pointer,
-- checkpointed leaf and cached prices. No post-settlement pointer or read is assumed.
theorem entry_to_live_rescue {c : Context} {s : Storage} {entry : Entry} {amount owner : Nat}
    {prices : Prices}
    (sender : resolve c entry = some owner)
    (openUniverse : c.importing = false ∧ c.forkTime = 0)
    (allowed : owner ≠ c.forkAuthority ∧ owner ≠ c.adapter ∧ 0 < amount)
    (pointer : (s.owners owner).id ≠ 0)
    (node : (s.leaves (s.owners owner).id).node ≠ 0)
    (live : (s.leaves (s.owners owner).id).retired = false)
    (commitment : (s.leaves (s.owners owner).id).commitment ≠ 0)
    (words : (s.owners owner).free ≤ maxWord ∧ s.cash.free ≤ maxWord ∧
      (s.owners owner).fees + (s.leaves (s.owners owner).id).fees ≤ maxWord)
    (distressed : (positions s owner).maxPrice < prices.liquidationSlot)
    (fresh : prices.market.fresh)
    (fits : replacementFits prices.market (positions s owner) amount)
    (backs : prices.conservativeSlot ≤
      maxHealthy ((positions s owner).rep + amount) (positions s owner).commitment
        prices.market.multiplier) :
    ∃ p : Prefix, depositPrefix c s entry amount = some p ∧ p.owner = owner ∧
      rescueRead prices p amount = some
        (positions s owner, replacement prices.market (positions s owner) amount
          prices.liquidationSlot) := by
  let a := s.owners owner
  let l := s.leaves a.id
  let p : Prefix := ⟨owner, ⟨{ a with fees := a.fees + l.fees }, s.cash, { l with fees := 0 }⟩⟩
  have hp : depositPrefix c s entry amount = some p := by
    obtain ⟨active, fork⟩ := openUniverse
    obtain ⟨authority, adapter, positive⟩ := allowed
    obtain ⟨free, total, fees⟩ := words
    simp [depositPrefix, sender, active, fork, authority, adapter, positive, settle, claim,
      p, a, l, pointer, node, live, commitment, free, total, fees]
  exact ⟨p, hp, rfl, read_executes hp pointer distressed fresh fits backs⟩

theorem live_replacement {c : Context} {s : Storage} {entry : Entry} {amount : Nat}
    {p : Prefix} {prices : Prices} {before after : Position}
    (hp : depositPrefix c s entry amount = some p)
    (read : rescueRead prices p amount = some (before, after))
    (cache : prices.coherent)
    (uncertainty : prices.market.uncertainty < oraclePrecision) :
    before = positions s p.owner ∧ before.id = p.settled.account.id ∧
    0 < before.commitment ∧ prices.market.fresh ∧
    before.maxPrice < liquidation prices.market.price prices.market.uncertainty ∧
    repair prices.market.price prices.market.uncertainty ≤ after.maxPrice ∧
    after = healed prices.market before amount := by
  simp only [rescueRead] at read
  split at read
  next guards =>
    obtain ⟨pointer, impaired, fresh, _, backs⟩ := guards
    obtain ⟨sameId, node, live, positive, _, _, _, sameRead⟩ :=
      live_read (prefix_settles hp).2.1 pointer
    obtain ⟨lower, upper⟩ := cache
    simp only [Option.some.injEq, Prod.mk.injEq] at read
    obtain ⟨beforeEq, afterEq⟩ := read
    rw [← beforeEq, ← afterEq]
    have heal := Nat.le_trans (liquidation_le_repair uncertainty) (show repair prices.market.price prices.market.uncertainty ≤ _ from upper ▸ backs)
    rw [← lower] at heal
    refine ⟨sameRead, ?_, ?_, fresh, lower ▸ impaired, ?_, ?_⟩
    · rw [sameRead]
      simp [accountOf, node, sameId]
    · rw [sameRead]
      simpa [accountOf, node, live] using positive
    · simpa [replacement, upper] using backs
    · simp [replacement, healed, fresh, heal]
  next => contradiction

theorem clock_cleared {c : Context} {s : Storage} {entry : Entry} {amount : Nat}
    {p : Prefix} {prices : Prices} {before after : Position}
    (hp : depositPrefix c s entry amount = some p)
    (read : rescueRead prices p amount = some (before, after))
    (cache : prices.coherent)
    (uncertainty : prices.market.uncertainty < oraclePrecision)
    (healthEpoch : before.observedEpoch ≤ prices.market.epoch) :
    liquidationStarted prices.market after = 0 ∧ liquidationElapsed prices.market after = 0 := by
  obtain ⟨_, _, _, _, _, _, rfl⟩ := live_replacement hp read cache uncertainty
  simp [liquidationStarted, liquidationElapsed, distressObservation, healed, Nat.max_eq_right healthEpoch]

-- In an operating ledger the accepted report also sets observedPrice.
-- In that case the clock read takes its price shortcut, independently of tags.
theorem clock_cleared_at_observed_price {c : Context} {s : Storage} {entry : Entry} {amount : Nat}
    {p : Prefix} {prices : Prices} {before after : Position}
    (hp : depositPrefix c s entry amount = some p)
    (read : rescueRead prices p amount = some (before, after))
    (cache : prices.coherent)
    (uncertainty : prices.market.uncertainty < oraclePrecision)
    (observed : prices.market.observedPrice = prices.liquidationSlot) :
    liquidationStarted prices.market after = 0 ∧ liquidationElapsed prices.market after = 0 := by
  obtain ⟨_, _, _, _, _, backs, _⟩ := live_replacement hp read cache uncertainty
  have healthy : prices.market.observedPrice ≤ after.maxPrice := by
    rw [observed, cache.1]
    exact Nat.le_trans (liquidation_le_repair uncertainty) backs
  simp [liquidationStarted, liquidationElapsed, distressObservation, healthy]

-- The index bridge is independent of ERC-20 behavior. The caller supplies
-- the same suffix-success flag as in the original INV-64 projection.
theorem projected_execution {c : Context} {s : Storage} {entry : Entry} {amount : Nat}
    {p : Prefix} {prices : Prices} {before after : Position}
    (wallet : Nat → Nat) (custody : Nat) (suffix : Bool)
    (hp : depositPrefix c s entry amount = some p)
    (read : rescueRead prices p amount = some (before, after))
    (cache : prices.coherent)
    (uncertainty : prices.market.uncertainty < oraclePrecision) :
    rescue prices.market ⟨positions s, wallet, custody⟩ (.direct p.owner) amount suffix =
      if suffix then some
        ⟨fun owner => if owner = p.owner then after else positions s owner,
         fun owner => if owner = p.owner then wallet owner - amount else wallet owner,
         custody + amount⟩ else none := by
  obtain ⟨same, _, _, fresh, distressed, backs, result⟩ := live_replacement hp read cache uncertainty
  rw [result, same] at backs ⊢
  rw [same] at distressed
  change repair prices.market.price prices.market.uncertainty ≤
    maxHealthy ((positions s p.owner).rep + amount) (positions s p.owner).commitment prices.market.multiplier at backs
  have heal := Nat.le_trans (liquidation_le_repair uncertainty) backs
  cases suffix <;> simp [rescue, Caller.owner, fresh, distressed, backs, heal, healed] <;> rfl

theorem canonical_execution {c : Context} {s : Storage} {entry : Entry} {amount : Nat}
    {p : Prefix} {prices : Prices} {before after : Position} {obs : Observation}
    {tokens : Nat → TokenState} (binding : Binding obs prices.market (positions s) tokens)
    (ledger : binding.ledger = c.ledger)
    (hp : depositPrefix c s entry amount = some p)
    (read : rescueRead prices p amount = some (before, after))
    (cache : prices.coherent)
    (uncertainty : prices.market.uncertainty < oraclePrecision) {moved : TokenState}
    (pay : binding.origin.move tokens c.ledger p.owner amount = some moved) :
    ordinaryRescue prices.market (positions s) tokens binding p.owner amount =
      some ((fun owner => if owner = p.owner then after else positions s owner), moved) := by
  have indexed := projected_execution (tokens binding.token).balanceOf
    ((tokens binding.token).balanceOf binding.ledger) true hp read cache uncertainty
  rw [← ledger] at pay
  simp [ordinaryRescue, project, indexed, pay]

-- The zero-pointer continuation touches only free REP accounting before transfer.
def freeDeposit (p : Prefix) (amount : Nat) : Option (Account × Cash) :=
  let a := p.settled.account
  let cash := p.settled.cash
  if a.id = 0 ∧ a.free + amount ≤ maxWord ∧ cash.free + amount ≤ maxWord then
    some ({ a with free := a.free + amount }, { cash with free := cash.free + amount })
  else none

-- The old ordinary suffix theorem remains available. This lifts failure to the
-- entry state, including the owner settlement, rather than committing a depositPrefix.
def commitAttempt {α : Type} (entryState : α) (tentative : Option α) (suffix : Bool) : α :=
  if suffix then tentative.getD entryState else entryState

theorem suffix_rollback {α : Type} (entryState : α) (tentative : Option α) :
    commitAttempt entryState tentative false = entryState := rfl

end Inv64.DepositRead
