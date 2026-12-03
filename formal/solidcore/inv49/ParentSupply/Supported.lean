import Admission

namespace Inv49.Supported

open GenesisFunding
open Inv64.CanonicalRescue (TokenState)
open CanonicalFunding (approve)

/-- The successful checked balance move and the allowance convention are
    independent of how the token computes its gross supply. -/
def move (keep : Bool) (s : TokenState) (op sender to amount : Nat) : Option TokenState := do
  let t ← externalTransfer s op sender to amount
  return approve t sender op (remainingAllowance keep (s.allowance sender op) amount)

theorem effect (done : move keep s op sender to amount = some t) (distinct : sender ≠ to) :
    Movement s t op sender to amount keep := by
  cases h : externalTransfer s op sender to amount with
  | none => simp [move, h] at done
  | some moved =>
    simp [move, h] at done
    subst t
    have m := external_movement distinct h
    refine ⟨m.debit, m.credit, m.balances, ?_, ?_, m.supply⟩
    · simp [approve]
    · intro a b other
      rcases other with ha | hb
      · simpa [approve, ha] using m.allowances a b (Or.inl ha)
      · simpa [approve, hb] using m.allowances a b (Or.inr hb)

/-- The environment of the getter (including time and external supply
    inputs) is fixed across the observed funding and approval calls. -/
def token (keep : Bool) (gross : Nat → Option Nat) : TokenBehavior where
  preserveMaximum := keep
  reads := fun s n => gross s.totalSupply = some n
  moves := fun s op sender to amount t => move keep s op sender to amount = some t
  approves := fun s owner op n t => owner ≠ 0 ∧ op ≠ 0 ∧ t = approve s owner op n
  readUnique := fun x y => Option.some.inj (y.symm.trans x)
  stableMove := by
    intro s t op sender to amount x y done old next
    cases h : externalTransfer s op sender to amount with
    | none => simp [move, h] at done
    | some moved =>
      simp [move, h] at done
      subst t
      have same := afterParentFork.stableMove h (x := s.totalSupply) (y := moved.totalSupply) rfl rfl
      change gross moved.totalSupply = some y at next
      rw [same] at next
      exact Option.some.inj (next.symm.trans old)
  stableApprove := by
    rintro s t owner op n x y ⟨_, _, rfl⟩ old next
    exact Option.some.inj (next.symm.trans old)
  moveEffect := fun distinct done => effect done distinct
  approveEffect := fun ⟨_, _, eq⟩ => eq

theorem admission (keep : Bool) (gross : Nat → Option Nat) {d i tr outside reporter resealed final}
    (run : Admission.GenesisRun (token keep gross) d i tr outside reporter resealed final) :
    nativeThreshold i tr = reporterThreshold i tr ∧ Admission.genesisProperty i tr final := by
  obtain ⟨_, _, _, _, first, second, _⟩ := successful run.admission
  exact ⟨second.trans first.symm, Admission.genesis run⟩

end Inv49.Supported

#print axioms Inv49.Supported.effect
#print axioms Inv49.Supported.admission
