import Trading38ContextTransferRejected
import Trading38ContextTransferFramed
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Transfer
open Inv39
/-- Actual successful public transfers derive their balance and endpoint guards. -/
theorem actualPublicTransferAt (c : Context) (ctx : PublicContext c) (s post : State) (A : Nat → Prop) (b : Balances) (dst value : Nat) (out : List Source.Value)
    (srcFit : c.sender<2^160) (dstFit : dst<2^160) (valueFit : value<R) (srcSeen : A c.sender) (dstSeen : A dst)
    (sep : Separation A) (before : Books A s b) (fit : total b<R)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transfer") c s [.word dst,.word value]=some (.returned post out)) :
    c.sender≠0 ∧ dst≠0 ∧ value≤balance c.sender b ∧ Books A post (move c.sender dst value b) := by
  have succeeds : ∀ err,¬Rejection s c.sender dst value err := by
    intro err bad
    have denied := transferRejectedAt c ctx s dst value srcFit dstFit valueFit err bad
    rw [run] at denied
    cases denied
  have srcNonzero : c.sender≠0 := by
    intro zero
    exact succeeds _ (.zero (.inl zero))
  have dstNonzero : dst≠0 := by
    intro zero
    exact succeeds _ (.zero (.inr ⟨rfl,zero⟩))
  have enough : value≤balance c.sender b := by
    by_contra! less
    exact succeeds _ (.low srcNonzero dstNonzero (by simpa only [before.balances c.sender srcSeen] using less))
  obtain ⟨found,called,books,_,_⟩ := publicTransferFramedAt c ctx s A b dst value srcFit dstFit srcNonzero dstNonzero srcSeen dstSeen sep before enough fit
  rw [run] at called
  cases called
  exact ⟨srcNonzero,dstNonzero,enough,books⟩
end Trading38.Transfer
