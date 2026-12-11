import Trading38PublicHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
/-- Actual successful histories preserve the physical minimum lock and positive LP supply. -/
theorem PublicHistory.physicalLocked {A : Nat → Prop} {P : Nat → Nat → Prop} {self : Nat}
    {initial post : State} {start final : Balances} {initialAuth finalAuth : Allowances}
    (history : PublicHistory A P self initial start initialAuth post final finalAuth)
    (recipient scale : Nat) (enough : minimum<scale) (scaleFit : scale<wordLimit)
    (lpSep : Separation A) (allowSep : AllowanceSeparation P)
    (apart : ∀ owner spender,P owner spender → Separate A owner spender)
    (before : Books A initial start) (readback : AllowanceBooks P initial initialAuth)
    (calls : Calls recipient scale start initialAuth) (lockSeen : A lock) :
    minimum≤post.loadSlot (balanceSlot lock) ∧ minimum≤post.loadSlot 2 ∧
      post.loadSlot 2<wordLimit ∧ post.loadSlot 2≠0 := by
  obtain ⟨lp,_,finalCalls⟩ := history.preserves recipient scale enough scaleFit lpSep allowSep apart before readback calls
  simpa only [lp.balances lock lockSeen,lp.issued] using permanentlyLocked recipient scale enough scaleFit final finalAuth finalCalls
end Trading38.Allowance
