import Rep039ApprovalFrame
import Rep039StorageWords
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.Allowance
open Inv39

theorem approvalWf (s post : State) (sender self spender amount : Nat) (out : List Source.Value)
    (ow : sender<2^160) (sw : spender<2^160) (fit : amount<R) (wf : StorageMap.WF s.storage)
    (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "approve")
      (Rep039.Burn.callContext sender self) s [.word spender,.word amount]=some (.returned post out)) :
    StorageMap.WF post.storage ∧ ∀ key,post.loadSlot key<R := by
  obtain ⟨_,stored⟩ := actualApproval s post sender self spender amount out ow sw fit actual
  have after := Rep039.StorageWords.wfStore s (slot sender spender) amount wf
  have ready : StorageMap.WF post.storage := by
    rw [stored]
    exact after
  exact ⟨ready,Rep039.StorageWords.readBound post ready⟩
end Rep039.Allowance
