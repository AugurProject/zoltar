import Inv08MainCloneLedgerShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainCloneLedger
open MainClone

set_option maxHeartbeats 1200000 in
theorem boundBlock (n : Nat) (c : Context) (r : Runtime) (size : (bytes c r).length=77) :
    Stmt.eval (n+51) model.core.table c (named r 0) (block boundSteps).value=
      pure (.normal (named (post c r) (MainCloneAddress.address c r))) := by
  let t := model.core.table
  let v := MainCloneAddress.address c r
  let pre := result r 0 0
  let quoted := result (post c r) 0 v
  let finish := result (post c r) v v
  have A := Inv32Hoist.declEval (n+49) t c (named r 0).pushScope a0 .uint256 (.word 0) 0
    (literal _ _ _ (by decide) _ (Nat.le_succ _)) rfl
  have B := Inv32Hoist.declEval (n+49) t c (arg0 r 0) a1 .uint256 (.word 1) 1
    (literal _ _ _ (by decide) _ (Nat.le_succ _)) rfl
  have Z := zeroAddress (n+49) c (args r 0) br
  have C := MainCloneAddress.call n c pre a0 a1 [br] rfl rfl size
  have store : internalCallAssign (post c pre) [br] [.word (MainCloneAddress.address c pre)]=pure (.normal quoted) := by
    dsimp [pre,quoted,v,MainCloneAddress.address,MainCloneAddress.value]
    clone_ledger_write
    rfl
  have cap := Inv32Internal.capture _ _ _ _ _ [br] _ (C.trans store)
  have P := Inv32Temps.copy (n+49) t c quoted finish tmp br 0 v rfl rfl
    (by dsimp [quoted,finish];clone_ledger_write)
  exact Inv32Hoist.block _ _ _ _ finish _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ B).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ cap).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] P).trans
    (by rw [Stmt.evalList]))))))

set_option maxHeartbeats 1200000 in
theorem execute (n : Nat) (c : Context) (r : Runtime) (size : (bytes c r).length=77) :
    Stmt.eval (n+53) model.core.table c (entry r) body.value=
      pure (.returned (entry (post c r)) [.word (MainCloneAddress.address c r)]) := by
  let t := model.core.table
  let v := MainCloneAddress.address c r
  let finish := named (post c r) v
  let src := entry r
  have Z := zeroAddress (n+50) c (root r) tmp
  have B := boundBlock n c r size
  have read : Expr.evalReturnValue c finish (.var tmp)=pure (.word v,finish) := by
    simp only [Expr.evalReturnValue,Runtime.lookupMemoryRef?,show finish.lookupLocal? tmp=some (.word v) from rfl]
    exact Inv32Guards.readWord _ _ _ _ _ rfl
  have ret := Inv32CompareValues.retOne (n+50) t c finish (.var tmp) v read
  have inside := Inv32FloorFastPath.blockReturned (n+51) t c src.pushScope finish _ _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ B).trans
    (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ ret)))
  have S : Stmt.eval (n+52) t c src.pushScope .skip=pure (.normal src.pushScope) := by rw [Stmt.eval]
  exact Inv32FloorFastPath.blockReturned _ _ _ _ finish.popScope _ _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ inside))

#print axioms execute
end Inv08.MainCloneLedger
