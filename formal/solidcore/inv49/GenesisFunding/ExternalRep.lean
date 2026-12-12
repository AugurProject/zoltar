import GenesisFunding

namespace Inv49.GenesisFunding

open Inv64.CanonicalRescue (TokenState maxWord writeBalance)
open CanonicalFunding (approve)

/-- Successful REPv2 transfer and logger return, followed by checked allowance subtraction. -/
def externalTransfer (s : TokenState) (operator sender recipient amount : Nat) : Option TokenState := do
  if sender = 0 ∨ recipient = 0 ∨ operator = 0 ∨ s.balanceOf sender < amount then none
  else
    let debited := writeBalance s.balanceOf sender (s.balanceOf sender - amount)
    let credit := debited recipient + amount
    if maxWord < credit ∨ s.allowance sender operator < amount then none
    else
      let transferred := { s with balanceOf := writeBalance debited recipient credit }
      some (approve transferred sender operator (s.allowance sender operator - amount))

theorem external_movement {s t : TokenState} {op sender to n : Nat}
    (distinct : sender ≠ to) (run : externalTransfer s op sender to n = some t) :
    Movement s t op sender to n false := by
  simp only [externalTransfer] at run
  split at run
  · contradiction
  next guards =>
    split at run
    · contradiction
    next =>
      have funds : n ≤ s.balanceOf sender := by omega
      obtain rfl := Option.some.inj run
      refine ⟨?_, ?_, ?_, ?_, ?_, rfl⟩
      · simp [approve, writeBalance, distinct, Nat.sub_add_cancel funds]
      · simp [approve, writeBalance, Ne.symm distinct]
      · intro a ha hb
        simp [approve, writeBalance, ha, hb]
      · simp [approve, remainingAllowance]
      · intro a b other
        rcases other with ha | hb <;> simp [approve, *]

/-- A non-genesis REPv2 universe whose parent's fork has ended returns ERC-20 totalSupply. -/
def afterParentFork : TokenBehavior where
  preserveMaximum := false
  reads := fun s n => n = s.totalSupply
  moves := fun s op sender to n t => externalTransfer s op sender to n = some t
  approves := fun s owner op n t => owner ≠ 0 ∧ op ≠ 0 ∧ t = approve s owner op n
  readUnique := fun x y => y.trans x.symm
  stableMove := by
    intro s t op sender to n x y run old new
    simp only [externalTransfer] at run
    split at run
    · contradiction
    next =>
      split at run
      · contradiction
      next =>
        obtain rfl := Option.some.inj run
        exact new.trans old.symm
  stableApprove := by
    rintro s t owner op n x y ⟨_, _, rfl⟩ old new
    exact new.trans old.symm
  moveEffect := external_movement
  approveEffect := fun ⟨_, _, eq⟩ => eq

theorem external_admission {i : Invocation} {tr : Trace} (c : Committed afterParentFork i tr) :
    let T := reporterThreshold i tr
    let E := readBalance i.reporters.project i.key
    let D := T - E
    let final := (i.reporters.final i.key T i.burnDivisor i.clocks).project
    nativeThreshold i tr = T ∧ tr.final.balanceOf i.call.caller + D = tr.before.balanceOf i.call.caller ∧
      tr.final.allowance i.call.caller i.route.reporter = tr.before.allowance i.call.caller i.route.reporter - D ∧
      final.claims = i.reporters.project.claims ∧
      readBalance final i.key = max E T - T / i.burnDivisor ∧
      ∀ k, k ≠ i.key → readBalance final k = readBalance i.reporters.project k := by
  obtain ⟨_, _, _, _, threshold, native, _, _, _, _, _, _, _, _, _, _, debit, _, _, _, allowance,
          _, _, _, _, claims, balance, _, frame⟩ := successful c
  dsimp only
  rw [threshold]
  exact ⟨native, debit, allowance, claims, balance, fun k other => (frame k other).2⟩

end Inv49.GenesisFunding
