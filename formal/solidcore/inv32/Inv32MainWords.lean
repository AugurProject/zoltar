import Inv32QuoteInShape
/-! Word arithmetic of the formulas in main's quote bodies under either checking mode, in the
non-overflowing cases the bodies reach. -/
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Scalar Inv32Product Inv32QuoteExpr
  Inv32NewtonBody Inv32WideWords
namespace Inv32MainWords

private theorem normId {n : Nat} (hn : n < R) : Shared.norm n = n := Nat.mod_eq_of_lt hn
private theorem evm (n : Nat) (hn : n < R) : (Shared.toEvmWord n).val.val = n := by
  change (n%R)%R = n
  simp [Nat.mod_eq_of_lt hn]

theorem addC (c : Bool) (a b : Nat) (ha : a<R) (hb : b<R) (small : a+b<R) :
    BinaryOp.apply c .add (.word a) (.word b) = .ok (.word (a+b)) := by
  have word : Shared.addWord a b = a+b := by
    change ((((Shared.toEvmWord a).val.val + (Shared.toEvmWord b).val.val) % R) % R) = _
    rw [evm a ha,evm b hb]; simp [Nat.mod_eq_of_lt small]
  have no : ¬ (wordModulus ≤ a+b) := Nat.not_le_of_gt small
  simp [BinaryOp.apply,Value.forceAbiLazy,BinaryOp.preservesFixedBytesWidth,BinaryOp.applyWord,checkedAdd,
    normId ha,normId hb,no,word,Bind.bind,Except.bind]

theorem mulC (c : Bool) (a b : Nat) (ha : a<R) (hb : b<R) (small : a*b<R) :
    BinaryOp.apply c .mul (.word a) (.word b) = .ok (.word (a*b)) := by
  have word : Shared.mulWord a b = a*b := by
    change ((((Shared.toEvmWord a).val.val * (Shared.toEvmWord b).val.val) % R) % R) = _
    rw [evm a ha,evm b hb]; simp [Nat.mod_eq_of_lt small]
  have no : ¬ (wordModulus ≤ a*b) := Nat.not_le_of_gt small
  simp [BinaryOp.apply,Value.forceAbiLazy,BinaryOp.preservesFixedBytesWidth,BinaryOp.applyWord,checkedMul,
    normId ha,normId hb,no,word,Bind.bind,Except.bind]

theorem leC (c : Bool) (a b : Nat) (ha : a<R) (hb : b<R) :
    BinaryOp.apply c .le (.word a) (.word b) = .ok (.word (if a≤b then 1 else 0)) := by
  have same : BinaryOp.apply c .le (.word a) (.word b) = BinaryOp.apply false .le (.word a) (.word b) := by
    cases c <;> unfold BinaryOp.apply <;> rfl
  rw [same]; exact Inv32WideGuards.leWord _ _ ha hb

theorem addVal (c : Bool) (env : Env) (x y : Formula) (a b : Nat) (ha : a<R) (hb : b<R) (small : a+b<R)
    (X : x.run c env = some a) (Y : y.run c env = some b) : (twice (addF x y)).run c env = some (a+b) := by
  apply Inv32ProductValues.cleanup _ _ _ _ small; apply Inv32ProductValues.cleanup _ _ _ _ small
  simp [addF,binary,X,Y,addC _ _ _ ha hb small,projectWord]

theorem mulVal (c : Bool) (env : Env) (x y : Formula) (a b : Nat) (ha : a<R) (hb : b<R) (small : a*b<R)
    (X : x.run c env = some a) (Y : y.run c env = some b) : (twice (mulF x y)).run c env = some (a*b) := by
  apply Inv32ProductValues.cleanup _ _ _ _ small; apply Inv32ProductValues.cleanup _ _ _ _ small
  simp [mulF,binary,X,Y,mulC _ _ _ ha hb small,projectWord]

theorem divVal (c : Bool) (env : Env) (x y : Formula) (a b : Nat) (ha : a<R) (hb : b<R) (pos : 0<b)
    (X : x.run c env = some a) (Y : y.run c env = some b) :
    (twice (Inv32FloorNarrow.divF x y)).run c env = some (a/b) := by
  have bound := lt_of_le_of_lt (Nat.div_le_self a b) ha
  apply Inv32ProductValues.cleanup _ _ _ _ bound; apply Inv32ProductValues.cleanup _ _ _ _ bound
  simp [Inv32FloorNarrow.divF,binary,X,Y,Inv32FloorNarrow.divide _ _ _ ha hb pos,projectWord]

theorem leVal (c : Bool) (env : Env) (x y : Formula) (a b : Nat) (ha : a<R) (hb : b<R)
    (X : x.run c env = some a) (Y : y.run c env = some b) :
    (Inv32WideGuards.leF x y).run c env = some (boolWord (decide (a ≤ b))) := by
  simp [Inv32WideGuards.leF,binary,X,Y,leC _ _ _ ha hb,projectWord,boolWord]

theorem wordVal (c : Bool) (env : Env) (s : String) (v : Nat) (hv : v<R) (S : env s = some v) :
    (w s).run c env = some v := Inv32ProductValues.cleanup (localWord s) c env _ hv S

theorem literalVal (c : Bool) (env : Env) (v : Nat) (hv : v<R) : (literal v).run c env = some v := by
  simp [literal,normWord,normId hv]

end Inv32MainWords
