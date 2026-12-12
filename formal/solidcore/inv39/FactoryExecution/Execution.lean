import FactorySource
import Inv39UniversalGenesisExecution

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
open Inv39.Current Inv39.CommittedWrites Inv39.InitializerCap Inv39.FactoryHistory
namespace Inv39.FactoryExecution

set_option maxHeartbeats 2000000

private def nibble (digit : Char) : Nat :=
  if digit ≤ '9' then digit.toNat - '0'.toNat else digit.toNat - 'a'.toNat + 10

private def decodeHex : List Char → List Nat
  | hi :: lo :: tail => (16 * nibble hi + nibble lo) :: decodeHex tail
  | _ => []

def repCreationCode : List Nat := decodeHex repCreationHex.toList

def target (owner child : Nat) : Nat :=
  let initHash := keccakWord (repCreationCode ++ storageWordBytes (constructorOwner owner))
  keccakWord ([255] ++ wordToBytesBE 20 owner ++ storageWordBytes (constructorSalt child) ++ storageWordBytes initHash) % 2^160

attribute [local irreducible] key target model

def rowBase (child : Nat) : Nat := mappingStorageSlot 0 child

def outcomeLengthSlot (parent : Nat) : Nat := mappingStorageSlot outcomesSlot parent

def snapshot (s : State) (parent : Nat) : Nat := s.loadSlot (snapshotSlot parent)

def rowPrefix (s : State) (parent outcome child : Nat) : List Edit :=
  let base := rowBase child
  let counted := s.storeSlot countSlot (repNumber s)
  let (forkTime, question, index, _, _) :=
    rowValues parent outcome (counted.loadSlot (rowBase parent + 1)) 0
  [(countSlot, repNumber s), (base, forkTime), (base + 1, question), (base + 2, index)]

def rowParent (s : State) (parent outcome child : Nat) : Edit :=
  let slot := rowBase child + 4
  let counted := s.storeSlot countSlot (repNumber s)
  let parentWord := counted.loadSlot slot
  let parentKey := (rowValues parent outcome 0 0).2.2.2.2
  (slot, parentWord / 2^248 * 2^248 + parentKey)

def rowWrites (s : State) (parent outcome child : Nat) : List Edit :=
  rowPrefix s parent outcome child ++ [rowParent s parent outcome child]

def registryEdit (owner parent outcome : Nat) : Edit :=
  let child := key parent outcome
  (registrySlot child, (rowValues parent outcome 0 (target owner child)).2.2.2.1)

def appendOutcome (parent outcome length : Nat) : List Edit :=
  let slot := outcomeLengthSlot parent
  [(slot, length + 1), (keccakWord (storageWordBytes slot) + length, outcome)]

def afterRow (s : State) (owner parent outcome : Nat) : State :=
  let edit := registryEdit owner parent outcome
  applyWrites (s.storeSlot edit.1 edit.2) (rowWrites s parent outcome (key parent outcome))

def sideWrites (s : State) (owner parent outcome : Nat) : List Edit :=
  rowWrites s parent outcome (key parent outcome) ++
    appendOutcome parent outcome ((afterRow s owner parent outcome).loadSlot (outcomeLengthSlot parent))

/-- The order in the typed source, including the packed token field update. -/
def sourceFactory (s : State) (owner parent outcome : Nat) : State :=
  let child := key parent outcome
  let edit := registryEdit owner parent outcome
  let leading := applyWrites s (rowPrefix s parent outcome child)
  let packed := leading.loadSlot edit.1 / 2^160 * 2^160 + edit.2
  let last := rowParent s parent outcome child
  let row := (leading.storeSlot edit.1 packed).storeSlot last.1 last.2
  applyWrites row (appendOutcome parent outcome (row.loadSlot (outcomeLengthSlot parent)))

private theorem readsAfterWrites {s t : State} (same : ∀ slot, s.loadSlot slot = t.loadSlot slot)
    (writes : List Edit) (query : Nat) :
    (applyWrites s writes).loadSlot query = (applyWrites t writes).loadSlot query := by
  induction writes generalizing s t with
  | nil => exact same query
  | cons edit edits ih =>
    apply ih
    intro slot
    simp only [Inv39.loadAfterWrite, same]

private theorem moveStore (s : State) (leading : List Edit) (edit : Edit)
    (clear : Avoids leading edit.1) (query : Nat) :
    ((applyWrites s leading).storeSlot edit.1 edit.2).loadSlot query =
      (applyWrites (s.storeSlot edit.1 edit.2) leading).loadSlot query := by
  induction leading generalizing s with
  | nil => rfl
  | cons first rest ih =>
    change ((applyWrites (s.storeSlot first.1 first.2) rest).storeSlot edit.1 edit.2).loadSlot query = _
    rw [ih _ (fun e h => clear e (List.mem_cons_of_mem _ h))]
    apply readsAfterWrites
    intro slot
    have apart := clear first List.mem_cons_self
    by_cases h : Shared.norm edit.1 = Shared.norm slot
    · have off : Shared.norm first.1 ≠ Shared.norm slot := by simpa [h] using apart
      simp [Inv39.loadAfterWrite, h, off]
    · simp [Inv39.loadAfterWrite, h]

private theorem orderedFactoryReads (s : State) (leading : List Edit) (edit last : Edit)
    (parent outcome query : Nat) (clear : Avoids leading edit.1)
    (padding : s.loadSlot edit.1 < 2^160) :
    let first := applyWrites s leading
    let restored := first.loadSlot edit.1 / 2^160 * 2^160 + edit.2
    let left := (first.storeSlot edit.1 restored).storeSlot last.1 last.2
    let right := (applyWrites (s.storeSlot edit.1 edit.2) leading).storeSlot last.1 last.2
    (applyWrites left (appendOutcome parent outcome (left.loadSlot (outcomeLengthSlot parent)))).loadSlot query =
      (applyWrites right (appendOutcome parent outcome (right.loadSlot (outcomeLengthSlot parent)))).loadSlot query := by
  dsimp only
  have pad : (applyWrites s leading).loadSlot edit.1 / 2^160 = 0 := by
    rw [loadApplyWrites _ _ _ clear]
    exact Nat.div_eq_of_lt padding
  simp only [pad, Nat.zero_mul, Nat.zero_add]
  have rows (slot : Nat) :
      (((applyWrites s leading).storeSlot edit.1 edit.2).storeSlot last.1 last.2).loadSlot slot =
      ((applyWrites (s.storeSlot edit.1 edit.2) leading).storeSlot last.1 last.2).loadSlot slot := by
    rw [Inv39.loadAfterWrite ((applyWrites s leading).storeSlot edit.1 edit.2),
      Inv39.loadAfterWrite (applyWrites (s.storeSlot edit.1 edit.2) leading)]
    split
    · rfl
    · exact moveStore s leading edit clear slot
  rw [rows (outcomeLengthSlot parent)]
  exact readsAfterWrites rows _ _

/-- The selected source store commutes with the prefix at the word level. -/
theorem sourceFactoryProjection {w : World} {owner parent outcome}
    (clear : Avoids (rowPrefix w.factory parent outcome (key parent outcome))
      (registrySlot (key parent outcome)))
    (padding : w.factory.loadSlot (registrySlot (key parent outcome)) < 2^160)
    (post : State) (query : Nat) :
    (sourceFactory w.factory owner parent outcome).loadSlot query =
      (w.install (target owner (key parent outcome)) (registryEdit owner parent outcome)
        post (sideWrites w.factory owner parent outcome)).factory.loadSlot query := by
  simpa only [sourceFactory, World.install, World.editFactory, World.writeAccount, sideWrites,
    afterRow, rowWrites, applyWrites, List.foldl_append, List.foldl_cons, List.foldl_nil] using
    orderedFactoryReads w.factory (rowPrefix w.factory parent outcome (key parent outcome))
      (registryEdit owner parent outcome) (rowParent w.factory parent outcome (key parent outcome))
      parent outcome query clear padding

def constructedState (owner child : Nat) : State :=
  UniversalGenesis.deployed (initContext owner (target owner child)) owner

def initializeRun (s : State) (owner parent outcome : Nat) : Option CallResult :=
  let child := key parent outcome
  let (receiver, args) := initializerOperands (target owner child) child (snapshot s parent) (repNumber s)
  TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "initialize")
    (initContext owner receiver) (constructedState owner child) args

attribute [local irreducible] initializeRun

private def denied (s : State) (parent outcome : Nat) (malformed : Bool) : Bool :=
  s.loadSlot (rowBase parent) = 0 || malformed ||
    registered s (key parent outcome) != 0 || repNumber s >= wordLimit

private def appendOverflow (s : State) (owner parent outcome : Nat) : Prop :=
  (afterRow s owner parent outcome).loadSlot (outcomeLengthSlot parent) >= 2^64

private instance (s : State) (owner parent outcome : Nat) :
    Decidable (appendOverflow s owner parent outcome) :=
  inferInstanceAs (Decidable ((afterRow s owner parent outcome).loadSlot (outcomeLengthSlot parent) ≥ 2^64))

private def finish (w : World) (owner parent outcome : Nat) : Option CallResult → Option World
  | some (.returned post _) =>
    if appendOverflow w.factory owner parent outcome then none
    else
      let edit := registryEdit owner parent outcome
      some (w.install edit.2 edit post (sideWrites w.factory owner parent outcome))
  | _ => none

/-- The selected question response describes the actual external call on the
parent row's forkQuestionId and this outcome. -/
def freshRun (w : World) (owner parent outcome : Nat) (malformed : Bool) : Option World :=
  if denied w.factory parent outcome malformed then none
  else finish w owner parent outcome (initializeRun w.factory owner parent outcome)

inductive Iteration where
  | fresh (world : World) (receiver : Nat)
  | reuse (receiver : Nat)

/-- The deployment branch within one reached split iteration. The mint and
enclosing transaction's commit occur after this boundary. -/
def splitRun (w : World) (owner parent outcome : Nat) (malformed : Bool) : Option Iteration :=
  let child := key parent outcome
  let receiver := registered w.factory child
  if receiver = 0 then
    (freshRun w owner parent outcome malformed).map
      (fun post => .fresh post (registered post.factory child))
  else some (.reuse receiver)

theorem splitReuse {w : World} {owner parent outcome malformed}
    (present : registered w.factory (key parent outcome) ≠ 0) :
    splitRun w owner parent outcome malformed =
      some (.reuse (registered w.factory (key parent outcome))) := by
  simp [splitRun, present]

private def isOwnerField : Option ImmutableField → Bool
  | some ⟨"zoltar", .address⟩ => true
  | _ => false

private theorem ownerField (field : Option ImmutableField) (checked : isOwnerField field = true) :
    field = some ⟨"zoltar", .address⟩ := by
  unfold isOwnerField at checked
  split at checked <;> first | rfl | contradiction

private theorem deployedStorage (c : Context) (owner : Nat) :
    (UniversalGenesis.deployed c owner).storage.Equiv
      (applyWrites State.empty constructorWrites).storage := by
  have storage : (UniversalGenesis.deployed c owner).storage = UniversalGenesis.seed.storage :=
    UniversalGenesis.freshMetadataStorage (UniversalGenesis.balance c)
  have matched : UniversalGenesis.seed.storage.Equiv (applyWrites State.empty constructorWrites).storage :=
    Std.HashMap.equiv_of_beq (by native_decide)
  exact storage.symm ▸ matched

private theorem deployedOwner (c : Context) (owner : Nat) :
    (UniversalGenesis.deployed c owner).immutable? "zoltar" = some (.word owner) := by
  simp [UniversalGenesis.deployed, State.immutable?, State.storeImmutable,
    ImmutableMap.lookup?, ImmutableMap.insertLoop]

private theorem constructed {A owner child} (ownerFit : owner < 2^160) (nonzero : 0 < owner)
    (frame : TokenFrame A constructorWrites) :
    ConstructorExit A State.empty (constructedState owner child) owner (target owner child) := by
  have norm : Shared.norm owner ≠ 0 := by
    change owner % R ≠ 0
    rw [Nat.mod_eq_of_lt (lt_trans ownerFit (by decide : 2^160 < R))]
    exact Nat.ne_of_gt nonzero
  refine ⟨⟨[], UniversalGenesis.construct _ _ _ norm ?_ ?_ ?_⟩, rfl, ?_, frame, ?_⟩
  · exact Init.layout .name
  · exact Init.layout .symbol
  · have bound : model.core.context.immutableField? "zoltar" = some ⟨"zoltar", .address⟩ :=
      ownerField _ (by native_decide)
    exact bound
  · exact deployedStorage _ _
  · exact deployedOwner _ _

theorem freshResult {w owner parent outcome malformed installed}
    (run : freshRun w owner parent outcome malformed = some installed) :
    registered w.factory (key parent outcome) = 0 ∧
    ∃ post, InitializedReturn (constructedState owner (key parent outcome)) post owner
        (target owner (key parent outcome)) (key parent outcome) (snapshot w.factory parent)
        (repNumber w.factory) ∧
      installed = w.install (target owner (key parent outcome)) (registryEdit owner parent outcome)
        post (sideWrites w.factory owner parent outcome) := by
  have allowed : denied w.factory parent outcome malformed ≠ true := by
    intro rejected
    rw [freshRun, ite_eq_left rejected] at run
    cases run
  have vacant : registered w.factory (key parent outcome) = 0 := by
    by_contra nonzero
    simp [denied, nonzero] at allowed
  rw [freshRun, ite_eq_right allowed] at run
  generalize call : initializeRun w.factory owner parent outcome = result at run
  refine ⟨vacant, ?_⟩
  cases result with
  | none => cases (show (none : Option World) = some installed from run)
  | some result =>
    cases result with
    | reverted => cases (show (none : Option World) = some installed from run)
    | returned post out =>
      have fits : ¬appendOverflow w.factory owner parent outcome := by
        intro overflow
        rw [finish, ite_eq_left overflow] at run
        cases run
      have world : w.install (target owner (key parent outcome)) (registryEdit owner parent outcome)
          post (sideWrites w.factory owner parent outcome) = installed :=
        Option.some.inj (show some _ = some installed from by
          simpa only [finish, ite_eq_right fits] using! run)
      refine ⟨post, ⟨out, ?_⟩, world.symm⟩
      simpa only [initializeRun, initializerOperands] using call

/-- Derive the committed edge and subsequent registry receiver from the
computed source return. Neither the edge nor its installation journal is input. -/
theorem freshInstall {keys A w owner parent outcome malformed installed}
    (site : DeploySite)
    (run : freshRun w owner parent outcome malformed = some installed)
    (ownerFit : 0 < owner ∧ owner < 2^160)
    (childNonzero : 0 < key parent outcome)
    (targetNonzero : 0 < target owner (key parent outcome))
    (keyIn : keys (key parent outcome))
    (occupied : Nat → Prop) (factoryOccupied : occupied owner)
    (available : ¬occupied (target owner (key parent outcome)))
    (liveCode : ∀ k, keys k → registered w.factory k ≠ 0 → occupied (registered w.factory k))
    (empty : w.accounts (target owner (key parent outcome)) = State.empty)
    (ctorFrame : TokenFrame A constructorWrites)
    (metaFrame : MetadataSeparated A (constructedState owner (key parent outcome))
      (key parent outcome) (repNumber w.factory))
    (clear : RegistryFrame keys (sideWrites w.factory owner parent outcome))
    (fit : snapshot w.factory parent < wordLimit)
    (padding : w.factory.loadSlot (registrySlot (key parent outcome)) < 2^160) :
    WordStep keys A owner (target owner) w
      (.created (key parent outcome) (target owner (key parent outcome)) site (snapshot w.factory parent))
      installed ∧
    registered installed.factory (key parent outcome) = target owner (key parent outcome) ∧
    (installed.accounts (target owner (key parent outcome))).loadSlot theoretical.slot =
      snapshot w.factory parent ∧
    (∀ slot, (sourceFactory w.factory owner parent outcome).loadSlot slot =
      installed.factory.loadSlot slot) := by
  obtain ⟨vacant, post, actual, rfl⟩ := freshResult run
  have childFit : key parent outcome < 2^248 := by unfold key; exact Nat.mod_lt _ (by decide)
  have targetFit : target owner (key parent outcome) < 2^160 := by unfold target; exact Nat.mod_lt _ (by decide)
  let f : Factory := ⟨owner, key parent outcome, target owner (key parent outcome),
    ownerFit, ⟨childNonzero, childFit⟩, ⟨targetNonzero, targetFit⟩⟩
  let journal : InstallJournal := ⟨f.creationAddress, f.creationAddress, registryEdit owner parent outcome⟩
  have ctor : ConstructorExit A (w.accounts f.creationAddress)
      (constructedState owner f.key) owner f.creationAddress := by
    change ConstructorExit A (w.accounts (target owner (key parent outcome))) _ _ _
    rw [empty]
    exact constructed ownerFit.2 ownerFit.1 ctorFrame
  have edge := checkedInstall (keys := keys) (A := A) (creation := target owner)
    w f site parent rfl rfl keyIn vacant journal ⟨rfl, rfl, rfl⟩ occupied factoryOccupied
    available liveCode _ post ctor _ clear _ fit actual metaFrame
  have leadingClear : Avoids (rowPrefix w.factory parent outcome (key parent outcome))
      (registrySlot (key parent outcome)) := by
    intro edit member
    apply clear _ keyIn edit
    unfold sideWrites rowWrites
    exact List.mem_append_left _ (List.mem_append_left _ member)
  exact ⟨edge.1, installWord w post _ keyIn targetFit clear, edge.2,
    sourceFactoryProjection (w := w) (owner := owner) leadingClear padding post⟩

theorem splitFresh {w owner parent outcome malformed installed}
    (run : freshRun w owner parent outcome malformed = some installed) :
    splitRun w owner parent outcome malformed =
      some (.fresh installed (registered installed.factory (key parent outcome))) := by
  simp [splitRun, (freshResult run).1, run]

end Inv39.FactoryExecution
