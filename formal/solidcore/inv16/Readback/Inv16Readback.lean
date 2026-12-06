import Inv16Getter
import Inv16Composition

set_option warningAsError true

namespace Inv16FreshRoot.Readback

open QuestionMap Lineage
open AlreadyFixed (Action MapInterface Root Universe Word prepareTail)
open Inv16Coordinator (encode raw inheritedFixedOutcome)

structure StorageRep (state : State) (storage : Getter.Storage) (base : Word) : Prop where
  tree : Getter.TreeStorageRep state.tree storage (base + Getter.Layout.tree)
  index : ∀ q : Word, state.indices.index q.toNat = (Getter.readIndex storage base q).toNat

private theorem patriciaHeight {store : Store} {id key bit : Nat}
    (valid : ValidPatricia store id key bit) :
    ∃ shape, Represents store id shape ∧ shape.height ≤ bit + 1 ∧ bit ≤ 256 := by
  induction valid with
  | leaf nz read _ => exact ⟨.leaf, .leaf nz read, by decide, by decide⟩
  | branch nz read _ _ lb rb _ _ _ width il ir =>
    obtain ⟨left, leftRep, leftHeight, _⟩ := il
    obtain ⟨right, rightRep, rightHeight, _⟩ := ir
    exact ⟨.branch left right, .branch nz (by omega) read leftRep rightRep,
      by simp only [Tree.height]; omega, by omega⟩

theorem representedHeight {state : DecodedStore} {root : Nat} (valid : ValidInput state root) :
    ∃ shape, Represents (allocatedPrefix state) root shape ∧ shape.height ≤ 257 := by
  rcases valid with rfl | ⟨_, _, patricia⟩
  · exact ⟨.empty, .empty, by decide⟩
  · obtain ⟨shape, rep, height, width⟩ := patriciaHeight patricia
    exact ⟨shape, rep, by omega⟩

private theorem runTree_more {storage : Getter.Storage} {base key word : Word}
    {fuel : Nat} {root : Root}
    (run : Getter.runTree storage base key fuel root = some word) (extra : Nat) :
    Getter.runTree storage base key (fuel + extra) root = some word := by
  induction fuel generalizing root with
  | zero =>
    by_cases zero : root = 0
    · subst root
      cases extra <;> simpa [Getter.runTree] using run
    · simp only [Getter.runTree, ite_eq_right zero] at run
      contradiction
  | succ fuel ih =>
    rw [Nat.succ_add]
    by_cases zero : root = 0
    · simpa [Getter.runTree, zero] using run
    · by_cases leaf : (Getter.readRow storage base root).bit = 0
      · simpa [Getter.runTree, zero, leaf] using run
      · simp only [Getter.runTree, ite_eq_right zero, ite_eq_right leaf] at run ⊢
        exact ih run

private theorem runQuestion_more {storage : Getter.Storage} {base q word : Word}
    {fuel : Nat} {root : Root}
    (run : Getter.runQuestion storage base q fuel root = some word) (extra : Nat) :
    Getter.runQuestion storage base q (fuel + extra) root = some word := by
  by_cases missing : Getter.readIndex storage base q = 0
  · simpa only [Getter.runQuestion, ite_eq_left missing] using run
  · simp only [Getter.runQuestion, ite_eq_right missing] at run ⊢
    exact runTree_more run extra

/-- The coordinator's physical getter uses the question-map storage reference.
    The setter remains the supplied implementation. -/
def physicalMap (base : Word) (set : Getter.Storage → Root → Word → Word →
    Option (Getter.Storage × Root)) : MapInterface Getter.Storage :=
  ⟨fun storage root question => Getter.runQuestion storage base question 257 root, set⟩

theorem physicalRead {s : State} {storage : Getter.Storage} {base q : Word} {root : Root}
    {value : Option Outcome}
    (rep : StorageRep s storage base) (valid : ValidInput s.tree root.toNat)
    (read : Reads s root.toNat q.toNat (storedWord value)) :
    Getter.runQuestion storage base q 257 root = some (encode value) := by
  obtain ⟨shape, represented, height⟩ := representedHeight valid
  obtain ⟨word, run, _⟩ := Getter.questionAgreement rep.tree (rep.index q) represented height
  obtain ⟨bound, reads⟩ := read
  let extra := bound - 257
  have enough : bound ≤ 257 + extra := by dsimp [extra]; omega
  obtain ⟨later, laterRun, laterRead⟩ := Getter.questionAgreement rep.tree (rep.index q)
    represented (fuel := 257 + extra) (by omega)
  have same := Option.some.inj ((runQuestion_more run extra).symm.trans laterRun)
  have encoded : later.toNat = storedWord value :=
    Option.some.inj (laterRead.symm.trans (reads _ enough))
  have wordEq : later = encode value := by
    change later = BitVec.ofNat 256 (storedWord value)
    rw [← encoded]
    simp
  simpa only [same, wordEq] using run

private theorem modelRead {s : State} {root : Root} {q : Word} {value : Option Outcome}
    (read : Reads s root.toNat q.toNat (storedWord value)) :
    Composition.get s root q = some (encode value) := by
  classical
  have fits : storedWord value < 2 ^ 256 := by
    cases value with
    | none => decide
    | some outcome => exact FirstWrite.encodedInRange outcome
  have found : ∃ w, Reads s root.toNat q.toNat w ∧ w < 2 ^ 256 := ⟨_, read, fits⟩
  unfold Composition.get
  rw [dite_eq_left found, found.choose_spec.1.unique read]
  rfl

theorem firstProposalPublic {s t : State} {tip : Nat} {edges : List Edge}
    (history : History State.empty s) (path : Path s 0 edges t tip) :
    Composition.CheckedPath s 0 edges t tip ∧ ValidInput t.tree tip ∧ tip < 2 ^ 64 ∧
      ∀ (storage : Getter.Storage) (base : Word)
        (set : Getter.Storage → Root → Word → Word → Option (Getter.Storage × Root))
        (roots : Universe → Root) (u : Universe) (q : Word),
        StorageRep t storage base → (roots u).toNat = tip →
        inheritedFixedOutcome (physicalMap base set) storage roots u q =
          some (Composition.publicValue (firstProposal q.toNat edges)) := by
  obtain ⟨checked, valid, fits, observe⟩ := Composition.firstProposalPublic history path
  refine ⟨checked, valid, fits, ?_⟩
  intro storage base set roots u q rep atRoot
  let model : MapInterface State := ⟨Composition.get, fun _ _ _ _ => none⟩
  let value := firstProposal q.toNat edges
  have read : Reads t (roots u).toNat q.toNat (storedWord value) := by
    rw [atRoot]
    exact decodedCatalogue.1 history path
  have physical := physicalRead rep (atRoot ▸ valid) read
  have sameGet : (physicalMap base set).get storage (roots u) q = model.get t (roots u) q :=
    physical.trans (modelRead read).symm
  simpa only [inheritedFixedOutcome, sameGet] using observe model roots u q rfl atRoot

private theorem validAfterPath {s t : State} {root tip : Nat} {edges : List Edge}
    (path : Path s root edges t tip) (valid : s.Valid) (rootValid : ValidInput s.tree root) :
    t.Valid ∧ ValidInput t.tree tip := by
  induction path with
  | nil => exact ⟨valid, rootValid⟩
  | advance step _ ih =>
    cases step with
    | set _ write =>
      have facts := write.questionUpdate valid
      exact ih facts.1 facts.2.1
    | inherit => exact ih valid rootValid
  | interleave history _ ih =>
    exact ih (history.preserves valid).1 (Composition.historyValidInput history valid rootValid)

/-- The physical guard sees a hit and the same physical store is used for
    the public read at the child. No successful setter premise is needed here. -/
theorem inheritedPublic {s t u : State} {root tip next : Nat} {edges : List Edge}
    {old proposal : Outcome} {roots : Universe → Root} {questions : Universe → Word}
    {parent child : Universe} {storage : Getter.Storage} {base : Word}
    {set : Getter.Storage → Root → Word → Word → Option (Getter.Storage × Root)}
    (history : History State.empty s) (rootValid : ValidInput s.tree root)
    (fixed : Reads s root (questions parent).toNat (storedWord (some old)))
    (path : Path s root edges t tip)
    (step : Prepare t tip ((questions parent).toNat, proposal) u next)
    (atRoot : (roots parent).toNat = tip) (rep : StorageRep t storage base) :
    u = t ∧ next = tip ∧ Composition.Selected t u roots questions parent child next proposal (some old) ∧
    ∃ result, prepareTail (physicalMap base set) storage roots questions parent child
        (raw proposal) = some result ∧
      result.actions = [.get (roots parent) (questions parent),
        .assignFixedRoot child (roots parent)] ∧
      result.fixedRoots child = roots parent ∧ result.store = storage ∧
      inheritedFixedOutcome (physicalMap base set) result.store result.fixedRoots child
        (questions parent) = some (Composition.publicValue (some old)) := by
  obtain ⟨sameStore, sameRoot, selected⟩ :=
    Composition.inheritedPublic (child := child) history rootValid fixed path step atRoot
  have read := (decodedCatalogue.2.1 history rootValid fixed path step).2.2
  have valid := (validAfterPath path (initializedHistoryValid history) rootValid).2
  have hit := physicalRead rep (root := roots parent) (q := questions parent)
    (value := some old) (atRoot ▸ valid) (by simpa only [sameStore, sameRoot, atRoot] using read)
  exact ⟨sameStore, sameRoot, selected,
    Inv16Coordinator.inheritFix (physicalMap base set) storage roots questions parent child
      (raw proposal) old hit⟩

/-- First-write guard and readback use the physical getter. The abstract write
    establishes the new value and root validity; the successful physical setter
    call and representation of its resulting storage remain premises. -/
theorem firstFix {s t : State} {before after : Getter.Storage} {base : Word}
    {roots : Universe → Root} {questions : Universe → Word} {parent child : Universe}
    {proposal : Outcome} {next : Root}
    {set : Getter.Storage → Root → Word → Word → Option (Getter.Storage × Root)}
    (valid : s.Valid) (rootValid : ValidInput s.tree (roots parent).toNat)
    (pre : StorageRep s before base) (post : StorageRep t after base)
    (miss : Reads s (roots parent).toNat (questions parent).toNat (storedWord none))
    (write : SetNonzero s (roots parent).toNat (questions parent).toNat
      (storedWord (some proposal)) t next.toNat)
    (success : set before (roots parent) (questions parent) (encode (some proposal)) =
      some (after, next)) :
    ∃ result, prepareTail (physicalMap base set) before roots questions parent child
        (raw proposal) = some result ∧
      result.actions = [.get (roots parent) (questions parent),
        .set (roots parent) (questions parent) (encode (some proposal)),
        .assignFixedRoot child next] ∧
      result.fixedRoots child = next ∧ result.store = after ∧
      inheritedFixedOutcome (physicalMap base set) result.store result.fixedRoots child
        (questions parent) = some (Composition.publicValue (some proposal)) := by
  have facts := write.questionUpdate valid
  obtain ⟨bound, update⟩ := facts.2.2.2.1
  have read : Reads t next.toNat (questions parent).toNat (storedWord (some proposal)) :=
    ⟨bound, fun fuel enough => by simpa using update fuel enough (questions parent).toNat⟩
  exact Inv16Coordinator.firstFix (physicalMap base set) before after roots questions parent child
    proposal next (physicalRead pre rootValid miss) success (physicalRead post facts.2.1 read)

#print axioms representedHeight
#print axioms physicalRead
#print axioms firstProposalPublic
#print axioms inheritedPublic
#print axioms firstFix

end Inv16FreshRoot.Readback
