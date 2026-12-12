import Trading38ContextApproveWf
import Trading38AllowanceBooks
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
theorem publicApprovalBooksAt (c : Context) (ctx : PublicContext c) (s post : State) (A : Nat → Prop) (P : Nat → Nat → Prop) (b : Balances)
    (a : Allowances) (spender value : Nat) (out : List Source.Value)
    (ow : c.sender<2^160) (sw : spender<2^160) (vf : value<R)
    (sep : AllowanceSeparation P) (seen : P c.sender spender) (before : AllowanceBooks P s a) (lp : Books A s b)
    (apartBalances : ∀ x,A x → Shared.norm (slot c.sender spender)≠Shared.norm (balanceSlot x))
    (apartCounter : Shared.norm (slot c.sender spender)≠Shared.norm 2)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "approve") c s [.word spender,.word value]=some (.returned post out)) :
    AllowanceBooks P post (Trading38.approve a c.sender spender value) ∧ Books A post b := by
  have stored := (actualApprovalFramedAt c ctx s post spender value out ow sw vf run).1
  exact ⟨AllowanceBooks.ofStorageEq stored (replacedBooks P s a c.sender spender value sep seen before vf),
    Books.ofStorageEq stored (lp.outside (slot c.sender spender) value apartBalances apartCounter)⟩

end Trading38.Allowance
