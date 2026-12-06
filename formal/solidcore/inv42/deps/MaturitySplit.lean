import MaturityMismatch
import MaturityCollapse
import Std.Tactic.BVDecide

namespace MaturitySplit

open MaturityLeaf MaturityPrefix MaturityMismatch MaturityCollapse

def splitLevel (representative key : Key) : Nat :=
  (representative ^^^ key).toNat.log2 / 2 + 1

private theorem shift_eq_iff (a b : Key) (n : Nat) :
    (a ^^^ b).toNat >>> n = 0 ↔ a.toNat >>> n = b.toNat >>> n := by
  rw [BitVec.toNat_xor, Nat.shiftRight_xor_distrib]
  simp

theorem split_geometry (representative key : Key) (level : Nat)
    (mismatch : (representative ^^^ key).toNat >>> (2 * level) ≠ 0) :
    let split := splitLevel representative key
    level < split ∧ split ≤ 24 ∧
      high representative split = high key split ∧
      radixDigit representative split ≠ radixDigit key split ∧
      (radixDigit representative split < radixDigit key split ↔ representative < key) ∧
      (radixDigit key split < radixDigit representative split ↔ key < representative) := by
  let diff := (representative ^^^ key).toNat
  let split := splitLevel representative key
  have nonzero : diff ≠ 0 := by
    intro h
    exact mismatch (by simp [show (representative ^^^ key).toNat = 0 from h])
  have threshold (n : Nat) : diff >>> n = 0 ↔ diff.log2 < n := by
    rw [Nat.shiftRight_eq_div_pow, Nat.div_eq_zero_iff, Nat.log2_lt nonzero]
    simp
  have mismatchBit := mt (threshold (2 * level)).mpr mismatch
  have topBit := (Nat.log2_lt nonzero).mpr (representative ^^^ key).isLt
  have splitDef : split = diff.log2 / 2 + 1 := rfl
  have atSplit : diff.log2 < 2 * split := by omega
  have belowSplit : ¬ diff.log2 < 2 * (split - 1) := by omega
  have matched : high representative split = high key split :=
    (shift_eq_iff _ _ _).mp ((threshold _).mpr atSplit)
  have different : radixDigit representative split ≠ radixDigit key split := by
    intro same
    have low : high representative (split - 1) = high key (split - 1) := by
      rw [parent_slot _ split (by omega), parent_slot _ split (by omega), matched, same]
    exact belowSplit ((threshold _).mp ((shift_eq_iff _ _ _).mpr low))
  have digitOrder (a b : Key) (common : high a split = high b split)
      (distinct : radixDigit a split ≠ radixDigit b split) :
      radixDigit a split < radixDigit b split ↔ a < b := by
    constructor
    · exact key_lt_of_digit_lt a b split (by omega) common
    · intro lt
      by_contra! h
      have reverse : radixDigit b split < radixDigit a split := by omega
      exact (BitVec.not_lt.mpr (BitVec.le_of_lt
        (key_lt_of_digit_lt b a split (by omega) common.symm reverse))) lt
  exact ⟨by omega, by omega, matched, different,
    digitOrder _ _ matched different, digitOrder _ _ matched.symm different.symm⟩

def splitSlot (root leaf : Id) (representative key : Key) (i : Nat) : Id :=
  let split := splitLevel representative key
  if i = radixDigit representative split then root
  else if i = radixDigit key split then leaf else 0

def splitChildren (root leaf : Id) (representative key : Key) : Word :=
  let split := splitLevel representative key
  (root.setWidth 256 <<< (48 * radixDigit representative split)) |||
    (leaf.setWidth 256 <<< (48 * radixDigit key split))

private theorem extractTwoSlots (root leaf : Id) (r k i : Nat)
    (hr : r < 4) (hk : k < 4) (hi : i < 4) (distinct : r ≠ k) :
    slotAt ((root.setWidth 256 <<< (48 * r)) ||| (leaf.setWidth 256 <<< (48 * k))) i =
      (if i = r then root else if i = k then leaf else 0) := by
  rw [slotAt_node (⟨(root.setWidth 256 <<< (48 * r)) ||| (leaf.setWidth 256 <<< (48 * k)), zero⟩ : Node)]
  have rCases : r = 0 ∨ r = 1 ∨ r = 2 ∨ r = 3 := by omega
  have kCases : k = 0 ∨ k = 1 ∨ k = 2 ∨ k = 3 := by omega
  have iCases : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 := by omega
  rcases rCases with rfl | rfl | rfl | rfl <;>
    rcases kCases with rfl | rfl | rfl | rfl <;>
    rcases iCases with rfl | rfl | rfl | rfl <;>
    simp_all [child] <;> bv_decide

theorem packed_split_slots (root leaf : Id) (representative key : Key) (level i : Nat)
    (mismatch : (representative ^^^ key).toNat >>> (2 * level) ≠ 0) (valid : i < 4) :
    slotAt (splitChildren root leaf representative key) i =
      splitSlot root leaf representative key i :=
  extractTwoSlots root leaf _ _ i (radixDigit_lt ..) (radixDigit_lt ..) valid
    (split_geometry representative key level mismatch).2.2.2.1

def inclusive (entries : List Entry) (cutoff : Key) : Amounts :=
  sum (through entries cutoff)

private theorem inclusive_all (entries : List Entry) (cutoff : Key)
    (included : ∀ e ∈ entries, e.deadline ≤ cutoff) :
    inclusive entries cutoff = sum entries := by
  unfold inclusive through
  congr 1
  apply List.filter_eq_self.mpr
  simpa using included

private theorem inclusive_none (entries : List Entry) (cutoff : Key)
    (excluded : ∀ e ∈ entries, cutoff < e.deadline) :
    inclusive entries cutoff = zero := by
  unfold inclusive through
  rw [List.filter_eq_nil_iff.mpr]
  · rfl
  · intro e mem
    simpa using BitVec.not_le.mpr (excluded e mem)

/-- Local split result. The store is read after allocation, so the retained root
is represented by its original entries in this store. The continuation premise
is the prefix specification for this retained subtree. -/
theorem split_prefix (s : Store) (root leaf : Id) (entries : List Entry)
    (key cutoff : Key) (acc delta : Amounts)
    (continuation : Store → Id → Key → Amounts)
    (oldLive : root ≠ 0) (repr : Represents s root entries)
    (mismatch : ((s.nodes root).key ^^^ key).toNat >>> (2 * (s.nodes root).level.toNat) ≠ 0)
    (empty : (s.nodes 0).amounts = zero)
    (emptyPrefix : continuation s 0 cutoff = zero)
    (oldPrefix : ∀ c, continuation s root c = inclusive entries c)
    (leafCache : (s.nodes leaf).amounts = delta)
    (leafPrefix : continuation s leaf cutoff = if key ≤ cutoff then delta else zero) :
    parentPrefix s (splitSlot root leaf (s.nodes root).key key) (s.nodes root).key cutoff
        (splitLevel (s.nodes root).key key) acc continuation =
      (acc.plus (inclusive entries cutoff)).plus (if key ≤ cutoff then delta else zero) := by
  let rep := (s.nodes root).key
  let level := splitLevel rep key
  let keep := radixDigit rep level
  let added := radixDigit key level
  let old : Nat → Id := fun i => if i = keep then root else 0
  let slots := splitSlot root leaf rep key
  obtain ⟨lower, _, common, distinct, _, _⟩ :=
    split_geometry rep key (s.nodes root).level.toNat mismatch
  have pos : 0 < level := by omega
  have keepValid := radixDigit_lt rep level
  have oldKeep : old keep = root := ite_eq_left rfl
  have oldAdded : old added = 0 := ite_eq_right distinct.symm
  have addedSlot : slots added = leaf := by
    change (if added = keep then root else if added = added then leaf else 0) = leaf
    rw [ite_eq_right distinct.symm, ite_eq_left rfl]
  have frame (i : Nat) (ne : i ≠ added) : slots i = old i := by
    change (if i = keep then root else if i = added then leaf else 0) = _
    rw [ite_eq_right ne]
  have placement (e : Entry) (member : e ∈ entries) :
      high e.deadline level = high rep level ∧ radixDigit e.deadline level = keep :=
    child_entry_slot s root entries repr rep level keep keepValid oldLive lower
      (parent_slot rep level pos) e member
  have bounds : SlotBounds s (old keep) rep level keep continuation := by
    rw [oldKeep]
    constructor
    · intro c below
      rw [oldPrefix, inclusive_none]
      exact fun e mem => below e.deadline (placement e mem).1 (placement e mem).2
    · intro c above
      rw [oldPrefix, repr.cached oldLive, inclusive_all]
      exact fun e mem => above e.deadline (placement e mem).1 (placement e mem).2
  have singleton := singleton_prefix s old rep cutoff level keep acc continuation
    pos keepValid (fun i _ ne => ite_eq_right ne) empty emptyPrefix bounds
  have lifted := parent_prefix_delta s s old slots rep key cutoff level acc delta continuation
    pos common.symm (fun i _ ne => by rw [frame i ne])
    (fun i _ ne => by rw [frame i ne])
    (by change (s.nodes (slots added)).amounts = (s.nodes (old added)).amounts.plus delta
        rw [addedSlot, oldAdded, leafCache, empty, plus_comm, plus_zero])
    (by
      dsimp only
      intro _
      change continuation s (slots added) cutoff = (continuation s (old added) cutoff).plus _
      rw [addedSlot, oldAdded, leafPrefix, emptyPrefix, plus_comm, plus_zero])
  rw [singleton, oldKeep, oldPrefix] at lifted
  exact lifted

/-- The guard also certifies freshness with respect to the retained subtree. -/
theorem split_key_fresh (s : Store) (root : Id) (entries : List Entry) (key : Key)
    (live : root ≠ 0) (repr : Represents s root entries)
    (mismatch : ((s.nodes root).key ^^^ key).toNat >>> (2 * (s.nodes root).level.toNat) ≠ 0) :
    ∀ e ∈ entries, e.deadline ≠ key := by
  let rep := (s.nodes root).key
  let level := splitLevel rep key
  obtain ⟨lower, _, _, distinct, _, _⟩ :=
    split_geometry rep key (s.nodes root).level.toNat mismatch
  intro e mem same
  have placement := child_entry_slot s root entries repr rep level (radixDigit rep level)
    (radixDigit_lt ..) live lower (parent_slot rep level (by omega)) e mem
  rw [same] at placement
  exact distinct placement.2.symm

/-- Connect the local split specification to both reached prefix arms.
The builder interface supplies the new node fields and the already established
continuation supplies the retained subtree's prefix. -/
theorem built_split_prefix (s : Store) (root leaf out : Id) (entries : List Entry)
    (key cutoff : Key) (acc delta : Amounts)
    (continuation : Store → Id → Key → Amounts)
    (oldLive : root ≠ 0) (outLive : out ≠ 0#48) (repr : Represents s root entries)
    (mismatch : ((s.nodes root).key ^^^ key).toNat >>> (2 * (s.nodes root).level.toNat) ≠ 0)
    (empty : (s.nodes 0).amounts = zero)
    (emptyPrefix : continuation s 0 cutoff = zero)
    (oldPrefix : ∀ c, continuation s root c = inclusive entries c)
    (leafCache : (s.nodes leaf).amounts = delta)
    (leafPrefix : continuation s leaf cutoff = if key ≤ cutoff then delta else zero)
    (levelField : (s.nodes out).level.toNat = splitLevel (s.nodes root).key key)
    (keyField : (s.nodes out).key = (s.nodes root).key ∨ (s.nodes out).key = key)
    (childField : ∀ i, i < 4 → child (s.nodes out) i =
      slotAt (splitChildren root leaf (s.nodes root).key key) i)
    (cacheField : (s.nodes out).amounts = total s (child (s.nodes out))) :
    (runTerminal Imported.prefixBody s out cutoff acc).or
      (runBranch Imported.prefixBody s out cutoff acc continuation) =
      some ((acc.plus (inclusive entries cutoff)).plus (if key ≤ cutoff then delta else zero)) := by
  let rep := (s.nodes root).key
  let level := splitLevel rep key
  let slots := splitSlot root leaf rep key
  obtain ⟨lower, _, common, _, _, _⟩ :=
    split_geometry rep key (s.nodes root).level.toNat mismatch
  have nonzero : level ≠ 0 := by omega
  have sameBlock : high (s.nodes out).key level = high rep level := by
    rcases keyField with h | h
    · rw [h]
    · rw [h, ← common]
  have sameSlot (i : Nat) (valid : i < 4) : child (s.nodes out) i = slots i :=
    (childField i valid).trans (packed_split_slots root leaf rep key _ i mismatch valid)
  have sameFold (n : Nat) (valid : n ≤ 4) (seed : Amounts) :
      earlier (cacheAt s out) seed n =
        earlier (fun i => (s.nodes (slots i)).amounts) seed n := by
    induction n with
    | zero => rfl
    | succ n ih => rw [earlier, earlier, ih (by omega), cacheAt, sameSlot n (by omega)]
  have split := split_prefix s root leaf entries key cutoff acc delta continuation
    oldLive repr mismatch empty emptyPrefix oldPrefix leafCache leafPrefix
  change parentPrefix s slots rep cutoff level acc continuation = _ at split
  rw [← split]
  change (runTerminal Imported.prefixBody s out cutoff acc).or _ = _
  have levelField' : (s.nodes out).level.toNat = level := levelField
  by_cases matched : high cutoff level = high rep level
  · have valid := radixDigit_lt cutoff level
    simp [runTerminal, importedMismatchArm, runBranch, importedBranchPrefix,
      outLive, levelField', nonzero, sameBlock, matched, parentPrefix, oneLevel,
      sameFold _ (Nat.le_of_lt valid), sameSlot _ valid]
  · have order := (mismatch_side (s.nodes out).key rep cutoff level sameBlock matched).2.2
    have aggregate : (s.nodes out).amounts = total s slots := by
      rw [cacheField]
      exact sameFold 4 (by decide) zero
    simp [runTerminal, importedMismatchArm, outLive, levelField', nonzero, sameBlock,
      matched, parentPrefix, order, aggregate]

#print axioms split_geometry
#print axioms packed_split_slots
#print axioms split_prefix
#print axioms split_key_fresh
#print axioms built_split_prefix

end MaturitySplit
