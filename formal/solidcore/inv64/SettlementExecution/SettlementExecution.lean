import ClaimSettlement
import RejectedDeposit

set_option autoImplicit false

namespace Inv64.SettlementExecution

open DepositRead
open CombinedDeposit (Route)
open RejectedDeposit (Snapshot Trace RollsBack EntryInputs LiveInputs)
open Inv59Installation (Address Endpoints)
open Inv59ClaimSettlement (Opening Accounting CheckpointCalls)
open CanonicalRescue (TokenState maxWord)

-- All observations are at the operation-entry checkpoint in opening.frame.
-- The ancestor tags are keyed by installed index, root and root-relative path.
structure Cut where
  opening : Opening
  endpoints : Endpoints
  installedIndex : Address → Address
  context : Context
  prices : Prices
  rep : TokenState
  calls : CheckpointCalls
  path : List Bool
  branchEpoch : Address → Nat → List Bool → Nat

-- Produce the ancestor tags leaf-first, excluding the leaf itself.
def ancestors (tag : List Bool → Nat) : List Bool → List Nat
  | [] => []
  | direction :: rest => ancestors (fun path => tag (direction :: path)) rest ++ [tag []]

def innerSender (c : Cut) : Route → Nat
  | .direct sender => sender
  | .sponsored _ => c.context.ledger

def openingAccounting (c : Cut) : Accounting :=
  ⟨c.opening.frame.words, c.opening.roots c.endpoints.index⟩

def openingStorage (c : Cut) : Storage :=
  Inv59ClaimSettlement.storageAt c.opening c.opening.frame c.endpoints.index

def pathTags (c : Cut) (r : Route) : List Nat :=
  let s := openingStorage c
  let node := (s.leaves (s.owners r.owner).id).node
  let root := c.opening.rootOf c.endpoints.index node
  ancestors (c.branchEpoch c.endpoints.index root) c.path

def snapshot (c : Cut) (r : Route) : Snapshot :=
  let s := openingStorage c
  let id := (s.owners r.owner).id
  let leaves := fun i =>
    if i = id then
      let leaf := s.leaves i
      {leaf with healthEpoch := pathEpoch leaf.healthEpoch (pathTags c r)}
    else s.leaves i
  ⟨c.context, {s with leaves}, c.prices, c.rep⟩

private theorem epoch_max (a b : Nat) (tags : List Nat) :
    pathEpoch (max a b) tags = max a (pathEpoch b tags) := by
  induction tags generalizing b with
  | nil => rfl
  | cons tag tags ih =>
    change pathEpoch (max (max a b) tag) tags = max a (pathEpoch (max b tag) tags)
    rw [Nat.max_assoc, ih]

-- The root-first pushes fold the tags into the leaf in reverse walk order.
-- The resulting stored tag is the original effective health epoch.
theorem touch_epoch (stored : Nat) (tags : List Nat) :
    pathEpoch stored tags.reverse = pathEpoch stored tags := by
  induction tags generalizing stored with
  | nil => rfl
  | cons tag tags ih =>
    simp only [pathEpoch, List.reverse_cons, List.foldl_append, List.foldl_cons, List.foldl_nil]
    change max (pathEpoch stored tags.reverse) tag = pathEpoch (max stored tag) tags
    rw [ih, Nat.max_comm stored tag, epoch_max, Nat.max_comm tag]

structure Receipt where
  accounting : Accounting
  tree : Inv22.IndexFees.Tree
  fee : Nat
  deposit : Prefix

def selectedFees (c : Cut) (r : Route) (p : Receipt) (id : Nat) : Nat :=
  let s := (snapshot c r).storage
  if id = (s.owners r.owner).id then p.fee else (s.leaves id).fees

-- Execute the ordinary deposit projection without INV-59's payout gates.
-- INV-59 checkpoint runs before the live leaf is touched and settled.
def execute (c : Cut) (r : Route) (amount : Nat) : Option Receipt := do
  let s := snapshot c r
  let id := (s.storage.owners r.owner).id
  let l := s.storage.leaves id
  if c.opening.frame.target ≠ c.endpoints.ledger ∨
      c.context.ledger ≠ c.endpoints.ledger.val ∨ c.endpoints.index = 0 ∨
      c.installedIndex c.endpoints.ledger ≠ c.endpoints.index ∨
      c.context.adapter ≠ c.opening.adapter c.endpoints.ledger ∨
      c.opening.frame.caller.val ≠ innerSender c r ∨
      (c.opening.frame.words (.reportOwner c.context.ledger)).val ≠ c.context.reportOwner ∨
      resolve c.context r.entry ≠ some r.owner ∨
      id = 0 ∨ l.node = 0 ∨ l.owner ≠ r.owner ∨ l.retired = true ∨ l.commitment = 0 ∨
      (c.opening.detached c.endpoints.index l.node).isSome then none
  else
    let a ← Inv59ClaimSettlement.checkpoint c.endpoints c.opening (some c.calls)
    let root ← a.roots (c.opening.rootOf c.endpoints.index l.node)
    let tree ← Inv59ClaimSettlement.touch c.path root
    let (node, fee) ← Inv59ClaimSettlement.pathLeaf c.path tree
    if node ≠ l.node ∨ fee ≥ 2 ^ 128 ∨ (Inv59ClaimSettlement.uniqueFee node root).isSome = false then none
    else
      let fees := fun i => if i = id then fee else (s.storage.leaves i).fees
      let p ← depositPrefix c.context (withCheckpointFees s.storage fees) r.entry amount
      pure ⟨a, tree, fee, p⟩

theorem executed_prefix {c : Cut} {r : Route} {amount : Nat} {p : Receipt}
    (ran : execute c r amount = some p)
    (distressed : (positions (snapshot c r).storage r.owner).maxPrice < c.prices.liquidationSlot) :
    let s := snapshot c r
    let id := (s.storage.owners r.owner).id
    let l := s.storage.leaves id
    let fees := selectedFees c r p
    c.opening.frame.target = c.endpoints.ledger ∧
    c.context.ledger = c.endpoints.ledger.val ∧
    c.installedIndex c.endpoints.ledger = c.endpoints.index ∧
    l.owner = r.owner ∧
    Inv59ClaimSettlement.checkpoint c.endpoints c.opening (some c.calls) = some p.accounting ∧
    Inv59ClaimSettlement.effective c.opening c.endpoints p.accounting l.node = some p.fee ∧
    depositPrefix c.context (withCheckpointFees s.storage fees) r.entry amount = some p.deposit ∧
    p.deposit.owner = r.owner ∧
    accountOf p.deposit.settled.account.id p.deposit.settled.leaf = positions s.storage r.owner ∧
    p.deposit.settled.account.id = id ∧ LiveInputs s fees r.owner ∧
    p.deposit.settled.leaf.healthEpoch =
      pathEpoch ((openingStorage c).leaves id).healthEpoch (pathTags c r).reverse ∧
    ∃ root, p.accounting.roots (c.opening.rootOf c.endpoints.index l.node) = some root ∧
      Inv59ClaimSettlement.touch c.path root = some p.tree ∧
      Inv59ClaimSettlement.pathLeaf c.path p.tree = some (l.node, p.fee) := by
  simp only [execute, Option.bind_eq_bind, Option.bind] at ran
  split at ran
  · contradiction
  next admissible =>
    simp only [not_or, Bool.not_eq_true, Decidable.not_not] at admissible
    obtain ⟨addressed, ledger, _, index, _, _, _, ownerCheck, ptr, node, owner, live, commitment, attached⟩ := admissible
    split at ran
    · contradiction
    next a checkpoint =>
      dsimp only at ran
      split at ran
      · contradiction
      next root rootRead =>
        dsimp only at ran
        split at ran
        · contradiction
        next tree touched =>
          dsimp only at ran
          split at ran
          · contradiction
          next word leafRead =>
            obtain ⟨nodeRead, fee⟩ := word
            dsimp only at ran
            split at ran
            · contradiction
            next feeCheck =>
              simp only [not_or, Decidable.not_not, Nat.not_le, Bool.not_eq_false] at feeCheck
              obtain ⟨nodeEq, _, unique⟩ := feeCheck
              split at ran
              · contradiction
              next deposit hp =>
                simp only [pure, Option.some.injEq] at ran
                subst p
                have howner := (prefix_settles hp).1
                have own : deposit.owner = r.owner := by
                  exact Option.some.inj (howner.symm.trans ownerCheck)
                have settled := (prefix_settles hp).2.1
                rw [own] at settled
                have writes := Inv59ClaimSettlement.settlement_writes settled
                have pointer : deposit.settled.account.id = ((snapshot c r).storage.owners r.owner).id := by
                  simpa [withCheckpointFees, live, commitment] using writes.2.1
                have read := (live_read settled (fun zero => ptr (pointer.symm.trans zero))).2.2.2.2.2.2.2
                refine ⟨addressed, ledger, index, owner, checkpoint, ?_, hp, own, read, pointer,
                  ⟨ptr, node, live, commitment, ?_, distressed⟩, ?_, root, rootRead, touched, ?_⟩
                · have absent : c.opening.detached c.endpoints.index
                      ((snapshot c r).storage.leaves ((snapshot c r).storage.owners r.owner).id).node = none :=
                      Option.isNone_iff_eq_none.mp (Option.isSome_eq_false_iff.mp attached)
                  obtain ⟨effectiveFee, effectiveRead⟩ := Option.isSome_iff_exists.mp unique
                  have sameFee := Inv59ClaimSettlement.touched_leaf_fee touched leafRead effectiveRead
                  rw [nodeEq] at effectiveRead
                  simpa [Inv59ClaimSettlement.effective, Inv59ClaimSettlement.touchRoot, absent,
                    rootRead, ← sameFee] using effectiveRead
                · simp [settle, withCheckpointFees, ptr, claim, node, live] at settled
                  simpa [selectedFees] using settled.1
                · have leaf := congrArg Leaf.healthEpoch writes.2.2.2.2.1
                  simpa [show ((openingStorage c).owners r.owner).id ≠ 0 from ptr, withCheckpointFees, snapshot, touch_epoch] using leaf
                · simpa [nodeEq] using leafRead

private theorem checked_entry {c : Cut} {r : Route} {amount : Nat} {s : Storage} {p : Prefix}
    (hp : depositPrefix c.context s r.entry amount = some p)
    (owner : p.owner = r.owner)
    (auth : r.authorized c.context c.prices.market) :
    EntryInputs (snapshot c r) r amount := by
  have resolved := (prefix_settles hp).1
  have ready : c.context.initialized = true ∧ c.context.entered = false := by
    cases initialized : c.context.initialized <;> cases entered : c.context.entered <;>
      simp_all [resolve]
  have guards : c.context.importing = false ∧ c.context.forkTime = 0 ∧
      r.owner ≠ c.context.forkAuthority ∧ 0 < amount ∧ r.owner ≠ c.context.adapter := by
    simp only [depositPrefix, Option.bind_eq_bind, resolved, Option.bind_some, owner] at hp
    split at hp
    next valid => simpa [and_assoc] using valid
    next => contradiction
  exact ⟨auth, ready.1, ready.2, ⟨guards.1, guards.2.1⟩,
    ⟨guards.2.2.1, guards.2.2.2.2, guards.2.2.2.1⟩⟩

-- The exact replacement and clock clear use the same settled position.
theorem successful_clock {c : Cut} {r : Route} {amount : Nat} {p : Receipt}
    (ran : execute c r amount = some p)
    (distressed : (positions (snapshot c r).storage r.owner).maxPrice < c.prices.liquidationSlot)
    (fresh : c.prices.market.fresh)
    (fits : replacementFits c.prices.market (positions (snapshot c r).storage r.owner) amount)
    (backed : c.prices.conservativeSlot ≤ maxHealthy
      ((positions (snapshot c r).storage r.owner).rep + amount)
      (positions (snapshot c r).storage r.owner).commitment c.prices.market.multiplier)
    (cache : c.prices.coherent)
    (uncertainty : c.prices.market.uncertainty < oraclePrecision)
    (observed : c.prices.market.observedPrice = c.prices.liquidationSlot) :
    let before := positions (snapshot c r).storage r.owner
    let after := replacement c.prices.market before amount c.prices.liquidationSlot
    rescueRead c.prices p.deposit amount = some (before, after) ∧
    liquidationStarted c.prices.market after = 0 ∧ liquidationElapsed c.prices.market after = 0 := by
  obtain ⟨_, _, _, _, _, _, hp, _, read, id, live, _, _⟩ := executed_prefix ran distressed
  have nonzero : p.deposit.settled.account.id ≠ 0 := id.symm ▸ live.pointer
  have rescue : rescueRead c.prices p.deposit amount =
      some (positions (snapshot c r).storage r.owner,
        replacement c.prices.market (positions (snapshot c r).storage r.owner) amount c.prices.liquidationSlot) := by
    simp [rescueRead, nonzero, read, distressed, fresh, fits, backed]
  exact ⟨rescue, clock_cleared_at_observed_price hp rescue cache uncertainty observed⟩

-- Project effective fees from the checkpointed forest. Touch preserves the
-- sibling shares, and settlement overwrites only the selected leaf.
def rescueStorage (c : Cut) (r : Route) (p : Receipt) (after : Position) : Storage :=
  let s := (snapshot c r).storage
  let fees := fun id =>
    (Inv59ClaimSettlement.effective c.opening c.endpoints p.accounting (s.leaves id).node).getD
      (s.leaves id).fees
  let settled := RejectedDeposit.settledStorage (withCheckpointFees s fees) p.deposit
  { settled with leaves := fun id =>
      if id = p.deposit.settled.account.id then
        { p.deposit.settled.leaf with
          rep := after.rep
          commitment := after.commitment
          price := after.maxPrice
          mutationEpoch := after.mutationEpoch }
      else settled.leaves id }

-- The transfer result gates commitment of both settlement and replacement.
def commitRescue (c : Cut) (r : Route) (amount : Nat) (transfer : Option TokenState) : Option Snapshot := do
  let p ← execute c r amount
  let (_, after) ← rescueRead c.prices p.deposit amount
  let moved ← transfer
  pure { snapshot c r with storage := rescueStorage c r p after, rep := moved }

theorem rescue_writes {c : Cut} {r : Route} {amount : Nat} {p : Receipt}
    (ran : execute c r amount = some p)
    (distressed : (positions (snapshot c r).storage r.owner).maxPrice < c.prices.liquidationSlot) :
    let s := (snapshot c r).storage
    let id := (s.owners r.owner).id
    let after := replacement c.prices.market (positions s r.owner) amount c.prices.liquidationSlot
    let post := rescueStorage c r p after
    (post.owners r.owner).id = id ∧
    (post.owners r.owner).fees = (s.owners r.owner).fees + p.fee ∧
    (post.leaves id).fees = 0 ∧ positions post r.owner = after ∧
    ∀ sibling share : Nat, sibling ≠ id →
      Inv59ClaimSettlement.effective c.opening c.endpoints p.accounting (s.leaves sibling).node =
        some share → (post.leaves sibling).fees = share := by
  obtain ⟨_, _, _, _, _, _, hp, owner, read, id, live, _, _⟩ := executed_prefix ran distressed
  have settled := (prefix_settles hp).2.1
  rw [owner] at settled
  have writes := Inv59ClaimSettlement.settlement_writes settled
  have fees : p.deposit.settled.account.fees =
      ((snapshot c r).storage.owners r.owner).fees + p.fee := by
    simpa [withCheckpointFees, selectedFees, live.pointer] using writes.1
  have leaf := writes.2.2.2.2.1
  simp [live.pointer, withCheckpointFees, live.live] at leaf
  have cleared : p.deposit.settled.leaf.fees = 0 := by rw [leaf]
  have node : p.deposit.settled.leaf.node ≠ 0 := by rw [leaf]; exact live.node
  have active : p.deposit.settled.leaf.retired = false := by rw [leaf]
  dsimp only
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · simp [rescueStorage, RejectedDeposit.settledStorage, owner, id]
  · simp [rescueStorage, RejectedDeposit.settledStorage, owner, fees]
  · simp [rescueStorage, RejectedDeposit.settledStorage, owner, id, cleared]
  · rw [← read]
    simp [positions, rescueStorage, RejectedDeposit.settledStorage, owner, id,
      accountOf, node, active, replacement]
  · intro sibling share distinct effective
    simp [rescueStorage, RejectedDeposit.settledStorage, owner, id, distinct, withCheckpointFees, effective]

-- Ordinary deposit completes with the canonical REP transfer. The combined
-- entry additionally needs the target delegatecall to succeed.
theorem successful_deposit {c : Cut} {r : Route} {amount : Nat} {p : Receipt}
    {obs : CanonicalRescue.Observation} {tokens : Nat → TokenState} {moved : TokenState}
    (binding : CanonicalRescue.Binding obs c.prices.market (positions (snapshot c r).storage) tokens)
    (ledger : binding.ledger = c.context.ledger)
    (rep : tokens binding.token = c.rep)
    (ran : execute c r amount = some p)
    (distressed : (positions (snapshot c r).storage r.owner).maxPrice < c.prices.liquidationSlot)
    (fresh : c.prices.market.fresh)
    (fits : replacementFits c.prices.market (positions (snapshot c r).storage r.owner) amount)
    (backed : c.prices.conservativeSlot ≤ maxHealthy
      ((positions (snapshot c r).storage r.owner).rep + amount)
      (positions (snapshot c r).storage r.owner).commitment c.prices.market.multiplier)
    (cache : c.prices.coherent)
    (uncertainty : c.prices.market.uncertainty < oraclePrecision)
    (observed : c.prices.market.observedPrice = c.prices.liquidationSlot)
    (pay : binding.origin.move tokens c.context.ledger r.owner amount = some moved) :
    let before := positions (snapshot c r).storage r.owner
    let after := replacement c.prices.market before amount c.prices.liquidationSlot
    CanonicalRescue.ordinaryRescue c.prices.market (positions (snapshot c r).storage) tokens
      binding r.owner amount =
      some ((fun owner => if owner = r.owner then after else positions (snapshot c r).storage owner), moved) ∧
    tokens binding.token = (snapshot c r).rep ∧
    let committed := { snapshot c r with storage := rescueStorage c r p after, rep := moved }
    commitRescue c r amount (binding.origin.move tokens c.context.ledger r.owner amount) = some committed ∧
    liquidationStarted committed.prices.market (positions committed.storage r.owner) = 0 ∧
    liquidationElapsed committed.prices.market (positions committed.storage r.owner) = 0 := by
  obtain ⟨_, _, _, _, _, _, hp, owner, _, _, _, _, _⟩ := executed_prefix ran distressed
  obtain ⟨read, clocks⟩ := successful_clock ran distressed fresh fits backed cache uncertainty observed
  have committed := pay
  rw [← owner] at pay
  have result := canonical_execution
    (s := withCheckpointFees (snapshot c r).storage (selectedFees c r p))
    binding ledger hp read cache uncertainty pay
  refine ⟨by simpa only [owner] using! result, rep, ?_, ?_⟩
  · simp [commitRescue, ran, read, committed]
  · change liquidationStarted c.prices.market (positions (rescueStorage c r p _) r.owner) = 0 ∧
      liquidationElapsed c.prices.market (positions (rescueStorage c r p _) r.owner) = 0
    rw [(rescue_writes ran distressed).2.2.2.1]
    exact clocks

-- Run the published rejection semantics with the fee derived by execute.
def reject (c : Cut) (r : Route) (amount : Nat) : Option (Receipt × Trace) := do
  let p ← execute c r amount
  let trace ← RejectedDeposit.run (snapshot c r) r (selectedFees c r p) amount
  pure (p, trace)

theorem stale {c : Cut} {r : Route} {amount : Nat} {p : Receipt}
    (ran : execute c r amount = some p)
    (auth : r.authorized c.context c.prices.market)
    (distressed : (positions (snapshot c r).storage r.owner).maxPrice < c.prices.liquidationSlot)
    (expired : c.prices.market.validUntil ≤ c.prices.market.now) :
    ∃ out, reject c r amount = some (p, out) ∧
      RollsBack (snapshot c r) r (selectedFees c r p) .stale out := by
  obtain ⟨_, _, _, _, _, _, hp, owner, _, _, live, _, _⟩ := executed_prefix ran distressed
  have entry := checked_entry hp owner auth
  obtain ⟨out, rejected, frame⟩ := RejectedDeposit.stale entry live expired
  exact ⟨out, by simp [reject, ran, rejected], frame⟩

theorem undersized {c : Cut} {r : Route} {amount : Nat} {p : Receipt}
    (ran : execute c r amount = some p)
    (auth : r.authorized c.context c.prices.market)
    (distressed : (positions (snapshot c r).storage r.owner).maxPrice < c.prices.liquidationSlot)
    (fresh : c.prices.market.fresh)
    (fits : replacementFits c.prices.market (positions (snapshot c r).storage r.owner) amount)
    (short : amount < requiredPrincipal (positions (snapshot c r).storage r.owner).commitment
      c.prices.conservativeSlot c.prices.market.multiplier - (positions (snapshot c r).storage r.owner).rep) :
    ∃ out, reject c r amount = some (p, out) ∧
      RollsBack (snapshot c r) r (selectedFees c r p) .short out := by
  obtain ⟨_, _, _, _, _, _, hp, owner, _, _, live, _, _⟩ := executed_prefix ran distressed
  have entry := checked_entry hp owner auth
  obtain ⟨out, rejected, frame⟩ := RejectedDeposit.undersized entry live fresh fits short
  exact ⟨out, by simp [reject, ran, rejected], frame⟩

theorem accounting_rollback {c : Cut} {r : Route} {p : Receipt} {out : Trace}
    {reason : RejectedDeposit.Rejection}
    (frame : RollsBack (snapshot c r) r (selectedFees c r p) reason out) :
    commitAttempt (snapshot c r, openingAccounting c) (some (out.tentative, p.accounting)) false =
      (out.outer.committed, openingAccounting c) := by
  rw [frame.restored]
  exact DepositRead.suffix_rollback _ _

#print axioms epoch_max
#print axioms touch_epoch
#print axioms executed_prefix
#print axioms checked_entry
#print axioms successful_clock
#print axioms rescue_writes
#print axioms successful_deposit
#print axioms stale
#print axioms undersized
#print axioms accounting_rollback
end Inv64.SettlementExecution
