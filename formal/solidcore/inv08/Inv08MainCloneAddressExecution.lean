import Inv08MainCloneAddressFrames
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainCloneAddress
open MainClone

set_option maxHeartbeats 1200000 in
theorem wordBlock (n : Nat) (c : Context) (r : Runtime) (size : (bytes c r).length=77) :
    Stmt.eval (n+45) model.core.table c (named r 0) (block wordSteps).value=
      pure (.normal (named (post c r) (value c r))) := by
  let t := model.core.table
  let v := value c r
  let pre := result r 0 0
  let quoted := result (post c r) 0 v
  let finish := result (post c r) v v
  have A := Inv32Temps.temp (n+43) t c (named r 0).pushScope a0 "index" 0 (by decide) rfl
  have B := Inv32Temps.temp (n+43) t c (arg0 r 0) a1 "count" 1 (by decide) rfl
  have Z := Inv32FloorStart.zero (n+43) t c (args r 0) wr
  have C := MainClone.call n c pre a0 a1 [wr] rfl rfl size
  have store : internalCallAssign (post c pre) [wr] [.word (prefixWord (bytes c pre) 32)]=pure (.normal quoted) := by
    dsimp [pre,quoted,v,value]
    clone_address_write
    rfl
  have cap := Inv32Internal.capture _ _ _ _ _ [wr] _ (C.trans store)
  have P := Inv32Temps.copy (n+43) t c quoted finish tmp wr 0 v rfl rfl
    (by dsimp [quoted,finish];clone_address_write)
  exact Inv32Hoist.block _ _ _ _ finish _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ B).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ cap).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] P).trans
    (by rw [Stmt.evalList]))))))

set_option maxHeartbeats 1200000 in
theorem execute (n : Nat) (c : Context) (r : Runtime) (size : (bytes c r).length=77) :
    Stmt.eval (n+48) model.core.table c (entry r) body.value=
      pure (.returned (entry (post c r)) [.word (address c r)]) := by
  let t := model.core.table
  let src := entry r
  let v := value c r
  let finish := returned (post c r) v
  have fit : v<R := prefixWordBound (bytes c r) 32 (by decide)
  have Z := Inv32FloorStart.zero (n+44) t c (root r) tmp
  have W := wordBlock n c r size
  have V := Inv32Temps.temp (n+44) t c (named (post c r) v) view tmp v fit rfl
  have cast := addressRead c finish (.var view) v (localReads c finish view v rfl) fit
  have ret := Inv32CompareValues.retOne (n+44) t c finish (.castOp .uintCast 160 (.var view)) (address c r)
    (cast _ (Nat.le_succ _))
  have inside := Inv32FloorFastPath.blockReturned (n+45) t c src.pushScope.pushScope finish _ _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ W).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ V).trans (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ ret))))
  have middle := Inv32FloorFastPath.blockReturned (n+46) t c src.pushScope finish.popScope _ _
    (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ inside)
  have I := Inv32Assign.scalarCast (n+46) t c src.pushScope src.pushScope "index" 0 0 .uintCleanup 256 _ rfl
    (ReleaseQuote.readClean (localReads c _ "index" 0 rfl) (by decide) _ (Nat.le_succ _))
    (by dsimp [src];clone_address_write)
  have C := Inv32Assign.scalarCast (n+46) t c src.pushScope src.pushScope "count" 1 1 .uintCleanup 256 _ rfl
    (ReleaseQuote.readClean (localReads c _ "count" 1 rfl) (by decide) _ (Nat.le_succ _))
    (by dsimp [src];clone_address_write)
  have S : Stmt.eval (n+47) t c src.pushScope .skip=pure (.normal src.pushScope) := by rw [Stmt.eval]
  exact Inv32FloorFastPath.blockReturned _ _ _ _ finish.popScope.popScope _ _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ I).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ C).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ middle))))

#print axioms execute
end Inv08.MainCloneAddress
