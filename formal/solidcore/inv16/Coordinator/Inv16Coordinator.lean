import Inv16CoordinatorEdges
import AlreadyFixed
import FirstWrite
import FixedInvalid

set_option warningAsError true

namespace Inv16Coordinator

open AlreadyFixed (MapInterface Root Universe Word prepareTail)
open FirstWrite (Outcome Snapshot)

private theorem guardSentinel : Inv16CoordinatorEdges.missing = 0 := by decide
private theorem decodeLiterals :
    (Inv16CoordinatorEdges.increment, Inv16CoordinatorEdges.sentinel,
      Inv16CoordinatorEdges.absentFlag, Inv16CoordinatorEdges.absentValue,
      Inv16CoordinatorEdges.fixedFlag, Inv16CoordinatorEdges.decrement,
      Inv16CoordinatorEdges.invalid) =
    (FixedInvalid.SourceSlice.increment, FixedInvalid.SourceSlice.sentinel,
      FixedInvalid.SourceSlice.absentFlag, FixedInvalid.SourceSlice.absentValue,
      FixedInvalid.SourceSlice.fixedFlag, FixedInvalid.SourceSlice.decrement,
      FixedInvalid.SourceSlice.invalidId) := by decide

/-- All input words, including the value that would overflow in the write arm. -/
theorem checkedWriteWord (outcome : Word) :
    FixedInvalid.storedWord outcome.toFin =
      if outcome = BitVec.allOnes 256 then none else some (outcome + 1).toFin := by
  have fits : outcome.toNat + 1 < 2 ^ 256 ↔ outcome ≠ BitVec.allOnes 256 := by
    have maxWord : (BitVec.allOnes 256).toNat = 2 ^ 256 - 1 := BitVec.toNat_allOnes
    have bound := outcome.toFin.isLt
    change outcome.toNat < 2 ^ 256 at bound
    constructor
    · intro fit equal
      have h := congrArg BitVec.toNat equal
      omega
    · intro nonmax
      by_cases fit : outcome.toNat + 1 < 2 ^ 256
      · exact fit
      exfalso
      apply nonmax
      apply BitVec.eq_of_toNat_eq
      omega
  unfold FixedInvalid.storedWord
  change (if h : outcome.toNat + 1 < 2 ^ 256 then some (⟨outcome.toNat + 1, h⟩ : FixedInvalid.Uint256) else none) = _
  by_cases maximum : outcome = BitVec.allOnes 256
  · rw [dite_eq_right (fun h => (fits.mp h) maximum), ite_eq_left maximum]
  · have fit := fits.mpr maximum
    rw [dite_eq_left fit, ite_eq_right maximum]
    congr 1
    apply Fin.ext
    change outcome.toNat + 1 = (outcome + 1).toNat
    rw [BitVec.toNat_add]
    exact (Nat.mod_eq_of_lt fit).symm

/-- The selected public view reads precisely the supplied universe's root. -/
def inheritedFixedOutcome (map : MapInterface Store) (store : Store)
    (fixedRoots : Universe → Root) (universeId : Universe) (question : Word) :
    Option (Bool × FixedInvalid.Uint256) :=
  (map.get store (fixedRoots universeId) question).map fun word => FixedInvalid.decode word.toFin

def encode (value : Option Outcome) : Word :=
  BitVec.ofNat 256 (FirstWrite.storedWord value)

def raw (value : Outcome) : Word :=
  BitVec.ofNat 256 value.val

theorem encodedAbsent : encode none = BitVec.ofNat 256 Inv16CoordinatorEdges.missing := by decide

theorem encodedFixed (value : Outcome) :
    encode (some value) ≠ BitVec.ofNat 256 Inv16CoordinatorEdges.missing := by
  rw [guardSentinel]
  intro zero
  have wordZero := congrArg BitVec.toNat zero
  change FirstWrite.storedWord (some value) % 2^256 = 0 at wordZero
  rw [Nat.mod_eq_of_lt (FirstWrite.encodedInRange value)] at wordZero
  cases (FirstWrite.emptyWord (some value)).mp wordZero

theorem encodedWrite (value : Outcome) :
    raw value ≠ BitVec.allOnes 256 ∧ raw value + 1 = encode (some value) := by
  have bound := value.property
  have rawNat : (raw value).toNat = value.val := by
    exact Nat.mod_eq_of_lt (by omega)
  constructor
  · intro equal
    have h := congrArg BitVec.toNat equal
    rw [rawNat, BitVec.toNat_allOnes] at h
    omega
  · apply BitVec.eq_of_toNat_eq
    rw [BitVec.toNat_add, rawNat]
    rfl

theorem decodeEncoded (value : Option Outcome) :
    FixedInvalid.decode (encode value).toFin =
      match value with
      | none => (false, 0)
      | some o => (true, (raw o).toFin) := by
  cases value with
  | none => decide
  | some value =>
    have fit := FirstWrite.encodedInRange value
    have h : (encode (some value)).toFin.val = value.val + 1 := Nat.mod_eq_of_lt fit
    have nonzero : (encode (some value)).toFin.val ≠ 0 := by rw [h]; omega
    simp only [FixedInvalid.decode, FixedInvalid.SourceSlice.sentinel, nonzero, ite_false,
      FixedInvalid.SourceSlice.fixedFlag, FixedInvalid.SourceSlice.decrement]
    congr 1
    apply Fin.ext
    change (encode (some value)).toFin.val - 1 = (raw value).toNat
    rw [h, Nat.add_sub_cancel]
    have bound := value.property
    exact (Nat.mod_eq_of_lt (by omega)).symm

/-- When the guard sees the missing word, the successful setter selects the
    new store and child root. The readback is a separate map obligation. -/
theorem firstFix (map : MapInterface Store) (store nextStore : Store)
    (roots : Universe → Root) (forkQuestion : Universe → Word)
    (parent child : Universe) (outcome : Outcome) (nextRoot : Root)
    (miss : map.get store (roots parent) (forkQuestion parent) = some (encode none))
    (write : map.set store (roots parent) (forkQuestion parent) (encode (some outcome)) =
      some (nextStore, nextRoot))
    (readback : map.get nextStore nextRoot (forkQuestion parent) = some (encode (some outcome))) :
    ∃ result, prepareTail map store roots forkQuestion parent child (raw outcome) = some result ∧
      result.actions = [.get (roots parent) (forkQuestion parent),
        .set (roots parent) (forkQuestion parent) (encode (some outcome)),
        .assignFixedRoot child nextRoot] ∧
      result.fixedRoots child = nextRoot ∧ result.store = nextStore ∧
      inheritedFixedOutcome map result.store result.fixedRoots child (forkQuestion parent) =
        some (true, (raw outcome).toFin) := by
  have missing : encode none = 0 := by simpa [guardSentinel] using encodedAbsent
  obtain ⟨fits, encoded⟩ := encodedWrite outcome
  have guard : map.get store (roots parent) (forkQuestion parent) = some 0 := missing ▸ miss
  refine ⟨⟨nextStore, fun branch => if branch = child then nextRoot else roots branch, _⟩,
    ?_, rfl, ?_, rfl, ?_⟩
  · have writeCall : map.set store (roots parent) (forkQuestion parent) (raw outcome + 1) =
        some (nextStore, nextRoot) := encoded.symm ▸ write
    simp only [prepareTail, guard, ite_eq_right fits, writeCall]
    rw [encoded] <;> rfl
  · exact ite_eq_left rfl
  · simp [inheritedFixedOutcome, readback, decodeEncoded]

/-- On a hit, the selected child root is the original parent root, and the
    public view at the parent question decodes the original outcome. -/
theorem inheritFix (map : MapInterface Store) (store : Store)
    (roots : Universe → Root) (forkQuestion : Universe → Word)
    (parent child : Universe) (proposal : Word) (old : Outcome)
    (hit : map.get store (roots parent) (forkQuestion parent) = some (encode (some old))) :
    ∃ result, prepareTail map store roots forkQuestion parent child proposal = some result ∧
      result.actions = [.get (roots parent) (forkQuestion parent),
        .assignFixedRoot child (roots parent)] ∧
      result.fixedRoots child = roots parent ∧ result.store = store ∧
      inheritedFixedOutcome map result.store result.fixedRoots child (forkQuestion parent) =
        some (true, (raw old).toFin) := by
  have nonzero : encode (some old) ≠ 0 := by simpa [guardSentinel] using encodedFixed old
  obtain ⟨result, tail, actions, root, unchanged⟩ :=
    AlreadyFixed.sameQuestionAlreadyFixed map store roots forkQuestion parent child
      (forkQuestion parent) (encode (some old)) proposal rfl hit nonzero
  refine ⟨result, tail, actions, root, unchanged, ?_⟩
  simp [inheritedFixedOutcome, root, unchanged, hit, decodeEncoded]

/-- The coordinator edge realizes the snapshot model at the selected fork question.
    The insertion obligation is conditional on the parent snapshot having no value. -/
theorem selectedEdge (map : MapInterface Store) (store : Store)
    (roots : Universe → Root) (forkQuestion : Universe → Word)
    (parent child : Universe) (outcome : Outcome) (snapshot : Snapshot Word Outcome)
    (read : map.get store (roots parent) (forkQuestion parent) =
      some (encode (snapshot (forkQuestion parent))))
    (insert : snapshot (forkQuestion parent) = none →
      ∃ nextStore nextRoot,
        map.set store (roots parent) (forkQuestion parent) (encode (some outcome)) =
          some (nextStore, nextRoot) ∧
        map.get nextStore nextRoot (forkQuestion parent) = some (encode (some outcome))) :
    ∃ result, prepareTail map store roots forkQuestion parent child (raw outcome) = some result ∧
      inheritedFixedOutcome map result.store result.fixedRoots child (forkQuestion parent) =
        some (FixedInvalid.decode
          (encode (FirstWrite.prepareEdge snapshot (forkQuestion parent, outcome)
            (forkQuestion parent))).toFin) := by
  cases value : snapshot (forkQuestion parent) with
  | none =>
    rw [value] at read
    obtain ⟨nextStore, nextRoot, write, readback⟩ := insert value
    obtain ⟨result, tail, _, _, _, publicRead⟩ :=
      firstFix map store nextStore roots forkQuestion parent child outcome nextRoot read write readback
    have selected := (FirstWrite.prepareEdgeRules Word).writeMissing
      snapshot (forkQuestion parent) outcome value
    exact ⟨result, tail, by rw [selected, decodeEncoded]; exact publicRead⟩
  | some old =>
    rw [value] at read
    obtain ⟨result, tail, _, _, _, publicRead⟩ :=
      inheritFix map store roots forkQuestion parent child (raw outcome) old read
    have selected := (FirstWrite.prepareEdgeRules Word).keepFixed
      snapshot (forkQuestion parent) outcome old value
    exact ⟨result, tail, by rw [selected, decodeEncoded]; exact publicRead⟩

theorem publicInvalidAndAbsent (map : MapInterface Store) (store : Store)
    (roots : Universe → Root) (universeId : Universe) (question : Word) :
    (map.get store (roots universeId) question = some (encode (some FirstWrite.invalid)) →
      inheritedFixedOutcome map store roots universeId question = some (true, FixedInvalid.invalid)) ∧
    (map.get store (roots universeId) question = some (encode none) →
      inheritedFixedOutcome map store roots universeId question = some (false, 0)) := by
  have sameInvalid : (raw FirstWrite.invalid).toFin = FixedInvalid.invalid := by decide
  constructor <;> intro read <;> simp [inheritedFixedOutcome, read, decodeEncoded, sameInvalid]

#print axioms guardSentinel
#print axioms decodeLiterals
#print axioms checkedWriteWord
#print axioms firstFix
#print axioms inheritFix
#print axioms selectedEdge
#print axioms publicInvalidAndAbsent

end Inv16Coordinator
