import Trading38AuthWorld
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Trading38.Auth
open Inv39
/-- The interpreter normalizes keys and values at every direct storage write. -/
theorem insertWf (m : StorageMap) (key value : Nat) (before : StorageMap.WF m) :
    StorageMap.WF (m.insertLoop key value) := by
  have written := wfStore {State.empty with storage:=m} key value before
  exact written

theorem storageToWordMapWf (store : EvmYul.Storage) : StorageMap.WF (storageToWordMap store) := by
  have folded (entries : List (EvmYul.UInt256 × EvmYul.UInt256)) (initial : StorageMap)
      (before : StorageMap.WF initial) :
      StorageMap.WF (entries.foldl (fun acc kv=>acc.insertLoop (u256ToWord kv.1) (u256ToWord kv.2)) initial) := by
    induction entries generalizing initial with
    | nil => exact before
    | cons entry rest ih => exact ih _ (insertWf _ _ _ before)
  exact folded store.toList {} (by intro entry member; simp at member)

theorem adoptedWf (world : Shared.OpenWorld) (c : Context) (s : State) :
    StorageMap.WF (adoptWorld world c s).storage ∧ StorageMap.WF (adoptWorld world c s).transient :=
  ⟨storageToWordMapWf _,storageToWordMapWf _⟩

theorem echoWf {c s post} (world : Fold.echo c s post)
    (storage : StorageMap.WF s.storage) (transient : StorageMap.WF s.transient) :
    StorageMap.WF post.storage ∧ StorageMap.WF post.transient := by
  rcases world with rfl|rfl
  · exact ⟨storage,transient⟩
  · exact adoptedWf _ _ _
end Trading38.Auth
