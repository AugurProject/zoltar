import Inv40Evaluation
import Inv32Guards
import Std.Data.HashMap.Lemmas
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08
theorem localReads (c : Context) (r : Runtime) (name : String) (a : Nat)
    (found : r.lookupLocal? name = some (.word a)) : Inv40.Reads c r (.var name) a := by
  intro fuel enough
  cases fuel with
  | zero => simp [Expr.orderFuel] at enough
  | succ n => exact Inv32Guards.readWord _ _ _ _ _ found

theorem slotAfter (s : State) (slot value query : Nat) :
    (s.storeSlot slot value).loadSlot query =
      if Shared.norm slot = Shared.norm query then Shared.norm value else s.loadSlot query := by
  unfold State.storeSlot State.loadSlot StorageMap.lookup? StorageMap.insertLoop
  change (match (s.storage.insert (Shared.norm slot) (Shared.norm value))[Shared.norm query]? with
    | some v => v | none => 0) = _
  rw [Std.HashMap.getElem?_insert]
  by_cases h : Shared.norm slot = Shared.norm query <;> simp [h]
  cases s.storage[Shared.norm query]? <;> rfl
end Inv08
