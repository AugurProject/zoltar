import Uni02Storage
import Uni04Leaf
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
namespace Uni02

def forkFrame (uid question maximum : Nat) :=
  [("universeId",Value.word uid),("questionId",.word question),("maximumThresholdAttoRep",.word maximum)]
def forkEntry (r : Runtime) (uid question maximum : Nat) := r.withFrame (forkFrame uid question maximum)
def forkProgram (rest : List Source.Stmt) : Source.Stmt := .block [
  (Inv03.Bodies.assign "universeId" (Uni04.u248 "universeId")).value,
  (Inv03.Bodies.param "questionId").value,
  (Inv03.Bodies.param "maximumThresholdAttoRep").value,
  .block (universeAlias.value::forkGuard.value::tokenGuard.value::rest)]

macro "fork_lookup" : tactic => `(tactic|
  simp [forkEntry,forkFrame,Runtime.withFrame,Runtime.pushScope,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?])
macro "fork_write" : tactic => `(tactic|
  simp [forkEntry,forkFrame,Runtime.withFrame,Runtime.pushScope,Runtime.assignLocal?,Runtime.lookupLocal?,
    LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

/-- The current complete fork body rejects a positive representable physical fork time
    before registration checks or foreign question calls, regardless of its suffix. -/
theorem forkProgramRejected (n : Nat) (c : Context) (r : Runtime) (rest : List Source.Stmt)
    (uid question maximum time : Nat) (uidFit : uid<2^248) (questionFit : question<R) (maximumFit : maximum<R)
    (positive : 0<time) (timeFit : time<R)
    (fields : c.storageFields=Uni04.model.core.context.storageFields)
    (read : wordBitRange 0 256 (r.state.loadSlot (universeSlot uid))=time) :
    ∃ q,Source.Stmt.eval (n+5) Uni04.model.core.table c (forkEntry r uid question maximum) (forkProgram rest)=
      pure (.reverted q (.error "Universe already forked")) := by
  let t := Uni04.model.core.table
  let start := forkEntry r uid question maximum
  let outer := start.pushScope
  let inner := outer.pushScope
  let ready := inner.declareLocal "universe" (universeRef uid)
  have aliased := aliasUniverse (n+2) t c inner uid (lt_trans uidFit (by decide)) fields (by dsimp only [inner,outer,start];fork_lookup)
  have readyLook : ready.lookupLocal? "universe"=some (universeRef uid) := by rfl
  have observed : wordBitRange 0 256 (ready.state.loadSlot (universeSlot uid))=time := read
  have failed := forkGuardRejects (n+2) t c ready time positive timeFit (forkTimeExpr c ready uid time readyLook observed)
  have inside := Inv32Revert.blockRevert (n+3) t c outer ready _ (.error "Universe already forked")
    ((seqStep _ _ _ _ _ _ _ aliased).trans
      (Inv32Revert.stop _ _ _ _ _ _ (tokenGuard.value::rest) _ failed))
  have first := Inv32Assign.scalarCast (n+3) t c outer outer "universeId" uid uid .uintCleanup 248
    (.var "universeId") (by dsimp only [inner,outer,start];fork_lookup) (Uni04.read248 c outer "universeId" uid uidFit (by dsimp only [inner,outer,start];fork_lookup))
    (by dsimp only [inner,outer,start];fork_write)
  have second := cleanParamExec (n+3) t c outer "questionId" question questionFit (by dsimp only [inner,outer,start];fork_lookup) (by dsimp only [inner,outer,start];fork_write)
  have third := cleanParamExec (n+3) t c outer "maximumThresholdAttoRep" maximum maximumFit (by dsimp only [inner,outer,start];fork_lookup) (by dsimp only [inner,outer,start];fork_write)
  refine ⟨ready.popScope.popScope,?_⟩
  exact Inv32Revert.blockRevert (n+4) t c start ready.popScope _ _
    ((seqStep _ _ _ _ _ _ _ first).trans ((seqStep _ _ _ _ _ _ _ second).trans
      ((seqStep _ _ _ _ _ _ _ third).trans (Inv32Revert.stop _ _ _ _ _ _ [] _ inside))))
end Uni02
