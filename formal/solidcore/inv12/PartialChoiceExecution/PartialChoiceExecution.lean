import CommittedAllocation
import Observed

namespace Inv12.PartialChoiceExecution

set_option autoImplicit false

open Inv11
open CommittedAllocation
open Observed

private theorem exceeds {c k r n b dust : Nat}
    (scaled : k * n = c * r + dust) (large : k * (b - 1) < c * r) :
    b - 1 < n :=
  Nat.lt_of_mul_lt_mul_left (large.trans_le (scaled.symm ▸ Nat.le_add_right (c * r) dust))

/-- The published committed execution theorem gives a sufficient condition
for the whole neutral basket to exceed the rounding bound. -/
theorem committedPartialExceeds {scope : PendingHistory.Scope} {cut : Cut}
    {clearing : PendingHistory.Clearing scope} {initial last : State scope}
    {prior : List JournalKeys.Occurrence} {entries : List Journal.Entry}
    {recovery : FirstFunding.Recovery}
    (run : CommittedRun cut clearing prior entries initial last recovery)
    (history : RecoveryHistory (cut.trace prior entries recovery) recovery)
    (separate : JournalKeys.check ChildSlots.nativeKey (prior ++ slots cut entries) = true)
    (positive : 0 < cut.reads.coordinatorK)
    (large : cut.reads.coordinatorK * ((sourceState cut entries).children.length - 1) <
      cut.reads.coordinatorCash * FullAllocation.weight last.pieces) :
    (sourceState cut entries).children.length - 1 < history.after.neutral := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, scaled, _, _⟩ :=
    firstRecovery run history separate
  exact exceeds (scaled positive) large

private def positiveBranches : List (Nat × Nat) :=
  (keys.zip branchCommitments).filter (fun row => row.2 > 0)

private def weights : List Nat := positiveBranches.map Prod.snd
private def b : Nat := positiveBranches.length

set_option maxRecDepth 8192 in
set_option maxHeartbeats 24000000 in
private theorem nativeKeys :
    [0, 1, 2].map (fun outcome => ChildSlots.nativeKey ⟨source, outcome⟩) = keys := by
  decide +kernel

/-- Arithmetic on getter values emitted by the successful canonical execution. -/
theorem observedPartialExceeds :
    keys.Nodup ∧
    keys = [0, 1, 2].map (fun outcome => ChildSlots.nativeKey ⟨source, outcome⟩) ∧
    positiveBranches = [(ChildSlots.nativeKey ⟨source, 1⟩, 200000000000000000000)] ∧
    b = 1 ∧
    choiceTime < deadline ∧ deadline ≤ recoveryTime ∧
    fundedBefore = false ∧ neutralBefore = 0 ∧ fundedAfter = true ∧
    0 < residual ∧ residualAfter = residual ∧ commitment = weights.sum + residual ∧
    branchCash = (branchCommitments.map (fun k => cash * k / commitment)) ∧
    assigned = branchCash.sum ∧
    neutral = cash - assigned ∧
    (weights.map (fun k => cash * k % commitment)).sum = 0 ∧
    commitment * neutral = cash * residual ∧
    payout = neutral ∧ b - 1 < neutral := by
  have residualEq : commitment - weights.sum = residual := by decide
  have allocationEq : Inv12.assignedTotal cash commitment weights = assigned := by decide
  have neutralEq : Inv12.neutralCash cash assigned = neutral := by decide
  have noRemainder : (weights.map (fun k => cash * k % commitment)).sum = 0 := by decide
  have scaled := (Inv12.neutral_decomposition cash commitment weights (by decide) (by decide)).2
  change _ = _ + (weights.map (fun k => cash * k % commitment)).sum at scaled
  rw [allocationEq, neutralEq, residualEq, noRemainder, Nat.add_zero] at scaled
  have large : commitment * (b - 1) < cash * residual := by decide
  have strict := exceeds (scaled.trans (Nat.add_zero _).symm) large
  refine ⟨by decide, nativeKeys.symm, ?_, by decide, by decide, by decide, by decide,
    by decide, by decide, by decide, by decide, by decide, by decide, by decide,
    neutralEq.symm, noRemainder, scaled, by decide, strict⟩
  unfold positiveBranches
  rw [← nativeKeys]
  rfl

#print axioms committedPartialExceeds
#print axioms observedPartialExceeds

end Inv12.PartialChoiceExecution
