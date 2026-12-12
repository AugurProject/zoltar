import Inv08StorageRefReads
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.RefResolution
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

theorem member (c : Context) (r : Runtime) (name : String) (base : Nat)
    (layout : StorageLayout) (i : Nat) (fit : i<R)
    (pointer : r.lookupLocal? name=some (.storageSlotRef base layout)) (fuel : Nat) (enough : 2≤fuel) :
    Expr.resolveLValueFuel fuel c r (.index (.var name) (.word i))=
      pure (.storageSlotPath base layout [.word i],r) := by
  have lookup : r.lookupStorageBase? name=some (.slot base layout) := by
    simp [Runtime.lookupStorageBase?,pointer]
  obtain ⟨n,rfl⟩ := Nat.exists_eq_add_of_le enough
  rw [Nat.add_comm]
  rw [Expr.resolveLValueFuel,Expr.resolveLValueFuel,lookup]
  simp only [pb]
  rw [Expr.evalFuel,show normWord i=i from Nat.mod_eq_of_lt fit]
  rfl

end Inv08.RefResolution
