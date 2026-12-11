import Trading38ContextTransferSuccess
import Trading38AllowanceMotion
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Transfer
open Inv39
/-- A successful public transfer moves LP balances and frames every admitted allowance. -/
theorem publicTransferBooksAt (c : Context) (ctx : PublicContext c) (s post : State) (A : Nat → Prop) (P : Nat → Nat → Prop)
    (b : Balances) (a : Allowances) (dst value : Nat) (out : List Source.Value)
    (srcFit : c.sender<2^160) (dstFit : dst<2^160) (valueFit : value<R) (X : A c.sender) (Y : A dst)
    (sep : Separation A) (before : Books A s b) (readback : Allowance.AllowanceBooks P s a) (fit : total b<R)
    (apart : ∀ owner spender,P owner spender → Allowance.Separate A owner spender)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transfer") c s [.word dst,.word value]=some (.returned post out)) :
    c.sender≠0 ∧ dst≠0 ∧ value≤balance c.sender b ∧ Books A post (move c.sender dst value b) ∧ Allowance.AllowanceBooks P post a := by
  obtain ⟨sn,dn,enough,books⟩ := actualPublicTransferAt c ctx s post A b dst value out srcFit dstFit valueFit X Y sep before fit run
  obtain ⟨q,called,_,stored,_⟩ := publicTransferFramedAt c ctx s A b dst value srcFit dstFit sn dn X Y sep before enough fit
  rw [run] at called
  cases called
  have moved := Allowance.motionAllowanceBooks P s a c.sender dst value sn dn readback
    (fun o sp seen=>(apart o sp seen).balances c.sender X |>.symm)
    (fun o sp seen=>(apart o sp seen).balances dst Y |>.symm)
  exact ⟨sn,dn,enough,books,Allowance.AllowanceBooks.ofStorageEq stored moved⟩
end Trading38.Transfer
