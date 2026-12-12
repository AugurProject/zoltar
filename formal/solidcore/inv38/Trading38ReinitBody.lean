import Trading38ReinitProtected
import Inv32FloorFastPath
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
namespace Trading38.Reinit
def start (r : Runtime) (yes no minimum recipient deadline : Nat) :=
  r.withFrame (frame yes no minimum recipient deadline)

theorem programRejected (n : Nat) (c : Context) (r : Runtime) (rest : List SolidCore.Solidity.Source.Stmt)
    (yes no minimum recipient deadline issued : Nat)
    (yf : yes<R) (nf : no<R) (mf : minimum<R) (df : deadline<R)
    (positive : 0<issued) (fit : issued<R) (atSlot : r.state.loadSlot 2=issued)
    (fields : c.storageFields=pairModel.core.context.storageFields) (layout : FlagLayout c) :
    ∃ q e,SolidCore.Solidity.Source.Stmt.eval (n+15) pairModel.core.table c (start r yes no minimum recipient deadline) (program rest)=pure (.reverted q e) := by
  let t := pairModel.core.table
  let entry := start r yes no minimum recipient deadline
  let outer := entry.pushScope
  have yesClean := cleanParamExec (n+13) t c outer "yesAmount" yes yf rfl
    (by dsimp [outer,entry,start,frame];write_param)
  have noClean := cleanParamExec (n+13) t c outer "noAmount" no nf rfl
    (by dsimp [outer,entry,start,frame];write_param)
  have minimumClean := cleanParamExec (n+13) t c outer "minLiquidity" minimum mf rfl
    (by dsimp [outer,entry,start,frame];write_param)
  have deadlineClean := cleanParamExec (n+13) t c outer "deadline" deadline df rfl
    (by dsimp [outer,entry,start,frame];write_param)
  have skip : SolidCore.Solidity.Source.Stmt.eval (n+14) t c outer .skip=pure (.normal outer) := by rw [SolidCore.Solidity.Source.Stmt.eval]
  obtain ⟨q,e,fail⟩ := mainRejected n c outer rest issued deadline positive fit atSlot df rfl fields layout
  exact ⟨q.popScope,e,Inv32Revert.blockRevert _ t c entry q _ _
    ((seqStep _ _ _ _ _ _ _ yesClean).trans ((seqStep _ _ _ _ _ _ _ noClean).trans
      ((seqStep _ _ _ _ _ _ _ minimumClean).trans ((seqStep _ _ _ _ _ _ _ skip).trans
        ((seqStep _ _ _ _ _ _ _ deadlineClean).trans ((seqStep _ _ _ _ _ _ _ skip).trans
          (Inv32Revert.stop _ _ _ _ _ _ [] e fail)))))))⟩
end Trading38.Reinit
