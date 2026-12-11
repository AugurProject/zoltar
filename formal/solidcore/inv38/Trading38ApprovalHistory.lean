import Trading38AllowanceBooks
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
/-- Actual successful public approval calls. Readback and LP preservation are conclusions. -/
inductive PublicApprovals (P : Nat → Nat → Prop) (self : Nat) : State → Allowances → State → Allowances → Prop where
  | refl (s : State) (a : Allowances) : PublicApprovals P self s a s a
  | approve {initial s post : State} {start a : Allowances}
      (history : PublicApprovals P self initial start s a) (owner spender value : Nat) (out : List Source.Value)
      (ownerFit : owner<2^160) (spenderFit : spender<2^160) (valueFit : value<R)
      (ordinary : owner≠lock) (seen : P owner spender)
      (called : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "approve") (Transfer.callContext owner self) s [.word spender,.word value]=some (.returned post out)) :
      PublicApprovals P self initial start post (Trading38.approve a owner spender value)

theorem PublicApprovals.preserves {P : Nat → Nat → Prop} {self : Nat} {initial post : State} {start final : Allowances}
    (history : PublicApprovals P self initial start post final) (A : Nat → Prop) (b : Balances)
    (sep : AllowanceSeparation P)
    (apartBalances : ∀ owner spender,P owner spender → ∀ x,A x → Shared.norm (slot owner spender)≠Shared.norm (balanceSlot x))
    (apartCounter : ∀ owner spender,P owner spender → Shared.norm (slot owner spender)≠Shared.norm 2)
    (allowances : AllowanceBooks P initial start) (lp : Books A initial b) (auth : AuthorizationHistory start) :
    AllowanceBooks P post final ∧ Books A post b ∧ AuthorizationHistory final := by
  induction history with
  | refl => exact ⟨allowances,lp,auth⟩
  | approve history owner spender value out ownerFit spenderFit valueFit ordinary seen called ih =>
    obtain ⟨readback,books,previous⟩ := ih allowances auth
    have written := publicApprovalBooks _ _ A P b _ owner self spender value out ownerFit spenderFit valueFit sep seen readback books
      (apartBalances owner spender seen) (apartCounter owner spender seen) called
    exact ⟨written.1,written.2,.approve previous owner spender value ordinary valueFit⟩
end Trading38.Allowance
