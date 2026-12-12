import Inv08MainInitializeFrames
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainInitialize

set_option maxHeartbeats 1200000 in
theorem castBlock (n : Nat) (c : Context) (r : Runtime) (fit : clockWord c<2^48) :
    Stmt.eval (n+6) model.core.table c (hoisted r 0) MainCheckpoint.castSetup.value=
      pure (.normal (hoisted r (clockWord c))) := by
  let t := model.core.table
  let tm := clockWord c
  let pre := castResult r tm 0 0
  let quoted := castResult r tm 0 tm
  let finish := castResult r tm tm tm
  have A := Inv32Hoist.declEval (n+4) t c (hoisted r 0).pushScope a0 .uint256 _ tm
    (ReleaseQuote.readClean (MainCheckpoint.clockRead c _) (MainCheckpoint.clockWordFits c) _ (Nat.le_succ _)) rfl
  have Z := Inv32FloorStart.zero (n+4) t c (castArg r tm 0) castRet
  have C := MainCheckpoint.castCall n c pre a0 [castRet] tm rfl fit
  have store : internalCallAssign pre [castRet] [.word tm]=pure (.normal quoted) := by
    dsimp only [pre,quoted];initialize_cast_write
  have cap := Inv32Internal.capture _ _ _ _ _ [castRet] _ (C.trans store)
  have P := Inv32Temps.copy (n+4) t c quoted finish hoist castRet 0 tm (by dsimp only [quoted];cases H : r.locals <;> initialize_cast_write) rfl
    (by dsimp only [quoted,finish];cases H : r.locals <;> initialize_cast_write)
  exact Inv32Hoist.block _ _ _ _ finish _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ cap).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] P).trans (by rw [Stmt.evalList])))))

end Inv08.MainInitialize
