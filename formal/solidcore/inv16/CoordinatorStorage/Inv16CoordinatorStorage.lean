import Inv16Readback
import Inv16CoordinatorStorageLayout

set_option warningAsError true

namespace Inv16FreshRoot.CoordinatorStorage

open AlreadyFixed (Action Root Universe Word prepareTail)
open Getter (Storage)
open Inv16Coordinator (encode raw)
open Lineage QuestionMap

/-- The selected literals agree with those used by the cached composition. -/
theorem currentEdges :
    (Layout.missing, Layout.increment, Layout.sentinel, Layout.absentFlag,
      Layout.absentValue, Layout.fixedFlag, Layout.decrement, Layout.invalid) =
    (Inv16CoordinatorEdges.missing, Inv16CoordinatorEdges.increment,
      Inv16CoordinatorEdges.sentinel, Inv16CoordinatorEdges.absentFlag,
      Inv16CoordinatorEdges.absentValue, Inv16CoordinatorEdges.fixedFlag,
      Inv16CoordinatorEdges.decrement, Inv16CoordinatorEdges.invalid) := rfl

def rootSlot (universeId : Universe) : Word :=
  Getter.mappingSlot (universeId.zeroExtend 256) Layout.branches + Layout.fixedRoot

/-- Both ABI arguments are static words, with the uint248 parent zero extended.
    The same two-word Keccak helper is used for Solidity mapping addresses. -/
def childKey (parent : Universe) (outcome : Word) : Universe :=
  (Getter.mappingSlot (parent.zeroExtend 256) outcome).truncate 248

def readRoot (storage : Storage) (universeId : Universe) : Root :=
  Getter.field 64 (storage (rootSlot universeId)) Layout.fixedRootByte

theorem packedExtraction (storage : Storage) (universeId : Universe) :
    readRoot storage universeId = (storage (rootSlot universeId)).extractLsb' 176 64 := rfl

def rootMask : Word :=
  (BitVec.allOnes 64).zeroExtend 256 <<< (8 * Layout.fixedRootByte)

def replaceRoot (packed : Word) (root : Root) : Word :=
  (packed &&& ~~~rootMask) ||| (root.zeroExtend 256 <<< (8 * Layout.fixedRootByte))

private theorem shiftedRootBit (root : Root) (i : Nat) (inWord : i < 256) :
    (root.zeroExtend 256 <<< (8 * Layout.fixedRootByte)).getLsbD i =
      (!decide (i < 176) && root.getLsbD (i - 176)) := by
  have reduced : i - 176 < 256 := by omega
  change (root.zeroExtend 256 <<< (176 : Nat)).getLsbD i = _
  simp only [BitVec.getLsbD_shiftLeft, BitVec.zeroExtend_eq_setWidth, BitVec.getLsbD_setWidth,
    inWord, reduced, decide_true, Bool.true_and]

private theorem replacementBit (packed : Word) (root : Root) (i : Nat) (inWord : i < 256) :
    (replaceRoot packed root).getLsbD i =
      if 176 ≤ i ∧ i < 240 then root.getLsbD (i - 176) else packed.getLsbD i := by
  simp only [replaceRoot, rootMask, BitVec.getLsbD_or, BitVec.getLsbD_and, BitVec.getLsbD_not,
    shiftedRootBit _ _ inWord, BitVec.getLsbD_allOnes, inWord, decide_true, Bool.true_and]
  by_cases below : i < 176
  · have outside : ¬ (176 ≤ i ∧ i < 240) := by omega
    simp [below, outside]
  · by_cases inside : i < 240
    · have atRoot : 176 ≤ i ∧ i < 240 := by omega
      have index : i - 176 < 64 := by omega
      simp [below, atRoot, index]
    · have past : 64 ≤ i - 176 := by omega
      simp [below, inside, Nat.not_lt_of_ge past, BitVec.getLsbD_of_ge root _ past]

theorem replaceExtract (packed : Word) (root : Root) :
    (replaceRoot packed root).extractLsb' 176 64 = root := by
  apply BitVec.eq_of_getLsbD_eq
  intro i inRoot
  have inWord : 176 + i < 256 := by omega
  have atRoot : 176 ≤ 176 + i ∧ 176 + i < 240 := by omega
  simp [inRoot, replacementBit packed root _ inWord, atRoot]

/-- Bytes 0–21 and bytes 30–31 are preserved, including all neighboring fields. -/
theorem replaceNeighbors (packed : Word) (root : Root) :
    (replaceRoot packed root).extractLsb' 0 176 = packed.extractLsb' 0 176 ∧
    (replaceRoot packed root).extractLsb' 240 16 = packed.extractLsb' 240 16 := by
  constructor
  · apply BitVec.eq_of_getLsbD_eq
    intro i inField
    have inWord : i < 256 := by omega
    have outside : ¬ (176 ≤ i ∧ i < 240) := by omega
    simp [inField, replacementBit packed root i inWord, outside]
  · apply BitVec.eq_of_getLsbD_eq
    intro i inField
    have inWord : 240 + i < 256 := by omega
    have outside : ¬ (176 ≤ 240 + i ∧ 240 + i < 240) := by omega
    simp [inField, replacementBit packed root _ inWord, outside]

def assignRoot (storage : Storage) (child : Universe) (root : Root) : Storage :=
  fun slot => if slot = rootSlot child then replaceRoot (storage slot) root else storage slot

theorem assignedRoot (storage : Storage) (child : Universe) (root : Root) :
    readRoot (assignRoot storage child root) child = root := by
  rw [packedExtraction]
  simpa only [assignRoot, ite_eq_left rfl] using! replaceExtract (storage (rootSlot child)) root

theorem wordFrame {storage : Storage} {child : Universe} {root : Root} {slot : Word}
    (distinct : slot ≠ rootSlot child) : assignRoot storage child root slot = storage slot :=
  ite_eq_right distinct

theorem branchFrame {storage : Storage} {child other : Universe} {root : Root}
    (distinct : rootSlot other ≠ rootSlot child) :
    readRoot (assignRoot storage child root) other = readRoot storage other := by
  simp only [readRoot, wordFrame distinct]

abbrev StorageRep (state : State) (storage : Storage) : Prop :=
  Readback.StorageRep state storage Layout.fixedTree

/-- The selected source-level public getter, including the coordinator decoder.
    The question forker reads it through the pool's fork-coordinator interface with the
    ledger's own universe and question. -/
def publicRead (storage : Storage) (universeId : Universe) (question : Word) :
    Option (Bool × FixedInvalid.Uint256) :=
  (Getter.runQuestion storage Layout.fixedTree question 257 (readRoot storage universeId)).map
    fun word => FixedInvalid.decode word.toFin

theorem firstProposalPublic {s t : State} {tip : Nat} {edges : List Edge}
    (history : History State.empty s) (path : Path s 0 edges t tip) :
    Composition.CheckedPath s 0 edges t tip ∧ ValidInput t.tree tip ∧ tip < 2 ^ 64 ∧
      ∀ (storage : Storage) (universeId : Universe) (question : Word),
        StorageRep t storage → (readRoot storage universeId).toNat = tip →
        publicRead storage universeId question =
          some (Composition.publicValue (firstProposal question.toNat edges)) := by
  obtain ⟨checked, valid, fits, observe⟩ := Readback.firstProposalPublic history path
  exact ⟨checked, valid, fits, fun storage universeId question rep atTip =>
    observe storage Layout.fixedTree (fun _ _ _ _ => none)
      (readRoot storage) universeId question rep atTip⟩

/-- Read the selected fork question after the final child-field assignment.
    The representation describes the storage snapshot after this assignment. -/
theorem selectedReadback {state : State} {storage : Storage} {parent : Universe}
    {outcome : Word} {forkQuestion : Universe → Word} {root : Root} {value : Option Outcome}
    (rep : StorageRep state (assignRoot storage (childKey parent outcome) root))
    (valid : ValidInput state.tree root.toNat)
    (read : Reads state root.toNat (forkQuestion parent).toNat (storedWord value)) :
    publicRead (assignRoot storage (childKey parent outcome) root)
      (childKey parent outcome) (forkQuestion parent) =
      some (FixedInvalid.decode (encode value).toFin) := by
  unfold publicRead
  rw [assignedRoot, Readback.physicalRead rep valid read]
  rfl

/-- On a hit, the selected child is assigned the root read from the parent.
    The caller supplies the question projected from the actual Zoltar getter. -/
theorem inheritedPublic {state : State} {storage : Storage} {parent : Universe}
    {proposal : Word} {forkQuestion : Universe → Word} {old : Outcome}
    (pre : StorageRep state storage)
    (valid : ValidInput state.tree (readRoot storage parent).toNat)
    (hit : Reads state (readRoot storage parent).toNat (forkQuestion parent).toNat
      (storedWord (some old)))
    (post : StorageRep state
      (assignRoot storage (childKey parent proposal) (readRoot storage parent))) :
    let root := readRoot storage parent
    let child := childKey parent proposal
    (∃ result, prepareTail (Readback.physicalMap Layout.fixedTree (fun _ _ _ _ => none))
      storage (readRoot storage) forkQuestion parent child proposal = some result ∧
      result.actions = [.get root (forkQuestion parent), .assignFixedRoot child root] ∧
      result.store = storage ∧ result.fixedRoots child = readRoot (assignRoot storage child root) child) ∧
    publicRead (assignRoot storage child root) child (forkQuestion parent) =
      some (Composition.publicValue (some old)) := by
  obtain ⟨result, tail, actions, atChild, sameStore, _⟩ :=
    Inv16Coordinator.inheritFix (Readback.physicalMap Layout.fixedTree (fun _ _ _ _ => none))
      storage (readRoot storage) forkQuestion parent (childKey parent proposal) proposal old
      (Readback.physicalRead pre valid hit)
  refine ⟨⟨result, tail, actions, sameStore, atChild.trans (assignedRoot _ _ _).symm⟩, ?_⟩
  simpa only [Inv16Coordinator.decodeEncoded] using! selectedReadback post valid hit

private theorem prepareMiss (map : AlreadyFixed.MapInterface Storage) (before after : Storage)
    (roots : Universe → Root) (questions : Universe → Word) (parent child : Universe)
    (proposal : Outcome) (next : Root)
    (miss : map.get before (roots parent) (questions parent) = some 0)
    (success : map.set before (roots parent) (questions parent) (encode (some proposal)) =
      some (after, next)) :
    ∃ result, prepareTail map before roots questions parent child (raw proposal) = some result ∧
      result.actions = [.get (roots parent) (questions parent),
        .set (roots parent) (questions parent) (encode (some proposal)),
        .assignFixedRoot child next] ∧
      result.fixedRoots child = next ∧ result.store = after := by
  obtain ⟨fits, encoded⟩ := Inv16Coordinator.encodedWrite proposal
  have writeCall : map.set before (roots parent) (questions parent) (raw proposal + 1) =
      some (after, next) := encoded.symm ▸ success
  refine ⟨⟨after, fun branch => if branch = child then next else roots branch, _⟩,
    ?_, rfl, ite_eq_left rfl, rfl⟩
  simp only [prepareTail, miss, ite_eq_right fits, writeCall]
  rw [encoded] <;> rfl

/-- On a miss, the selected child is assigned the root from the supplied
    successful setter. The post-assignment representation remains a premise. -/
theorem firstFix {s t : State} {before after : Storage} {parent : Universe}
    {forkQuestion : Universe → Word} {proposal : Outcome} {next : Root}
    {set : Storage → Root → Word → Word → Option (Storage × Root)}
    (valid : s.Valid) (rootValid : ValidInput s.tree (readRoot before parent).toNat)
    (pre : StorageRep s before)
    (miss : Reads s (readRoot before parent).toNat (forkQuestion parent).toNat (storedWord none))
    (write : SetNonzero s (readRoot before parent).toNat (forkQuestion parent).toNat
      (storedWord (some proposal)) t next.toNat)
    (success : set before (readRoot before parent) (forkQuestion parent) (encode (some proposal)) =
      some (after, next))
    (post : StorageRep t (assignRoot after (childKey parent (raw proposal)) next)) :
    let root := readRoot before parent
    let child := childKey parent (raw proposal)
    (∃ result, prepareTail (Readback.physicalMap Layout.fixedTree set) before
      (readRoot before) forkQuestion parent child (raw proposal) = some result ∧
      result.actions = [.get root (forkQuestion parent),
        .set root (forkQuestion parent) (encode (some proposal)), .assignFixedRoot child next] ∧
      result.store = after ∧ result.fixedRoots child = readRoot (assignRoot after child next) child) ∧
    publicRead (assignRoot after child next) child (forkQuestion parent) =
      some (Composition.publicValue (some proposal)) := by
  have guard : (Readback.physicalMap Layout.fixedTree set).get before (readRoot before parent)
      (forkQuestion parent) = some 0 := Readback.physicalRead pre rootValid miss
  let child := childKey parent (raw proposal)
  obtain ⟨result, tail, actions, selected, stored⟩ :=
    prepareMiss (Readback.physicalMap Layout.fixedTree set) before after (readRoot before)
      forkQuestion parent child proposal next guard success
  refine ⟨⟨result, tail, actions, stored, selected.trans (assignedRoot after child next).symm⟩, ?_⟩
  have facts := write.questionUpdate valid
  obtain ⟨bound, update⟩ := facts.2.2.2.1
  have read : Reads t next.toNat (forkQuestion parent).toNat (storedWord (some proposal)) :=
    ⟨bound, fun fuel enough => by
      simpa using update fuel enough (forkQuestion parent).toNat⟩
  simpa only [Inv16Coordinator.decodeEncoded] using! selectedReadback post facts.2.1 read

#print axioms currentEdges
#print axioms packedExtraction
#print axioms replaceExtract
#print axioms replaceNeighbors
#print axioms assignedRoot
#print axioms wordFrame
#print axioms branchFrame
#print axioms firstProposalPublic
#print axioms selectedReadback
#print axioms inheritedPublic
#print axioms firstFix

end Inv16FreshRoot.CoordinatorStorage
