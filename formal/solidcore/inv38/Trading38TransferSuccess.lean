import Trading38TransferRejected
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Transfer
open Inv39
/-- Actual successful public transfers derive their balance and endpoint guards. -/
theorem actualPublicTransfer (s post : State) (A : Nat → Prop) (b : Balances) (src dst value self : Nat) (out : List Source.Value)
    (srcFit : src<2^160) (dstFit : dst<2^160) (valueFit : value<R) (srcSeen : A src) (dstSeen : A dst)
    (sep : Separation A) (before : Books A s b) (fit : total b<R)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transfer") (callContext src self) s [.word dst,.word value]=some (.returned post out)) :
    src≠0 ∧ dst≠0 ∧ value≤balance src b ∧ Books A post (move src dst value b) := by
  have succeeds : ∀ err,¬Rejection s src dst value err := by
    intro err bad
    have denied := transferRejected s src dst value self srcFit dstFit valueFit err bad
    rw [run] at denied
    cases denied
  have srcNonzero : src≠0 := by
    intro zero
    exact succeeds _ (.zero (.inl zero))
  have dstNonzero : dst≠0 := by
    intro zero
    exact succeeds _ (.zero (.inr ⟨rfl,zero⟩))
  have enough : value≤balance src b := by
    by_contra! less
    exact succeeds _ (.low srcNonzero dstNonzero (by simpa only [before.balances src srcSeen] using less))
  obtain ⟨found,called,books⟩ := publicTransfer s A b src dst value self srcFit dstFit srcNonzero dstNonzero srcSeen dstSeen sep before enough fit
  rw [run] at called
  cases called
  exact ⟨srcNonzero,dstNonzero,enough,books⟩
end Trading38.Transfer
