import Trading38ExactPublicTransfer
import Trading38TransferSuccess
import Trading38AllowanceMotion
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Transfer
open Inv39
/-- A successful public transfer moves LP balances and frames every admitted allowance. -/
theorem publicTransferBooks (s post : State) (A : Nat → Prop) (P : Nat → Nat → Prop)
    (b : Balances) (a : Allowances) (src dst value self : Nat) (out : List Source.Value)
    (srcFit : src<2^160) (dstFit : dst<2^160) (valueFit : value<R) (X : A src) (Y : A dst)
    (sep : Separation A) (before : Books A s b) (readback : Allowance.AllowanceBooks P s a) (fit : total b<R)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transfer") (callContext src self) s [.word dst,.word value]=some (.returned post out)) :
    src≠0 ∧ dst≠0 ∧ value≤balance src b ∧ Books A post (move src dst value b) ∧ Allowance.AllowanceBooks P post a := by
  obtain ⟨sn,dn,enough,books⟩ := actualPublicTransfer s post A b src dst value self out srcFit dstFit valueFit X Y sep before fit run
  obtain ⟨q,called,_,stored⟩ := exactPublicTransfer s A b src dst value self srcFit dstFit sn dn X Y sep before enough fit
  rw [run] at called
  cases called
  have moved := Allowance.motionAllowanceBooks P s a src dst value sn dn readback
    (fun o sp seen=>(apart o sp seen).balances src X |>.symm)
    (fun o sp seen=>(apart o sp seen).balances dst Y |>.symm)
  exact ⟨sn,dn,enough,books,Allowance.AllowanceBooks.ofStorageEq stored moved⟩
end Trading38.Transfer
