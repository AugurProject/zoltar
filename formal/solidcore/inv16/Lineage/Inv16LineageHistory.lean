import Inv16QuestionMapNonzero
import Inv16Tree

set_option warningAsError true

namespace Inv16FreshRoot.Lineage

open QuestionMap

/-- Outcome codes whose checked successor fits in the stored word. -/
abbrev Outcome := { n : Nat // n < 2 ^ 256 - 1 }

def invalid : Outcome := ⟨0, by decide⟩

def storedWord : Option Outcome → Nat
  | none => 0
  | some outcome => outcome.val + 1

def decodeWord (word : Nat) : Option Outcome :=
  if fits : word ≠ 0 ∧ word < 2 ^ 256 then
    some ⟨word - 1, by omega⟩
  else none

theorem decodeStoredWord (outcome : Option Outcome) :
    decodeWord (storedWord outcome) = outcome := by
  cases outcome with
  | none => rfl
  | some o =>
    have fits : o.val + 1 ≠ 0 ∧ o.val + 1 < 2 ^ 256 := by
      have := o.property
      omega
    simp [storedWord, decodeWord, fits]

abbrev Edge := Nat × Outcome

def firstProposal (q : Nat) : List Edge → Option Outcome
  | [] => none
  | edge :: tail => if q = edge.1 then some edge.2 else firstProposal q tail

/-- Some zero denotes absence. The outer Option of questionValue describes
    lookup failure and is kept separate from the decoded outcome. -/
def Reads (s : State) (root q word : Nat) : Prop :=
  ∃ bound, ∀ fuel, bound ≤ fuel → questionValue s root fuel q = some word

theorem Reads.unique {s : State} {root q a b : Nat}
    (left : Reads s root q a) (right : Reads s root q b) : a = b := by
  obtain ⟨l, hl⟩ := left
  obtain ⟨r, hr⟩ := right
  exact Option.some.inj ((hl (max l r) (Nat.le_max_left ..)).symm.trans
    (hr (max l r) (Nat.le_max_right ..)))

theorem emptyRootReads (s : State) (q : Nat) : Reads s 0 q 0 := by
  refine ⟨0, ?_⟩
  intro fuel _
  cases fuel <;> simp [questionValue, lookup]

/-- A fresh child takes the root selected by the reached coordinator tail. -/
inductive Prepare : State → Nat → Edge → State → Nat → Prop where
  | set {s t root q outcome new} :
      Reads s root q 0 →
      SetNonzero s root q (storedWord (some outcome)) t new →
      Prepare s root (q, outcome) t new
  | inherit {s root q outcome word} :
      Reads s root q word → word ≠ 0 → Prepare s root (q, outcome) s root

/-- A lineage can be interleaved with other committed map writes. Such a
    write changes the shared store without replacing this lineage's tip. -/
inductive Path : State → Nat → List Edge → State → Nat → Prop where
  | nil : Path s root [] s root
  | advance : Prepare s root edge t next → Path t next edges u tip →
      Path s root (edge :: edges) u tip
  | interleave : History s t → Path t root edges u tip → Path s root edges u tip

private theorem representsOfBelow {s ceiling root tree}
    (rep : RepresentsBelow s ceiling root tree) : Represents (allocatedPrefix s) root tree := by
  have live : ∀ {id node}, allocatedPrefix s id = some node → id ≠ 0 := by
    intro id node read eq
    subst id
    simp [allocatedPrefix] at read
  induction rep with
  | empty => exact .empty
  | leaf read => exact .leaf (live read) read
  | branch pos _ read _ _ left right => exact .branch (live read) pos read left right

theorem readAcrossHistory {s t : State} {root q word : Nat} {tree : Tree}
    (history : QuestionMap.History s t) (valid : s.Valid)
    (rep : Represents (allocatedPrefix s.tree) root tree) (read : Reads s root q word) :
    Reads t root q word := by
  obtain ⟨bound, h⟩ := read
  refine ⟨max bound tree.height, ?_⟩
  intro fuel enough
  rw [(history.preservesSnapshot valid rep (Nat.le_trans (Nat.le_max_right ..) enough)).2 q]
  exact h fuel (Nat.le_trans (Nat.le_max_left ..) enough)

theorem Prepare.fixedUsesParent {s t : State} {root next q word : Nat} {outcome : Outcome}
    (prepare : Prepare s root (q, outcome) t next)
    (read : Reads s root q word) (fixed : word ≠ 0) : t = s ∧ next = root := by
  cases prepare with
  | set absent _ => exact False.elim (fixed (read.unique absent))
  | inherit => exact ⟨rfl, rfl⟩

private theorem Prepare.readStep {s t : State} {root next q : Nat} {edge : Edge}
    {old : Option Outcome} {tree : Tree}
    (prepare : Prepare s root edge t next) (valid : s.Valid)
    (rep : Represents (allocatedPrefix s.tree) root tree)
    (read : Reads s root q (storedWord old)) :
    t.Valid ∧ (∃ nextTree, Represents (allocatedPrefix t.tree) next nextTree) ∧
      Reads t next q (storedWord (old.or (firstProposal q [edge]))) := by
  cases prepare with
  | @set t root id outcome next absent updateStep =>
    obtain ⟨valid', rootValid, _, ⟨updateBound, update⟩, _⟩ := updateStep.questionUpdate valid
    obtain ⟨nextTree, below⟩ := rootValid.representsBelow
    refine ⟨valid', ⟨nextTree, representsOfBelow below⟩, ?_⟩
    have original := read
    obtain ⟨readBound, prior⟩ := read
    refine ⟨max updateBound readBound, ?_⟩
    intro fuel enough
    rw [update fuel (Nat.le_trans (Nat.le_max_left ..) enough) q]
    by_cases same : q = id
    · subst q
      cases old with
      | none => simp [firstProposal]
      | some o =>
        have zero := original.unique absent
        simp [storedWord] at zero
    · simp [firstProposal, same, prior fuel (Nat.le_trans (Nat.le_max_right ..) enough)]
  | @inherit root id outcome word hit nonzero =>
    refine ⟨valid, ⟨tree, rep⟩, ?_⟩
    by_cases same : q = id
    · subst q
      cases old with
      | none => exact False.elim (nonzero (hit.unique read))
      | some o => simpa [firstProposal] using read
    · simpa [firstProposal, same] using read

theorem Path.firstWrite {s t : State} {root tip q : Nat} {edges : List Edge}
    {old : Option Outcome} (path : Path s root edges t tip) (valid : s.Valid)
    (represented : ∃ tree, Represents (allocatedPrefix s.tree) root tree)
    (read : Reads s root q (storedWord old)) :
    t.Valid ∧ (∃ tree, Represents (allocatedPrefix t.tree) tip tree) ∧
      Reads t tip q (storedWord (old.or (firstProposal q edges))) := by
  induction path generalizing old with
  | nil =>
    exact ⟨valid, represented, by cases old <;> simpa [firstProposal] using read⟩
  | @advance s root edge t next edges u tip prepare _ ih =>
    obtain ⟨tree, rep⟩ := represented
    obtain ⟨valid', rep', read'⟩ := prepare.readStep valid rep read
    have result := ih valid' rep' read'
    cases old <;> by_cases same : q = edge.1 <;> simpa [firstProposal, same] using result
  | interleave history _ ih =>
    obtain ⟨tree, rep⟩ := represented
    obtain ⟨kept, _⟩ := history.preservesSnapshot valid rep (Nat.le_refl tree.height)
    exact ih (history.preserves valid).1 ⟨tree, kept⟩ (readAcrossHistory history valid rep read)

theorem Path.firstWriteFromValid {s t : State} {root tip q : Nat} {edges : List Edge}
    {old : Option Outcome} (path : Path s root edges t tip) (valid : s.Valid)
    (rootValid : ValidInput s.tree root) (read : Reads s root q (storedWord old)) :
    t.Valid ∧ (∃ tree, Represents (allocatedPrefix t.tree) tip tree) ∧
      Reads t tip q (storedWord (old.or (firstProposal q edges))) := by
  obtain ⟨_, rep⟩ := rootValid.representsBelow
  exact path.firstWrite valid ⟨_, representsOfBelow rep⟩ read

end Inv16FreshRoot.Lineage
