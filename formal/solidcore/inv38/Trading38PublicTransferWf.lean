import Trading38PublicTransferFramed
import Trading38TransferSuccess
import Trading38PermitExecutionWf
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Auth
open Inv39
theorem afterFromWf (s : State) (src value : Nat) (before : StorageMap.WF s.storage) : StorageMap.WF (afterFrom s src value).storage := by
  unfold afterFrom
  split <;> exact wfStore _ _ _ before

theorem afterToWf (s : State) (dst value : Nat) (before : StorageMap.WF s.storage) : StorageMap.WF (afterTo s dst value).storage := by
  unfold afterTo
  split <;> exact wfStore _ _ _ before
end Trading38.Auth
namespace Trading38.Transfer
open Inv39
theorem actualTransferWf (s post : State) (A : Nat → Prop) (b : Balances) (src dst value self : Nat) (out : List Source.Value)
    (xw : src<2^160) (yw : dst<2^160) (vf : value<R) (X : A src) (Y : A dst)
    (sep : Separation A) (book : Books A s b) (fit : total b<R) (before : Auth.TwinWf s)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transfer") (callContext src self) s [.word dst,.word value]=some (.returned post out)) : Auth.TwinWf post := by
  obtain ⟨sn,dn,enough,_⟩ := actualPublicTransfer s post A b src dst value self out xw yw vf X Y sep book fit run
  obtain ⟨found,called,_,stored,tran⟩ := publicTransferFramed s A b src dst value self xw yw sn dn X Y sep book enough fit
  rw [run] at called
  cases called
  constructor
  · rw [stored]
    exact Auth.afterToWf _ _ _ (Auth.afterFromWf _ _ _ before.1)
  · rw [tran]
    exact before.2
end Trading38.Transfer
