import Trading38ContextTransferSuccess
import Trading38PublicTransferWf
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Transfer
open Inv39
theorem actualTransferWfAt (c : Context) (ctx : PublicContext c) (s post : State) (A : Nat → Prop) (b : Balances) (dst value : Nat) (out : List Source.Value)
    (xw : c.sender<2^160) (yw : dst<2^160) (vf : value<R) (X : A c.sender) (Y : A dst)
    (sep : Separation A) (book : Books A s b) (fit : total b<R) (before : Auth.TwinWf s)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transfer") c s [.word dst,.word value]=some (.returned post out)) : Auth.TwinWf post := by
  obtain ⟨sn,dn,enough,_⟩ := actualPublicTransferAt c ctx s post A b dst value out xw yw vf X Y sep book fit run
  obtain ⟨found,called,_,stored,tran⟩ := publicTransferFramedAt c ctx s A b dst value xw yw sn dn X Y sep book enough fit
  rw [run] at called
  cases called
  constructor
  · rw [stored]
    exact Auth.afterToWf _ _ _ (Auth.afterFromWf _ _ _ before.1)
  · rw [tran]
    exact before.2
end Trading38.Transfer
