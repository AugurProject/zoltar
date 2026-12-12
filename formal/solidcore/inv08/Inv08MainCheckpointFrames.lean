import Inv08MainCheckpointCast
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainCheckpoint

def frame (amount : Nat) : Frame := [("ethAmount",.word amount)]
def entry (r : Runtime) (amount : Nat) := r.withFrame (frame amount)
def root (r : Runtime) (amount : Nat) := (entry r amount).pushScope.pushScope.pushScope
def branchRoot (r : Runtime) (amount : Nat) := (root r amount).pushScope
def advanceRoot (r : Runtime) := (branchRoot r 0).pushScope

theorem branchRootPop (r : Runtime) (amount : Nat) : (branchRoot r amount).popScope=root r amount := by
  simp only [branchRoot,Runtime.pushScope,Runtime.popScope,List.drop_succ_cons,List.drop_zero]

def clockWord (c : Context) := EnvWord.blockTimestamp.eval c

theorem clockWordFits (c : Context) : clockWord c<R := Nat.mod_lt _ (by decide)
theorem throughFits (state : State) : MainPreview.throughAt state<2^48 := by
  change Shared.norm (Shared.norm (state.loadSlot 0)/2^0%2^48)<2^48
  have bound := Nat.mod_lt (Shared.norm (state.loadSlot 0)/2^0) (by decide : 0<2^48)
  rwa [show Shared.norm (Shared.norm (state.loadSlot 0)/2^0%2^48)=
    Shared.norm (state.loadSlot 0)/2^0%2^48 from Nat.mod_eq_of_lt (lt_trans bound (by decide))]
theorem throughWordFits (state : State) : MainPreview.throughAt state<R :=
  lt_trans (throughFits state) (by decide)

theorem clockRead (c : Context) (r : Runtime) : Inv40.Reads c r (.env .blockTimestamp) (clockWord c) := by
  intro fuel enough
  cases fuel with
  | zero => change 1≤0 at enough;omega
  | succ n => simp [Expr.evalFuel,clockWord]

/-- The clock comparison itself preserves state and memory. -/
theorem compareClock (c : Context) (r : Runtime)
    (fields : c.storageFields=model.core.context.storageFields) :
    advanced.value.eval c r=pure (.word (if MainPreview.throughAt r.state<clockWord c then 1 else 0),r) := by
  have W := ReleaseQuote.readClean (clockRead c r) (clockWordFits c)
  have T := MainPreview.throughRead c r fields
  have C := ReleaseQuote.readClean T (throughWordFits r.state)
  exact ReleaseQuote.binary W C .gt (by intro h;cases h) (by intro h;cases h)
    (Inv32WideGuards.gtWord _ _ (clockWordFits c) (throughWordFits r.state)) _ (Nat.le_succ _)

end Inv08.MainCheckpoint
