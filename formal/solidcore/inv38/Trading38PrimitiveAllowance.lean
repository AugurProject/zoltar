import Trading38AllowanceMotion
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39

theorem mintedAllowanceBooks (P : Nat → Nat → Prop) (s : State) (a : Allowances) (dst amount : Nat)
    (nonzero : dst≠0) (before : AllowanceBooks P s a)
    (apartBalance : ∀ o sp,P o sp → Shared.norm (balanceSlot dst)≠Shared.norm (slot o sp))
    (apartCounter : ∀ o sp,P o sp → Shared.norm 2≠Shared.norm (slot o sp)) :
    AllowanceBooks P (afterTo (afterFrom s 0 amount) dst amount) a := by
  intro owner spender seen
  simp only [afterTo,afterFrom,nonzero,ite_false,ite_true]
  rw [loadUnchanged _ _ _ _ (apartBalance owner spender seen),loadUnchanged _ _ _ _ (apartCounter owner spender seen)]
  exact before owner spender seen

theorem burnedAllowanceBooks (P : Nat → Nat → Prop) (s : State) (a : Allowances) (src amount : Nat)
    (nonzero : src≠0) (before : AllowanceBooks P s a)
    (apartBalance : ∀ o sp,P o sp → Shared.norm (balanceSlot src)≠Shared.norm (slot o sp))
    (apartCounter : ∀ o sp,P o sp → Shared.norm 2≠Shared.norm (slot o sp)) :
    AllowanceBooks P (afterTo (afterFrom s src amount) 0 amount) a := by
  intro owner spender seen
  simp only [afterTo,afterFrom,nonzero,ite_false,ite_true]
  rw [loadUnchanged _ _ _ _ (apartCounter owner spender seen),loadUnchanged _ _ _ _ (apartBalance owner spender seen)]
  exact before owner spender seen
end Trading38.Allowance
