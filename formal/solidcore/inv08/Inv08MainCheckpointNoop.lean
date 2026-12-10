import Inv08MainCheckpointFrames
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainCheckpoint

/-- The no-advance branch preserves its runtime, including for an older wall clock. -/
theorem noAdvanceBranch (n : Nat) (c : Context) (r : Runtime)
    (fields : c.storageFields=model.core.context.storageFields)
    (past : clockWord c≤MainPreview.throughAt r.state) :
    Stmt.eval (n+2) model.core.table c r branch.value=pure (.normal r) := by
  have comparison := compareClock c r fields
  rw [ite_eq_right (Nat.not_lt.mpr past)] at comparison
  have selected := Inv32Blocks.branch (n+1) model.core.table c r advanced.value advanceBody.value .skip false comparison
  simp only [Bool.false_eq_true,ite_false] at selected
  exact selected.trans (by rw [Stmt.eval])

end Inv08.MainCheckpoint
