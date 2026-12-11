import Trading38ApprovalHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
/-- Actual ordinary public-approval histories preserve physical locked LP and supply,
    and keep every represented lock-owned allowance zero. -/
theorem PublicApprovals.locked {P : Nat → Nat → Prop} {self : Nat} {initial post : State} {start final : Allowances}
    (history : PublicApprovals P self initial start post final) (A : Nat → Prop) (b : Balances)
    (sep : AllowanceSeparation P)
    (apartBalances : ∀ owner spender,P owner spender → ∀ x,A x → Shared.norm (slot owner spender)≠Shared.norm (balanceSlot x))
    (apartCounter : ∀ owner spender,P owner spender → Shared.norm (slot owner spender)≠Shared.norm 2)
    (allowances : AllowanceBooks P initial start) (lp : Books A initial b) (auth : AuthorizationHistory start)
    (lockSeen : A lock) (spender : Nat) (spenderSeen : P lock spender) :
    post.loadSlot (balanceSlot lock)=initial.loadSlot (balanceSlot lock) ∧
      post.loadSlot 2=initial.loadSlot 2 ∧ post.loadSlot (slot lock spender)=0 ∧ AuthorizationHistory final := by
  obtain ⟨readback,books,afterAuth⟩ := history.preserves A b sep apartBalances apartCounter allowances lp auth
  exact ⟨(books.balances lock lockSeen).trans (lp.balances lock lockSeen).symm,
    books.issued.trans lp.issued.symm,representedLockZero P post final readback afterAuth.locked spender spenderSeen,afterAuth⟩
end Trading38.Allowance
