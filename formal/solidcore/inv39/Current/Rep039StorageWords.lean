import Inv39Frame
import SolidCore.Solidity.AdoptionLaws
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.StorageWords

theorem wfStore (s : State) (key value : Nat) (wf : StorageMap.WF s.storage) : StorageMap.WF (s.storeSlot key value).storage := by
  rintro ⟨k,x⟩ mem
  change (k,x)∈(s.storage.insert (Shared.norm key) (Shared.norm value)).toList at mem
  rw [Std.HashMap.mem_toList_iff_getElem?_eq_some,Std.HashMap.getElem?_insert] at mem
  split at mem
  · rename_i eq
    obtain rfl := beq_iff_eq.mp eq
    cases mem
    exact ⟨Nat.mod_mod _ _,Nat.mod_mod _ _⟩
  · exact wf (k,x) (Std.HashMap.mem_toList_iff_getElem?_eq_some.mpr mem)

theorem normRead (s : State) (wf : StorageMap.WF s.storage) (key : Nat) : Shared.norm (s.loadSlot key)=s.loadSlot key := by
  unfold State.loadSlot StorageMap.lookup?
  cases value:s.storage.get? (Shared.norm key) with
  | none=>rfl
  | some v=>exact (wf (_,v) (Std.HashMap.mem_toList_iff_getElem?_eq_some.mpr value)).2

theorem readBound (s : State) (wf : StorageMap.WF s.storage) (key : Nat) : s.loadSlot key<R := by
  rw [←normRead s wf key]
  exact Nat.mod_lt _ (by decide)
end Rep039.StorageWords
