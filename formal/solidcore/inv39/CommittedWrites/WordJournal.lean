import InitWriters
import Std.Data.HashMap.Lemmas

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv39.CommittedWrites
open Current FactoryHistory

/-- The compiler layout and declaration-resolved write census are checked in replay.
The address occupies the low 160 bits of the fourth word of the row. -/
def registrySlot (key : Nat) : Nat := Shared.norm (mappingStorageSlot 0 key + 3)

def snapshotSlot (parent : Nat) : Nat := mappingStorageSlot 3 parent

def childKey (key : Nat) : Prop := 0 < key ∧ key < 2^248

def registered (s : State) (key : Nat) : Nat := s.loadSlot (registrySlot key) % 2^160

def RegistryFrame (keys : Nat → Prop) (writes : List Edit) : Prop :=
  ∀ key, keys key → Avoids writes (registrySlot key)

structure World where
  factory : State
  accounts : Nat → State

def World.editFactory (w : World) (writes : List Edit) : World :=
  { w with factory := applyWrites w.factory writes }

def World.writeAccount (w : World) (target : Nat) (post : State) : World :=
  { w with accounts := fun address => if address = target then post else w.accounts address }

def World.install (w : World) (target : Nat) (registry : Edit) (post : State) (sideWrites : List Edit) : World :=
  (({w with factory := w.factory.storeSlot registry.1 registry.2}).editFactory sideWrites).writeAccount target post

theorem installWord (w : World) {keys key target} (post : State) (side : List Edit)
    (keyOk : keys key) (targetFit : target < 2^160) (clear : RegistryFrame keys side) :
    registered (w.install target (registrySlot key, target) post side).factory key = target := by
  unfold registered World.install World.writeAccount World.editFactory
  rw [loadApplyWrites _ _ _ (clear _ keyOk), loadAfterWrite, ite_eq_left rfl,
    show Shared.norm target = target from Nat.mod_eq_of_lt (show target < R from lt_trans targetFit (by decide)), Nat.mod_eq_of_lt targetFit]

theorem installOtherWord (w : World) {keys key target other} (post : State) (side : List Edit)
    (otherOk : keys other) (clear : RegistryFrame keys side)
    (apart : Shared.norm (registrySlot key) ≠ Shared.norm (registrySlot other)) :
    registered (w.install target (registrySlot key, target) post side).factory other = registered w.factory other := by
  unfold registered World.install World.writeAccount World.editFactory
  rw [loadApplyWrites _ _ _ (clear _ otherOk), loadUnchanged _ _ _ _ apart]

theorem emptyWord (query : Nat) : State.empty.loadSlot query = 0 := by
  simp [State.empty, State.loadSlot, StorageMap.lookup?]

/-- Constructor writes (including the genesis row at key zero) leave the
selected child token words vacant when their actual slots are disjoint. -/
theorem constructorVacancy {keys writes} (frame : RegistryFrame keys writes) :
    ∀ key, keys key → registered (applyWrites State.empty writes) key = 0 := by
  intro key keyIn
  simp [registered, loadApplyWrites _ _ _ (frame key keyIn), emptyWord]

def constructorWrites : List Edit :=
  let word (value : String) := storageBytesShortWord (value.toUTF8.data.toList.map UInt8.toNat)
  [(3, word "Reputation"), (4, word "REP")]

/-- The checked constructor exits at the account selected by CREATE2.
The adapter supplies a separated word replay of that exit's storage. -/
structure ConstructorExit (A : Nat → Prop) (before exit : State) (owner target : Nat) where
  actual : ∃ out, TypeCheck.CheckedContract.constructWithContext? 50000 model
    (initContext owner target) before owner 0 [.word owner] = some (.returned exit out)
  fresh : before.storage = State.empty.storage
  storage : exit.storage.Equiv (applyWrites before constructorWrites).storage
  frame : TokenFrame A constructorWrites
  factory : exit.immutable? "zoltar" = some (.word owner)

/-- The observed metadata bytes, the actual call operands, and the cap store
must replay the entire storage of the checked return. -/
inductive Initializer (A : Nat → Prop) (before post : State) (owner target key cap : Nat) : Prop where
  | checked (number : Nat) (name symbol : List Source.Byte)
      (actual : InitializedReturn before post owner target key cap number)
      (clear : let replay := metadataReplay before key number name symbol
        Init.separated circulating.slot replay ∧
          ∀ a, A a → Init.separated (balanceSlot a) replay)
      (commit : post.storage.Equiv
        ((metadataExit before key number name symbol).storeSlot theoretical.slot cap).storage)

private theorem freshBooks {A before} (fresh : before.storage = State.empty.storage) :
    Books A before [] := by
  have freshWord (q : Nat) : before.loadSlot q = 0 := by
    calc
      before.loadSlot q = State.empty.loadSlot q := congrArg
        (fun storage => ({State.empty with storage} : State).loadSlot q) fresh
      _ = 0 := emptyWord q
  exact ⟨fun a _ => freshWord (balanceSlot a), freshWord circulating.slot⟩

private theorem sameStorageWord {actual replay : State}
    (eq : actual.storage.Equiv replay.storage) (slot : Nat) :
    actual.loadSlot slot = replay.loadSlot slot :=
  congrArg (fun word : Option Nat => match word with
    | some value => value
    | none => 0) (eq.getElem?_eq (k := Shared.norm slot))

private theorem frameBooks {A actual replay} (eq : actual.storage.Equiv replay.storage)
    (books : Books A replay []) : Books A actual [] :=
  ⟨fun a ha => (sameStorageWord eq _).trans (books.balances a ha),
    (sameStorageWord eq _).trans books.issued⟩

theorem ConstructorExit.books {A before exit owner target}
    (constructor : ConstructorExit A before exit owner target) : Books A exit [] :=
  frameBooks constructor.storage (tokenFrame constructor.frame (freshBooks constructor.fresh)).1

theorem Initializer.books {A before post owner target key cap}
    (init : Initializer A before post owner target key cap) (empty : Books A before []) (sep : SlotSeparation A)
    (capFit : cap < wordLimit) :
    Books A post [] ∧ token post [] = initialized cap := by
  cases init with
  | checked number name symbol _ clear commit =>
    let mid := metadataExit before key number name symbol
    have framed := Init.books (metadataReplay before key number name symbol) A empty clear.1 clear.2
    have capBooks : Books A (mid.storeSlot theoretical.slot cap) [] := by
      refine ⟨?_, ?_⟩
      · intro a ha
        exact (loadUnchanged _ _ _ _ (Ne.symm (sep.theoretical a ha))).trans (framed.balances a ha)
      · exact (loadUnchanged _ _ _ _ (by decide)).trans framed.issued
    have books := frameBooks commit capBooks
    have read : post.loadSlot theoretical.slot = cap := by
      exact (sameStorageWord commit _).trans (loadChanged mid theoretical.slot cap capFit)
    exact ⟨books, by simp [token, initialized, read, books.issued, total]⟩

end Inv39.CommittedWrites
