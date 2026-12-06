import Inv16ValidPops
import Lean

set_option warningAsError true

namespace Inv16FreshRoot.QuestionMap

-- These laws are private in the checked path-composition module.
-- Resolve their kernel names in the imported Inv16PathComposition module.
private def pathLaw (name : String) : Lean.Name :=
  .str (.str (.num (.str (.str .anonymous "_private") "Inv16PathComposition") 0)
    "Inv16FreshRoot") name

local macro "cachedLookupFrame" : term => pure (Lean.mkIdent (pathLaw "lookupFrame"))
local macro "cachedRepresentsFrame" : term =>
  pure (Lean.mkIdent (pathLaw "representsFrame"))
local macro "cachedRowsFrame" : term =>
  pure (Lean.mkIdent ((pathLaw "RowsExtend").str "frame"))

structure Indices where
  lastIndex : Nat
  index : Nat → Nat

def Indices.empty : Indices := ⟨0, fun _ => 0⟩

def Indices.Valid (a : Indices) : Prop :=
  a.lastIndex < 2 ^ 64 ∧
  (∀ q, a.index q ≤ a.lastIndex) ∧
  ∀ p q, a.index p ≠ 0 → a.index p = a.index q → p = q

-- The prefix of set on the nonzero-value path, before calling tree.set.
def assignIndex (a : Indices) (id : Nat) : Option (Nat × Indices) :=
  if a.index id = 0 then do
    let fresh ← checkedIncrement a.lastIndex
    return (fresh, ⟨fresh, fun q => if q = id then fresh else a.index q⟩)
  else some (a.index id, a)

theorem indexExhausted {a : Indices} {id : Nat} (missing : a.index id = 0)
    (full : a.lastIndex = 2 ^ 64 - 1) : assignIndex a id = none := by
  simp [assignIndex, missing, checkedIncrement, full]

theorem assignIndexSpec {a b : Indices} {id key : Nat} (valid : a.Valid)
    (assigned : assignIndex a id = some (key, b)) :
    b.Valid ∧ a.lastIndex ≤ b.lastIndex ∧ key ≠ 0 ∧ b.index id = key ∧
    (∀ q, q ≠ id → b.index q = a.index q) ∧
    (∀ q, a.index q ≠ 0 → b.index q = a.index q) ∧
    (a.index id = 0 → key = a.lastIndex + 1 ∧ b.lastIndex = key) ∧
    (a.index id ≠ 0 → key = a.index id ∧ b = a) := by
  obtain ⟨width, bounded, injective⟩ := valid
  by_cases missing : a.index id = 0
  · by_cases room : a.lastIndex + 1 < 2 ^ 64
    · simp [assignIndex, missing, checkedIncrement, room] at assigned
      obtain ⟨rfl, rfl⟩ := assigned
      refine ⟨⟨room, ?_, ?_⟩, Nat.le_succ _, Nat.succ_ne_zero _, by simp,
        fun q distinct => by simp [distinct], ?_, fun _ => ⟨rfl, rfl⟩,
        fun nonzero => False.elim (nonzero missing)⟩
      · intro q
        have h := bounded q
        change (if q = id then a.lastIndex + 1 else a.index q) ≤ a.lastIndex + 1
        split
        · exact Nat.le_refl _
        · omega
      · intro p q live equal
        have bp := bounded p
        have bq := bounded q
        by_cases hp : p = id <;> by_cases hq : q = id
        · exact hp.trans hq.symm
        · simp [hp, hq] at equal
          omega
        · simp [hp, hq] at equal
          omega
        · exact injective p q (by simpa [hp] using live) (by simpa [hp, hq] using equal)
      · intro q live
        have distinct : q ≠ id := by
          intro eq
          exact live (eq.symm ▸ missing)
        simp [distinct]
    · simp [assignIndex, missing, checkedIncrement, room] at assigned
  · simp [assignIndex, missing] at assigned
    obtain ⟨rfl, rfl⟩ := assigned
    exact ⟨⟨width, bounded, injective⟩, Nat.le_refl _, missing, rfl,
      fun _ _ => rfl, fun _ _ => rfl, fun h => False.elim (missing h), fun _ => ⟨rfl, rfl⟩⟩

structure State where
  indices : Indices
  tree : DecodedStore

def State.empty : State := ⟨Indices.empty, ⟨0, fun _ => ⟨0, 0, 0, 0, 0⟩⟩⟩

-- Bound every raw key, including branch representatives. The zero-filled
-- unallocated rows also satisfy the bound, so copying a row key preserves it.
def KeyBound (s : DecodedStore) (limit : Nat) : Prop :=
  ∀ row, (s.nodes row).key ≤ limit

def State.Valid (s : State) : Prop :=
  s.indices.Valid ∧ KeyBound s.tree s.indices.lastIndex

private theorem allocateKeepsBound {s t : DecodedStore} {row : StorageNode} {n id : Nat}
    (old : KeyBound s n) (key : row.key ≤ n) (success : allocate s row = some (id, t)) :
    KeyBound t n := by
  by_cases room : s.lastId + 1 < 2 ^ 64
  · simp [allocate, checkedIncrement, room] at success
    obtain ⟨rfl, rfl⟩ := success
    intro query
    by_cases same : query = s.lastId + 1
    · simpa [same] using key
    · simpa [same] using old query
  · simp [allocate, checkedIncrement, room] at success

private theorem joinKeepsBound {s t : DecodedStore} {l r root n : Nat}
    (old : KeyBound s n) (success : joinUpdate s l r = some (root, t)) :
    KeyBound t n := by
  by_cases left : l = 0
  · simp [joinUpdate, left] at success
    obtain ⟨_, rfl⟩ := success
    exact old
  by_cases right : r = 0
  · simp [joinUpdate, left, right] at success
    obtain ⟨_, rfl⟩ := success
    exact old
  simp only [joinUpdate, ite_eq_right left, ite_eq_right right] at success
  refine allocateKeepsBound old ?_ success
  exact old l

private theorem seedKeepsBound {s t : DecodedStore} {stop key value root n : Nat}
    (old : KeyBound s n) (fits : key ≤ n)
    (success : insertAtStop s stop key value = some (root, t)) : KeyBound t n := by
  cases seed : leafUpdate s key value with
  | none => simp [insertAtStop, seed] at success
  | some result =>
    obtain ⟨fresh, middle⟩ := result
    have mid : KeyBound middle n := allocateKeepsBound old fits seed
    simp only [insertAtStop, seed] at success
    split at success
    · obtain ⟨_, rfl⟩ := Option.some.inj success
      exact mid
    · split at success <;> exact joinKeepsBound mid success

private theorem popsKeepBound {s t : DecodedStore} {start key root n : Nat}
    {path : List Nat} (old : KeyBound s n)
    (success : runPops key path (start, s) = some (root, t)) : KeyBound t n := by
  induction path generalizing start s with
  | nil =>
    obtain ⟨_, rfl⟩ := Option.some.inj success
    exact old
  | cons parent tail ih =>
    cases pop : popParent key parent (start, s) with
    | none => simp [runPops, pop] at success
    | some result =>
      obtain ⟨next, middle⟩ := result
      have mid : KeyBound middle n := by
        simp only [popParent, rebuildAncestor] at pop
        split at pop <;> exact joinKeepsBound old pop
      exact ih mid (by simpa [runPops, pop] using success)

-- A committed nonzero set consists of index selection followed by successful
-- descent, seed creation and reverse pops at that index.
inductive SetNonzero : State → Nat → Nat → Nat → State → Nat → Prop where
  | success {s t : State} {root id value new key stop seedRoot : Nat}
      {path : List Nat} {seedStore : DecodedStore} :
      value ≠ 0 →
      ValidInput s.tree root →
      assignIndex s.indices id = some (key, t.indices) →
      Descent s.tree key root path stop →
      insertAtStop s.tree stop key value = some (seedRoot, seedStore) →
      runPops key path.reverse (seedRoot, seedStore) = some (new, t.tree) →
      SetNonzero s root id value t new

theorem SetNonzero.preservesValid {s t : State} {root id value new : Nat}
    (step : SetNonzero s root id value t new) (valid : s.Valid) :
    t.Valid ∧ s.indices.lastIndex ≤ t.indices.lastIndex ∧
      ∀ q, s.indices.index q ≠ 0 → t.indices.index q = s.indices.index q := by
  cases step with
  | success _ _ assigned _ seed pops =>
    obtain ⟨indices, monotone, _, target, _, permanent, _, _⟩ :=
      assignIndexSpec valid.1 assigned
    have old : KeyBound s.tree t.indices.lastIndex := fun row =>
      Nat.le_trans (valid.2 row) monotone
    have keyFits := indices.2.1 id
    rw [target] at keyFits
    exact ⟨⟨indices, popsKeepBound (seedKeepsBound old keyFits seed) pops⟩, monotone, permanent⟩

inductive History (s : State) : State → Prop where
  | refl : History s s
  | snoc {t u : State} {root id value new : Nat} :
      History s t → SetNonzero t root id value u new → History s u

theorem History.preserves {s t : State} (h : History s t) (valid : s.Valid) :
    t.Valid ∧ s.indices.lastIndex ≤ t.indices.lastIndex ∧
      ∀ q, s.indices.index q ≠ 0 → t.indices.index q = s.indices.index q := by
  induction h with
  | refl => exact ⟨valid, Nat.le_refl _, fun _ _ => rfl⟩
  | snoc _ step ih =>
    obtain ⟨afterValid, monotone, permanent⟩ := step.preservesValid ih.1
    refine ⟨afterValid, Nat.le_trans ih.2.1 monotone, ?_⟩
    intro q live
    have prior := ih.2.2 q live
    exact (permanent q (by simpa [prior] using live)).trans prior

theorem initializedHistoryValid {s : State} (h : History State.empty s) : s.Valid :=
  (h.preserves (by exact ⟨⟨by decide, fun _ => Nat.le_refl _,
    fun _ _ live _ => False.elim (live rfl)⟩, fun _ => Nat.le_refl _⟩)).1

-- Pointwise interpretation of a snapshot in the decoded model.
def questionValue (s : State) (root fuel id : Nat) : Option Nat :=
  if s.indices.index id = 0 then some 0
  else lookup (allocatedPrefix s.tree) (s.indices.index id) fuel root

private theorem reachableKeyBound {s : DecodedStore} {root key limit : Nat}
    (bounded : KeyBound s limit) (reaches : ReachableKey (allocatedPrefix s) root key) :
    key ≤ limit := by
  induction reaches with
  | @leaf id key value _ read =>
    by_cases live : 0 < id ∧ id ≤ s.lastId
    · have decoded : (s.nodes id).decode = .leaf key value := by
        simpa [allocatedPrefix, live] using read
      unfold StorageNode.decode at decoded
      split at decoded
      · cases decoded
        exact bounded id
      · cases decoded
    · simp [allocatedPrefix, live] at read
  | left _ _ _ ih => exact ih
  | right _ _ _ ih => exact ih

theorem SetNonzero.questionUpdate {s t : State} {root id value new : Nat}
    (step : SetNonzero s root id value t new) (valid : s.Valid) :
    t.Valid ∧ ValidInput t.tree new ∧ RowsExtend s.tree t.tree ∧
    (∃ bound, ∀ fuel, bound ≤ fuel → ∀ q,
      questionValue t new fuel q =
        if q = id then some value else questionValue s root fuel q) ∧
    (∀ old tree, Represents (allocatedPrefix s.tree) old tree →
      ∀ fuel, tree.height ≤ fuel → ∀ q,
        questionValue t old fuel q = questionValue s old fuel q) := by
  have afterValid := (step.preservesValid valid).1
  cases step with
  | success _ rootValid assigned descent seed pops =>
    rename_i key stop seedRoot path seedStore nonzero
    obtain ⟨indexValid, _, keyLive, target, unrelated, _, fresh, reused⟩ :=
      assignIndexSpec valid.1 assigned
    have indexedBound := indexValid.2.1 id
    rw [target] at indexedBound
    have keyWidth : key < 2 ^ 256 := by
      have width := indexValid.1
      omega
    obtain ⟨rows, _, _, _, bound, update⟩ :=
      validInputReversePopsChange rootValid keyWidth descent seed pops
    obtain ⟨_, _, completed⟩ :=
      validInputDischargesReversePops rootValid keyWidth descent seed
    obtain ⟨_, rep, bit, newValid, _⟩ := completed new t.tree pops
    have frame : FreshExtension (allocatedPrefix s.tree) (allocatedPrefix t.tree) :=
      cachedRowsFrame rows
    refine ⟨afterValid, .inr ⟨rep, bit, newValid⟩, rows, ⟨bound, ?_⟩, ?_⟩
    · intro fuel enough q
      by_cases same : q = id
      · subst q
        simpa [questionValue, target, keyLive] using (update fuel enough).2 key
      · have kept := unrelated q same
        by_cases missing : s.indices.index q = 0
        · simp [questionValue, same, kept, missing]
        · have distinct : s.indices.index q ≠ key := by
            intro eq
            apply same
            exact indexValid.2.2 q id (by simpa [kept] using missing)
              (by simpa [kept, target] using eq)
          simpa [questionValue, same, kept, missing, distinct] using
            (update fuel enough).2 (s.indices.index q)
    · intro old tree oldRep fuel enough q
      by_cases same : q = id
      · subst q
        have kept := cachedLookupFrame frame oldRep key (extra := 0) enough
        by_cases missing : s.indices.index id = 0
        · have absent : ¬ ReachableKey (allocatedPrefix s.tree) old key := by
            intro reaches
            have bounded := reachableKeyBound valid.2 reaches
            have successor := (fresh missing).1
            omega
          simpa [questionValue, target, keyLive, missing] using kept.1.trans (kept.2 absent)
        · have oldKey := reused missing
          simpa [questionValue, target, keyLive, missing, oldKey.1] using kept.1
      · have unchanged := unrelated q same
        by_cases missing : s.indices.index q = 0
        · simp [questionValue, unchanged, missing]
        · simpa [questionValue, unchanged, missing] using
            (cachedLookupFrame frame oldRep (s.indices.index q) (extra := 0) enough).1

-- An old root remains interpretable after any later sequence of writes,
-- even when an ID queried at that root only acquires its index later.
theorem History.preservesSnapshot {s t : State} (h : History s t) (valid : s.Valid)
    {root : Nat} {tree : Tree} (old : Represents (allocatedPrefix s.tree) root tree)
    {fuel : Nat} (enough : tree.height ≤ fuel) :
    Represents (allocatedPrefix t.tree) root tree ∧
    ∀ q, questionValue t root fuel q = questionValue s root fuel q := by
  induction h with
  | refl => exact ⟨old, fun _ => rfl⟩
  | snoc prior step ih =>
    obtain ⟨_, _, rows, _, stable⟩ := step.questionUpdate (prior.preserves valid).1
    have kept := cachedRepresentsFrame (cachedRowsFrame rows) ih.1
    exact ⟨kept, fun q => (stable root tree ih.1 fuel enough q).trans (ih.2 q)⟩

#print axioms indexExhausted
#print axioms assignIndexSpec
#print axioms initializedHistoryValid
#print axioms History.preserves
#print axioms SetNonzero.questionUpdate
#print axioms History.preservesSnapshot

end Inv16FreshRoot.QuestionMap
