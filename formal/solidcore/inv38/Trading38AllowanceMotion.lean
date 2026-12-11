import Trading38SpendBooks
import Trading38DelegateSuccess
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
/-- LP movements frame each admitted allowance key, including self-transfers. -/
theorem motionAllowanceBooks (P : Nat → Nat → Prop) (s : State) (a : Allowances) (src dst value : Nat)
    (sn : src≠0) (dn : dst≠0) (before : AllowanceBooks P s a)
    (apartSrc : ∀ o sp,P o sp → Shared.norm (balanceSlot src)≠Shared.norm (slot o sp))
    (apartDst : ∀ o sp,P o sp → Shared.norm (balanceSlot dst)≠Shared.norm (slot o sp)) :
    AllowanceBooks P (afterTo (afterFrom s src value) dst value) a := by
  intro owner spender seen
  simp only [afterTo,afterFrom,sn,dn,ite_false]
  rw [loadUnchanged _ _ _ _ (apartDst owner spender seen),loadUnchanged _ _ _ _ (apartSrc owner spender seen)]
  exact before owner spender seen
end Trading38.Allowance
