import GrossExecution

namespace Inv11.GrossExecution.Examples

open SolidCore.Solidity.Source Inv32Division

set_option maxRecDepth 32768
set_option maxHeartbeats 0

inductive Observation where
  | written (chosen cash : Nat)
  | missingCommitment
  | overflow
  | unexpected
  deriving DecidableEq

private def observe (cash prior increment frozen : Nat) : Observation := Id.run do
  let source := 1
  let child := 2
  let initial := State.empty
  let initial := initial.storeSlot (fieldSlot (forkBase source) 2) cash
  let initial := initial.storeSlot (fieldSlot (forkBase source) 1) frozen
  let initial := initial.storeSlot (fieldSlot (branchBase child) 3) prior
  let initial := initial.storeSlot (fieldSlot (branchBase child) 4) 42
  let some choose := coordinator.core.findFunctionByName? "choose" | return .unexpected
  match choose.call? 256 table coordinator.core.context initial
      [.word source, .word child, .word increment] with
  | some (.returned final []) =>
    return .written (final.loadSlot (fieldSlot (branchBase child) 3))
      (final.loadSlot (fieldSlot (branchBase child) 4))
  | some (.reverted _ (.error "Fork commitment missing")) => return .missingCommitment
  | some (.reverted _ (.panic 0x11)) => return .overflow
  | _ => return .unexpected

theorem narrow : observe 18 2 3 7 = .written 5 12 := by native_decide

-- At (R-1) * 2 the high limb is 1. Denominator 2 allows the wide
-- product, while equality with the high limb must reject.
theorem wide : observe (R-1) 1 1 2 = .written 2 (R-1) := by native_decide
theorem highEqualsDenominator : observe (R-1) 1 1 1 = .overflow := by native_decide

theorem zeroDenominator : observe 18 2 3 0 = .missingCommitment := by native_decide
theorem zeroDenominatorWide : observe (R-1) 1 1 0 = .missingCommitment := by native_decide

theorem checkedAggregateOverflow : observe 1 (R-1) 1 1 = .overflow := by native_decide

#print axioms narrow
#print axioms wide
#print axioms highEqualsDenominator
#print axioms zeroDenominator
#print axioms zeroDenominatorWide
#print axioms checkedAggregateOverflow

end Inv11.GrossExecution.Examples
