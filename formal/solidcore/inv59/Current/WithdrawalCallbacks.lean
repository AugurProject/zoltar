import QueuePayments

namespace Inv59Current.WithdrawalCallbacks
open Inv59.Payout
open ObservedBurn (Legs checked)

abbrev Assignments := Nat → Nat

-- Projection while the outer Services nonReentrant modifier holds its lock.
inductive Effect where
  | unchanged
  | credit (ledger amount : Nat)
  | nestedWithdrawal
  | sequence (first second : Effect)
  | reverted (body : Effect)

def applyEffect (s : Assignments) : Effect → Option Assignments
  | .unchanged | .reverted _ => some s
  | .nestedWithdrawal => none
  | .credit k x =>
    if s k + x < 2^256 then some (put s k (s k + x)) else none
  | .sequence left right => (applyEffect s left).bind fun mid => applyEffect mid right

def credits (key : Nat) : Effect → Nat
  | .credit k x => if key = k then x else 0
  | .sequence left right => credits key left + credits key right
  | _ => 0

theorem credit_sum {s after : Assignments} (effect : Effect)
    (ran : applyEffect s effect = some after) (key : Nat) :
    after key = s key + credits key effect := by
  induction effect generalizing s after with
  | unchanged | reverted => simpa [applyEffect, credits] using congrArg (fun v => (v.getD s) key) ran.symm
  | nestedWithdrawal => simp [applyEffect] at ran
  | credit k x =>
    simp only [applyEffect] at ran
    split at ran
    · obtain rfl := Option.some.inj ran
      by_cases eq : key = k <;> simp [credits, put, eq]
    · contradiction
  | sequence left right ih jh =>
    cases hl : applyEffect s left with
    | none => simp [applyEffect, hl] at ran
    | some mid =>
      have hr : applyEffect mid right = some after := by simpa [applyEffect, hl] using ran
      rw [jh hr, ih hl, credits, Nat.add_assoc]

structure Window where
  funding : Effect
  payout : Effect

-- A zero Settlement payment returns without an external token call.
def usedFunding (s : State) (w : Window) : Effect :=
  if s.settlementFees = 0 then .unchanged else w.funding

def withdraw (obs : Legs) (c : Custody) (caller : Nat) (s : State) (w : Window) :
    Option (Assignments × Payment) := do
  let amount := s.capital caller
  if amount = 0 then none else
    let cleared := put s.capital caller 0
    let funded ← applyEffect cleared (usedFunding s w)
    if s.settlementFees ≠ 0 then
      checked obs.settlement (settlementPayment c s)
    let after ← applyEffect funded w.payout
    let payment := ⟨c.services, caller, amount⟩
    checked obs.assignment payment
    pure (after, payment)

theorem saved_payment {obs : Legs} {c : Custody} {caller : Nat} {s : State} {w : Window}
    {after : Assignments} {payment : Payment} (ok : withdraw obs c caller s w = some (after, payment)) :
    payment = ⟨c.services, caller, s.capital caller⟩ ∧
    ∀ k, after k = (if k = caller then 0 else s.capital k) +
      credits k (usedFunding s w) + credits k w.payout := by
  simp only [withdraw, Option.bind_eq_bind] at ok
  split at ok
  · contradiction
  · rename_i positive
    cases hf : applyEffect (put s.capital caller 0) (usedFunding s w) with
    | none => simp [hf] at ok
    | some mid =>
      cases hp : applyEffect mid w.payout with
      | none => by_cases fees : s.settlementFees = 0 <;>
          cases hs : checked obs.settlement (settlementPayment c s) <;> simp_all
      | some final =>
        have result : after = final ∧ payment = ⟨c.services, caller, s.capital caller⟩ := by
          by_cases fees : s.settlementFees = 0 <;>
            cases hs : checked obs.settlement (settlementPayment c s) <;>
            cases ha : checked obs.assignment ⟨c.services, caller, s.capital caller⟩ <;> simp_all
        obtain ⟨rfl, rfl⟩ := result
        exact ⟨rfl, fun k => by rw [credit_sum _ hp, credit_sum _ hf]; rfl⟩

-- Separate the actual collateral checks from the computation of committed
-- credits. A rejected leg also discards credits posted during an earlier leg.
theorem classify (obs : Legs) (c : Custody) (caller : Nat) (s : State) (w : Window) :
    withdraw obs c caller s w =
      if QueuePayments.acceptsWithdrawal obs c caller s then
        (applyEffect (put s.capital caller 0) (.sequence (usedFunding s w) w.payout)).map
          (fun after => (after, ⟨c.services, caller, s.capital caller⟩))
      else none := by
  by_cases positive : s.capital caller = 0 <;> by_cases fees : s.settlementFees = 0 <;>
    cases hf : applyEffect (put s.capital caller 0) (usedFunding s w) <;>
    cases hs : checked obs.settlement (settlementPayment c s) <;>
    cases ha : checked obs.assignment (assignedPayment c caller s) <;>
    simp_all [withdraw, QueuePayments.acceptsWithdrawal, applyEffect, assignedPayment,
      Option.bind_eq_bind, Option.map_eq_bind, Function.comp_def]

def committed (s : State) (attempt : Option (Assignments × Payment)) : Assignments :=
  (attempt.map Prod.fst).getD s.capital

theorem rejected_restores (obs : Legs) (c : Custody) (caller : Nat) (s : State) (w : Window)
    (rejected : QueuePayments.acceptsWithdrawal obs c caller s = false ∨
      applyEffect (put s.capital caller 0) (.sequence (usedFunding s w) w.payout) = none) :
    committed s (withdraw obs c caller s w) = s.capital := by
  rw [classify]
  rcases rejected with token | callback
  · simp [committed, token]
  · by_cases eligible : QueuePayments.acceptsWithdrawal obs c caller s <;>
      simp [committed, eligible, callback]

private def custody : Custody := ⟨1, 2⟩
private def opening : State :=
  let assigned := fun k => if k = 3 then 5 else if k = 4 then 7 else 0
  ⟨assigned, fun _ => 0, fun _ => 0, assigned, 12,
    fun _ => 0, fun _ => 0, fun _ => 0, fun _ => 0⟩

private def window : Window :=
  ⟨.credit 3 2, .sequence (.reverted (.credit 4 100)) (.credit 4 3)⟩

private def leg (expected : Payment) (fromBefore toBefore : Nat) :
    ObservedBurn.Observation := fun p =>
  if p = expected then
    some ⟨true, true, .decodedTrue, toBefore, toBefore + p.amount, fromBefore,
      fromBefore - p.amount⟩
  else none

private def legs : Legs :=
  ⟨leg ⟨1, 2, 12⟩ 12 0, leg ⟨2, 3, 5⟩ 12 0, fun _ => none⟩

theorem credit_during_delivery :
    let refused := {legs with assignment := fun _ => none}
    let success := withdraw legs custody 3 opening window
    committed opening (withdraw refused custody 3 opening window) = opening.capital ∧
    success.map Prod.snd = some ⟨2, 3, 5⟩ ∧
    committed opening success 3 = 2 ∧ committed opening success 4 = 10 := by
  refine ⟨rejected_restores _ _ _ _ _ (.inl (by decide)), ?_⟩
  decide

#print axioms credit_sum
#print axioms saved_payment
#print axioms classify
#print axioms rejected_restores
#print axioms credit_during_delivery
end Inv59Current.WithdrawalCallbacks
