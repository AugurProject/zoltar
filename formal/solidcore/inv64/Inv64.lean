import Std
import Inv64Source

namespace Inv64

private theorem le_ceilDiv_iff {a n d : Nat} (hd : 0 < d) :
    a ≤ ceilDiv n d ↔ a * d ≤ n + d - 1 :=
  Nat.le_div_iff_mul_le hd

private theorem ceilDiv_le_iff {n d a : Nat} (hd : 0 < d) :
    ceilDiv n d ≤ a ↔ n ≤ a * d := by
  rw [ceilDiv, Nat.div_le_iff_le_mul hd]
  omega

theorem liquidation_le_repair {p u : Nat} (hu : u < oraclePrecision) :
    liquidation p u ≤ repair p u := by
  have hd : 0 < oraclePrecision - u := by omega
  apply (le_ceilDiv_iff hd).2
  have h := Nat.div_mul_le_self (p * oraclePrecision) (oraclePrecision + u)
  have h' := Nat.mul_le_mul_left (liquidation p u)
    (show oraclePrecision - u ≤ oraclePrecision + u by omega)
  calc
    liquidation p u * (oraclePrecision - u) ≤
        liquidation p u * (oraclePrecision + u) := h'
    _ ≤ p * oraclePrecision := h
    _ ≤ p * oraclePrecision + (oraclePrecision - u) - 1 := by omega

def requiredPrincipal (k price multiplier : Nat) : Nat :=
  ceilDiv (ceilDiv (k * price) precision * multiplier) bps

theorem backing_iff {rep k price multiplier : Nat} (hk : 0 < k) (hm : 0 < multiplier) :
    price ≤ maxHealthy rep k multiplier ↔ requiredPrincipal k price multiplier ≤ rep := by
  have hp : 0 < precision := by decide
  have hb : 0 < bps := by decide
  simp only [maxHealthy, Nat.ne_of_gt hk, ite_false, requiredPrincipal]
  rw [Nat.le_div_iff_mul_le hk, Nat.mul_comm price k, ← ceilDiv_le_iff hp,
    Nat.le_div_iff_mul_le hm, ← ceilDiv_le_iff hb]

-- Account/index projection just after checkpoint and settlement of the
-- effective owner. The route correspondence identifies the same live ID
-- and owner before the call when it reaches this branch.
structure Position where
  id : Nat
  owner : Nat
  rep : Nat
  commitment : Nat
  maxPrice : Nat
  observedEpoch : Nat
  mutationEpoch : Nat

structure Market where
  now : Nat
  validUntil : Nat
  price : Nat
  uncertainty : Nat
  multiplier : Nat
  observedPrice : Nat
  epoch : Nat
  restart : Nat
  auctionStart : Nat → Nat → Nat

def Market.fresh (m : Market) : Prop := m.now < m.validUntil
instance (m : Market) : Decidable m.fresh := inferInstanceAs (Decidable (m.now < m.validUntil))

def distressObservation (m : Market) (p : Position) : Nat :=
  if p.maxPrice ≥ m.observedPrice then 0
  else
    let epoch := max p.observedEpoch p.mutationEpoch
    if epoch = m.epoch then 0 else epoch + 1

def liquidationStarted (m : Market) (p : Position) : Nat :=
  let observation := distressObservation m p
  if observation = 0 then 0 else max (m.auctionStart p.id observation) m.restart

def liquidationElapsed (m : Market) (p : Position) : Nat :=
  let observation := distressObservation m p
  if observation = 0 then 0 else m.now - m.auctionStart p.id observation

structure State where
  positions : Nat → Position
  wallet : Nat → Nat
  custody : Nat

-- A sponsored caller represents the successful authenticated self-call.
inductive Caller where
  | direct (sender : Nat)
  | sponsored (sponsor : Nat)

def Caller.owner : Caller → Nat
  | .direct sender => sender
  | .sponsored sponsor => sponsor

def rescue (m : Market) (s : State) (caller : Caller) (amount : Nat)
    (restSucceeded : Bool) : Option State :=
  let owner := caller.owner
  let p := s.positions owner
  let rep := p.rep + amount
  let maxPrice := maxHealthy rep p.commitment m.multiplier
  -- Scoped to the distressed live-position branch. Other abort conditions
  -- (including transfer and any health-target suffix) are in restSucceeded.
  if p.maxPrice < liquidation m.price m.uncertainty ∧ m.fresh ∧
      repair m.price m.uncertainty ≤ maxPrice ∧ restSucceeded = true then
    let mutationEpoch :=
      if m.fresh ∧ liquidation m.price m.uncertainty ≤ maxPrice then m.epoch
      else p.mutationEpoch
    some {
      positions := fun a => if a = owner then { p with rep, maxPrice, mutationEpoch }
                            else s.positions a
      wallet := fun a => if a = owner then s.wallet a - amount else s.wallet a
      custody := s.custody + amount
    }
  else none

def committed (s : State) (result : Option State) : State := result.getD s

theorem rescue_success {m : Market} {s next : State} {caller : Caller} {amount : Nat}
    {restSucceeded : Bool}
    (hu : m.uncertainty < oraclePrecision)
    (hOwner : (s.positions caller.owner).owner = caller.owner)
    (hEpoch : (s.positions caller.owner).observedEpoch ≤ m.epoch)
    (hWallet : amount ≤ s.wallet caller.owner)
    (h : rescue m s caller amount restSucceeded = some next) :
    let before := s.positions caller.owner
    let after := next.positions caller.owner
    m.fresh ∧ repair m.price m.uncertainty ≤ after.maxPrice ∧
      after.maxPrice = maxHealthy after.rep after.commitment m.multiplier ∧
      after.commitment = before.commitment ∧ after.id = before.id ∧
      after.owner = caller.owner ∧ after.rep = before.rep + amount ∧
      after.mutationEpoch = m.epoch ∧
      liquidationStarted m after = 0 ∧ liquidationElapsed m after = 0 ∧
      next.wallet caller.owner + amount = s.wallet caller.owner ∧
      next.custody = s.custody + amount ∧
      ∀ a, a ≠ caller.owner → next.positions a = s.positions a ∧ next.wallet a = s.wallet a := by
  simp only [rescue] at h
  split at h
  next guards =>
    obtain ⟨_, fresh, backing, _⟩ := guards
    have heal := Nat.le_trans (liquidation_le_repair (p := m.price) hu) backing
    simp only [fresh, heal, and_self, ite_true, Option.some.injEq] at h
    subst next
    simp (config := { contextual := true }) [fresh, backing, hOwner, liquidationStarted,
      liquidationElapsed, distressObservation, Nat.max_eq_right hEpoch, Nat.sub_add_cancel hWallet]
  next => contradiction

theorem stale_rollback {m : Market} {s : State} {caller : Caller} {amount : Nat}
    {restSucceeded : Bool} (h : m.validUntil ≤ m.now) :
    rescue m s caller amount restSucceeded = none ∧
    committed s (rescue m s caller amount restSucceeded) = s := by
  simp [rescue, Market.fresh, Nat.not_lt_of_ge h, committed]

theorem short_rollback {m : Market} {s : State} {caller : Caller} {amount : Nat}
    {restSucceeded : Bool}
    (hk : 0 < (s.positions caller.owner).commitment) (hm : 0 < m.multiplier)
    (short : amount < requiredPrincipal (s.positions caller.owner).commitment
      (repair m.price m.uncertainty) m.multiplier - (s.positions caller.owner).rep) :
    rescue m s caller amount restSucceeded = none ∧
    committed s (rescue m s caller amount restSucceeded) = s := by
  have h : ¬ repair m.price m.uncertainty ≤ maxHealthy ((s.positions caller.owner).rep + amount)
      (s.positions caller.owner).commitment m.multiplier := by
    rw [backing_iff hk hm]
    omega
  simp [rescue, h, committed]

theorem threshold_exact {m : Market} {s : State} {caller : Caller} {amount : Nat}
    (hk : 0 < (s.positions caller.owner).commitment) (hm : 0 < m.multiplier)
    (distressed : (s.positions caller.owner).maxPrice < liquidation m.price m.uncertainty)
    (fresh : m.fresh) :
    (∃ next, rescue m s caller amount true = some next) ↔
      requiredPrincipal (s.positions caller.owner).commitment
        (repair m.price m.uncertainty) m.multiplier - (s.positions caller.owner).rep ≤ amount := by
  simp only [rescue, distressed, fresh, backing_iff hk hm, and_true, true_and]
  split <;> simp_all <;> omega

theorem suffix_rollback (m : Market) (s : State) (caller : Caller) (amount : Nat) :
    rescue m s caller amount false = none ∧ committed s (rescue m s caller amount false) = s := by
  simp [rescue, committed]

-- A higher owner-specific funding floor is outside the catalogue threshold.
-- These projected inputs pass the exact live-position guard at equality
-- even though the resulting backing falls below that higher floor.
theorem funded_rescue :
    maxHealthy 81 100 10000 < liquidation 900000000000000000 1000000 ∧
    liquidation 900000000000000000 1000000 ≤ maxHealthy (81 + 1) 100 10000 ∧
    maxHealthy (81 + 1) 100 10000 < repair 900000000000000000 1000000 ∧
    repair 900000000000000000 1000000 = maxHealthy (81 + 19) 100 10000 ∧
    maxHealthy (81 + 19) 100 10000 < 2000000000000000000 := by decide

end Inv64

#print axioms Inv64.rescue_success
#print axioms Inv64.stale_rollback
#print axioms Inv64.short_rollback
#print axioms Inv64.suffix_rollback
#print axioms Inv64.threshold_exact
#print axioms Inv64.funded_rescue
