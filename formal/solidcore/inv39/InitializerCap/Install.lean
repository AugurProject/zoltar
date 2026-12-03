import CapReturn
import Refinement

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
open Inv39.CommittedWrites
namespace Inv39.InitializerCap
open Current FactoryHistory

/-- Check only the tracked circulation and participant slots against the
ordered metadata footprint. This includes each old header's cleanup range.
The final cap store is handled by the existing token slot separation. -/
def MetadataSeparated (A : Nat → Prop) (before : State) (key number : Nat) : Prop :=
  let footprint := metadataReplay before key number (writtenName number) (writtenSymbol number)
  Init.separated circulating.slot footprint ∧
    ∀ a, A a → Init.separated (balanceSlot a) footprint

private theorem storeNorm (s : State) (slot value : Nat) :
    s.storeSlot slot (Shared.norm value) = s.storeSlot slot value := by
  simp only [State.storeSlot, StorageMap.insertLoop, show Shared.norm (Shared.norm value) = Shared.norm value from Nat.mod_mod _ _]

private theorem constructorUniverseZero {A before exit owner target}
    (constructor : ConstructorExit A before exit owner target) : exit.loadSlot 6 = 0 := by
  have clear : Avoids constructorWrites 6 := by
    intro edit mem
    simp only [constructorWrites,List.mem_cons,List.not_mem_nil,or_false] at mem
    rcases mem with rfl|rfl <;> decide
  calc
    exit.loadSlot 6 = (applyWrites before constructorWrites).loadSlot 6 :=
      congrArg (fun word : Option Nat => match word with
        | some value => value
        | none => 0) (constructor.storage.getElem?_eq (k := Shared.norm 6))
    _ = before.loadSlot 6 := loadApplyWrites _ _ _ clear
    _ = 0 := (congrArg (fun storage => ({State.empty with storage} : State).loadSlot 6) constructor.fresh).trans
      (emptyWord 6)

private theorem unpackedUniverse {before : State} {key : Nat}
    (zero : before.loadSlot 6 = 0) (keyFit : key < 2^248) : universeWord before key = key := by
  have norm : Shared.norm key = key := Nat.mod_eq_of_lt (lt_trans keyFit (by decide : 2^248 < R))
  norm_num at keyFit
  simp [universeWord, zero, wordReplaceBitRange, show Shared.norm 0 = 0 by decide, norm,
    Nat.mod_eq_of_lt keyFit]

/-- Discharge the CommittedWrites replay premise from public execution. -/
theorem checkedInitializer {A before post owner target key cap number}
    (keyFit : key < 2^248) (zero : before.loadSlot 6 = 0)
    (actual : InitializedReturn before post owner target key cap number)
    (separated : MetadataSeparated A before key number) :
    Initializer A before post owner target key cap := by
  apply Initializer.checked number (writtenName number) (writtenSymbol number) actual separated
  have storage := publicStorage keyFit actual
  rw [unpackedUniverse zero keyFit] at storage
  simp only [metadataExit, Init.applyEdit, numberEdit, storeNorm] at storage
  rw [storage]
  exact Std.HashMap.Equiv.refl _

/-- The actual return has the initial books and reads the observed cap. The
constructor certificate supplies the starting books at that same exit. -/
theorem constructorInitializer {A before exit post owner target key cap number}
    (constructor : ConstructorExit A before exit owner target)
    (keyFit : key < 2^248) (capFit : cap < wordLimit)
    (actual : InitializedReturn exit post owner target key cap number)
    (separated : MetadataSeparated A exit key number) (slots : SlotSeparation A) :
    Books A post [] ∧ token post [] = initialized cap ∧ post.loadSlot theoretical.slot = cap := by
  obtain ⟨books, read⟩ := (checkedInitializer keyFit (constructorUniverseZero constructor) actual separated).books constructor.books slots capFit
  exact ⟨books, read, (publicCap keyFit actual).trans (Nat.mod_eq_of_lt capFit)⟩

/-- Build the existing committed install edge using the actual constructor exit
and checked call. The cap argument is the pre-install parent snapshot. -/
theorem checkedInstall {keys A owner creation} (w : World) (f : Factory)
    (site : DeploySite) (parent : Nat)
    (ownerId : f.address = owner) (created : f.creationAddress = creation f.key)
    (keyIn : keys f.key) (vacant : registered w.factory f.key = 0)
    (journal : InstallJournal) (agrees : journal.matches f)
    (occupied : Nat → Prop) (factoryOccupied : occupied owner)
    (available : ¬occupied journal.result)
    (liveCode : ∀ key, keys key → registered w.factory key ≠ 0 → occupied (registered w.factory key))
    (exit post : State) (constructor : ConstructorExit A (w.accounts journal.result) exit owner journal.result)
    (side : List Edit) (clear : RegistryFrame keys side) (number : Nat)
    (snapshotFit : w.factory.loadSlot (snapshotSlot parent) < wordLimit)
    (actual : InitializedReturn exit post owner journal.receiver f.key (w.factory.loadSlot (snapshotSlot parent)) number)
    (separated : MetadataSeparated A exit f.key number) :
    WordStep keys A owner creation w
      (.created f.key journal.result site (w.factory.loadSlot (snapshotSlot parent)))
      (w.install journal.result journal.registry post side) ∧
    ((w.install journal.result journal.registry post side).accounts journal.result).loadSlot theoretical.slot =
      w.factory.loadSlot (snapshotSlot parent) := by
  refine ⟨WordStep.install f site parent ownerId created keyIn vacant journal agrees occupied factoryOccupied
    available liveCode exit post constructor side clear snapshotFit (checkedInitializer f.keyFit.2 (constructorUniverseZero constructor) actual separated), ?_⟩
  have cap := (publicCap f.keyFit.2 actual).trans (Nat.mod_eq_of_lt snapshotFit)
  simpa [World.install, World.writeAccount] using cap

end Inv39.InitializerCap
