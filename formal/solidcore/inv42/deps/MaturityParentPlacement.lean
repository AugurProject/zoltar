import MaturityParentReturn

namespace MaturityParentPlacement

open MaturityLeaf MaturityPrefix MaturityMismatch MaturityCollapse
  MaturityPath MaturityCombined MaturityParentReturn

/-- A live compressed child has entries, and any positive root level
    distinguishes two represented deadlines at that level. -/
structure ValidChild (s : Store) (id : Id) (entries : List Entry) : Prop where
  represents : Represents s id entries
  nonempty : id ≠ 0 → entries ≠ []
  fork : id ≠ 0 → 0 < (s.nodes id).level.toNat →
    ∃ a ∈ entries, ∃ b ∈ entries,
      radixDigit a.deadline (s.nodes id).level.toNat ≠
        radixDigit b.deadline (s.nodes id).level.toNat

def DeadlinePoint (key : Key) (before after : List Entry) : Prop :=
  ∀ d, d ≠ key →
    ((∃ e ∈ before, e.deadline = d) ↔ (∃ e ∈ after, e.deadline = d))

structure Fits (s : Store) (id : Id) (rep : Key) (level digit : Nat) : Prop where
  lower : (s.nodes id).level.toNat < level
  placement : high (s.nodes id).key (level - 1) = high rep level * 4 + digit

private theorem Fits.block {s : Store} {id : Id} {rep : Key} {level digit : Nat}
    (fit : Fits s id rep level digit) (valid : digit < 4) :
    high (s.nodes id).key level = high rep level := by
  have p := fit.placement
  rw [parent_slot _ level (by have := fit.lower; omega)] at p
  have := radixDigit_lt (s.nodes id).key level
  omega

private theorem slot_of_deadlines {s : Store} {id : Id} {entries : List Entry}
    {rep : Key} {level digit : Nat}
    (valid : ValidChild s id entries) (live : id ≠ 0) (positive : 0 < level)
    (placed : ∀ e ∈ entries, high e.deadline (level - 1) = high rep level * 4 + digit) :
    Fits s id rep level digit := by
  have lower : (s.nodes id).level.toNat < level := by
    by_contra! notLower
    obtain ⟨a, ha, b, hb, distinct⟩ := valid.fork live (by omega)
    have shared := inherits_high a.deadline b.deadline (level - 1)
      ((s.nodes id).level.toNat - 1) (by omega) ((placed a ha).trans (placed b hb).symm)
    have childPositive : 0 < (s.nodes id).level.toNat := by omega
    rw [parent_slot _ _ childPositive, parent_slot _ _ childPositive] at shared
    have := radixDigit_lt a.deadline (s.nodes id).level.toNat
    have := radixDigit_lt b.deadline (s.nodes id).level.toNat
    exact distinct (by omega)
  cases entries with
  | nil => exact (valid.nonempty live rfl).elim
  | cons e rest =>
    have member : e ∈ e :: rest := List.mem_cons_self
    have shared : high e.deadline (s.nodes id).level.toNat =
        high (s.nodes id).key (s.nodes id).level.toNat := by
      by_cases terminal : (s.nodes id).level.toNat = 0
      · have row := valid.represents.leaf live terminal
        have eq := (List.cons.inj row).1
        rw [eq]
      · exact valid.represents.inBranch live (by omega) e member
    exact ⟨lower, (inherits_high _ _ _ _ (by omega) shared).symm.trans (placed e member)⟩

private theorem head_in_slot (slots : Nat → Id) (multiple : 2 ≤ (liveSlots slots).length) :
    ∃ i, i < 4 ∧ slots i ≠ 0 ∧ slots i = (liveSlots slots).headD 0 := by
  have mem : (liveSlots slots).headD 0 ∈ liveSlots slots := by
    generalize liveSlots slots = ids at multiple ⊢
    cases ids with
    | nil => simp at multiple
    | cons => exact List.mem_cons_self
  simp only [liveSlots, List.mem_filter, List.mem_map, bne_iff_ne] at mem
  obtain ⟨⟨i, index, eq⟩, live⟩ := mem
  refine ⟨i, ?_, eq ▸ live, eq⟩
  simp only [List.mem_cons, List.not_mem_nil, or_false] at index
  omega

private theorem same_total (mid next : Store) (old slots : Nat → Id)
    (rows : ∀ i, i < 4 → next.nodes (slots i) = mid.nodes (old i)) :
    total next slots = total mid old := by
  simp only [total, earlier, rows 0 (by decide), rows 1 (by decide),
    rows 2 (by decide), rows 3 (by decide)]

private theorem singleton_scan {mid : Store} {packed : Word} {out : Id} {i : Nat}
    (valid : i < 4) (live : out ≠ 0) (slot : slotAt packed i = out)
    (others : ∀ j, j < 4 → j ≠ i → slotAt packed j = 0)
    (empty : (mid.nodes 0).amounts = zero) :
    liveSlots (slotAt packed) = [out] ∧ total mid (slotAt packed) = (mid.nodes out).amounts := by
  change out ≠ 0#48 at live
  change (mid.nodes 0#48).amounts = zero at empty
  have zero_add (a : Amounts) : zero.plus a = a := by rw [plus_comm, plus_zero]
  have atSlot (j : Nat) (lt : j < 4) :
      slotAt packed j = if j = i then out else 0 := by
    split
    · next eq => exact eq ▸ slot
    · next ne => exact others j lt ne
  simp only [liveSlots, total, earlier, List.map_cons, List.map_nil,
    atSlot 0 (by decide), atSlot 1 (by decide), atSlot 2 (by decide), atSlot 3 (by decide)]
  have index : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 := by omega
  rcases index with rfl | rfl | rfl | rfl <;> simp [live, empty, zero_add, plus_zero]

/-- The survivor inherits its old-parent slot. An allocated parent keeps
    the old block and level, and each live stored child fits its actual slot. -/
inductive RebuiltPlacement (s mid next : Store) (root out : Id) (packed : Word) (changed : Nat) : Prop where
  | collapsed (sameStore : next = mid) (i : Nat) (valid : i < 4) (live : out ≠ 0)
      (slot : slotAt packed i = out) (unchanged : i ≠ changed)
      (removed : slotAt packed changed = 0)
      (others : ∀ j, j < 4 → j ≠ i → slotAt packed j = 0)
      (count : (liveSlots (slotAt packed)).length = 1)
      (cache : (next.nodes out).amounts = total next (slotAt packed))
      (fits : Fits next out (s.nodes root).key (s.nodes root).level.toNat i)
  | retained
      (fresh : out = mid.lastId + 1)
      (multiple : 2 ≤ (liveSlots (slotAt packed)).length)
      (level : (next.nodes out).level = (s.nodes root).level)
      (block : high (next.nodes out).key (s.nodes root).level.toNat =
        high (s.nodes root).key (s.nodes root).level.toNat)
      (slots : ∀ i, i < 4 → child (next.nodes out) i = slotAt packed i)
      (cache : (next.nodes out).amounts = total next (child (next.nodes out)))
      (fits : ∀ i, i < 4 → child (next.nodes out) i ≠ 0 →
        Fits next (child (next.nodes out) i) (next.nodes out).key (next.nodes out).level.toNat i)

/-- Assemble the geometry from the successful replacement return and its row frame. -/
private theorem assemble {q : Query} {s mid next : Store} {root updated out : Id}
    {key : Key} {oldEntries newEntries : List Entry}
    (parent : Branch q s root)
    (keyBlock : high key (s.nodes root).level.toNat = high (s.nodes root).key (s.nodes root).level.toNat)
    (oldFits : ∀ i, i < 4 → child (s.nodes root) i ≠ 0 →
      Fits s (child (s.nodes root) i) (s.nodes root).key (s.nodes root).level.toNat i)
    (oldSelected : Represents s
      (child (s.nodes root) (radixDigit key (s.nodes root).level.toNat)) oldEntries)
    (newChild : ValidChild mid updated newEntries)
    (point : DeadlinePoint key oldEntries newEntries)
    (oldRows : MaturityPersistence.Frame s mid)
    (siblingBound : ∀ i, i < 4 → i ≠ radixDigit key (s.nodes root).level.toNat →
      child (s.nodes root) i ≤ s.lastId)
    (updatedBound : updated ≤ mid.lastId)
    (empty : (mid.nodes 0).amounts = zero)
    (returned :
      let level := (s.nodes root).level
      let packed := replaceSlot (s.nodes root).path (radixDigit key level.toNat) updated
      BranchReturn mid level.toNat packed next out ∧ ParentGeometry mid next level packed out)
    (midRows : MaturityPersistence.Frame mid next) :
    RebuiltPlacement s mid next root out
      (replaceSlot (s.nodes root).path (radixDigit key (s.nodes root).level.toNat) updated)
      (radixDigit key (s.nodes root).level.toNat) := by
  let level := (s.nodes root).level.toNat
  let rep := (s.nodes root).key
  let digit := radixDigit key level
  let packed := replaceSlot (s.nodes root).path digit updated
  have digitValid : digit < 4 := radixDigit_lt _ _
  have packedSlot (i : Nat) (valid : i < 4) :
      slotAt packed i = if i = digit then updated else child (s.nodes root) i := by
    dsimp only [packed]
    rw [MaturityReplacement.packed_slots _ _ _ _ digitValid valid, slotAt_node]
  have packedFits (i : Nat) (valid : i < 4) (live : slotAt packed i ≠ 0) :
      Fits mid (slotAt packed i) rep level i ∧ slotAt packed i ≤ mid.lastId := by
    rw [packedSlot i valid] at live ⊢
    by_cases selected : i = digit
    · subst i
      rw [ite_eq_left rfl] at live ⊢
      refine ⟨slot_of_deadlines newChild live parent.positive ?_, updatedBound⟩
      intro e member
      by_cases atKey : e.deadline = key
      · rw [atKey, parent_slot key level parent.positive, keyBlock]
      · obtain ⟨old, oldMem, same⟩ := (point e.deadline atKey).mpr ⟨e, member, rfl⟩
        let id := child (s.nodes root) digit
        have oldLive : id ≠ 0 := by
          intro absent
          have nil := oldSelected.sentinel absent
          rw [nil] at oldMem
          exact List.not_mem_nil oldMem
        have fit := oldFits digit digitValid oldLive
        have place := child_entry_slot s id oldEntries oldSelected rep level digit digitValid
          oldLive fit.lower fit.placement old oldMem
        rw [← same, parent_slot old.deadline level parent.positive, place.1, place.2]
    · rw [ite_eq_right selected] at live ⊢
      have bounded := siblingBound i valid selected
      have oldFit := oldFits i valid live
      refine ⟨⟨?_, ?_⟩, BitVec.le_trans bounded oldRows.frontier⟩
      · rw [oldRows.rows _ bounded]
        exact oldFit.lower
      · rw [oldRows.rows _ bounded]
        exact oldFit.placement
  have finalFits (i : Nat) (valid : i < 4) (live : slotAt packed i ≠ 0) :
      Fits next (slotAt packed i) rep level i := by
    obtain ⟨fit, bound⟩ := packedFits i valid live
    refine ⟨?_, ?_⟩
    · rw [midRows.rows _ bound]
      exact fit.lower
    · rw [midRows.rows _ bound]
      exact fit.placement
  rcases returned.2 with ⟨fresh, multiple, retainedLevel, representative, slots⟩ |
    ⟨sameStore, i, valid, live, slot, others⟩
  · obtain ⟨i, valid, live, first⟩ := head_in_slot (slotAt packed) multiple
    have block : high (next.nodes out).key level = high rep level := by
      rw [representative, ← first]
      exact (packedFits i valid live).1.block valid
    have cache : (next.nodes out).amounts = total mid (slotAt packed) := by
      cases returned.1 with
      | collapse _ run =>
        simp [runCollapse, importedCollapseArm, Nat.not_lt.mpr multiple] at run
      | allocate =>
        change Node.amounts (if mid.lastId + 1#48 = mid.lastId + 1#48 then _ else _) = _
        rw [ite_eq_left rfl]
    have same := same_total mid next (slotAt packed) (child (next.nodes out)) (by
      intro j valid
      rw [slots j valid]
      apply midRows.rows
      by_cases live : slotAt packed j = 0
      · rw [live]
        exact Nat.zero_le _
      · exact (packedFits j valid live).2)
    refine .retained fresh multiple retainedLevel block slots (cache.trans same.symm) ?_
    intro j valid live
    rw [slots j valid] at live ⊢
    have fit := finalFits j valid live
    refine ⟨?_, ?_⟩
    · rw [retainedLevel]
      exact fit.lower
    · rw [retainedLevel, block]
      exact fit.placement
  · have unchanged : i ≠ digit := by
      intro selected
      apply single_replacement_nonempty (child (s.nodes root))
        (fun j => if j = digit then 0 else slotAt packed j) digit parent.multiple
      · intro j valid other
        rw [ite_eq_right other, packedSlot j valid, ite_eq_right other]
      · intro j valid
        by_cases selectedDigit : j = digit
        · simp only [ite_eq_left selectedDigit]
          rfl
        · rw [ite_eq_right selectedDigit]
          exact others j valid (fun eq => selectedDigit (eq.trans selected))
    have scan := singleton_scan valid live slot others empty
    have cache : (next.nodes out).amounts = total next (slotAt packed) := by
      rw [sameStore]
      exact scan.2.symm
    exact .collapsed sameStore i valid live slot unchanged
      (others digit digitValid unchanged.symm) others (by rw [scan.1]; rfl) cache
      (slot ▸ finalFits i valid (slot.symm ▸ live))

/-- Recover placement and strictly decreasing levels from a successful decoded
    parent return after changing the selected child's deadlines at one key. -/
theorem parent_placement_from_return {q : Query} {s mid next : Store} {root updated out : Id}
    {key : Key} {oldEntries newEntries : List Entry}
    (parent : Branch q s root)
    (keyBlock : high key (s.nodes root).level.toNat = high (s.nodes root).key (s.nodes root).level.toNat)
    (oldFits : ∀ i, i < 4 → child (s.nodes root) i ≠ 0 →
      Fits s (child (s.nodes root) i) (s.nodes root).key (s.nodes root).level.toNat i)
    (oldSelected : Represents s
      (child (s.nodes root) (radixDigit key (s.nodes root).level.toNat)) oldEntries)
    (newChild : ValidChild mid updated newEntries)
    (point : DeadlinePoint key oldEntries newEntries)
    (oldRows : MaturityPersistence.Frame s mid)
    (siblingBound : ∀ i, i < 4 → i ≠ radixDigit key (s.nodes root).level.toNat →
      child (s.nodes root) i ≤ s.lastId)
    (updatedBound : updated ≤ mid.lastId)
    (empty : (mid.nodes 0).amounts = zero)
    (returned : reachedBranch mid (s.nodes root).path (s.nodes root).level.toNat key updated =
      .returned next out) :
    let level := (s.nodes root).level
    let packed := replaceSlot (s.nodes root).path (radixDigit key level.toNat) updated
    BranchReturn mid level.toNat packed next out ∧
      RebuiltPlacement s mid next root out packed (radixDigit key level.toNat) := by
  simp only [reachedBranch, MaturityReplacement.branch_receives_exact_word] at returned
  have result := parent_branch_return (key := key) parent empty returned
  exact ⟨result.1, assemble parent keyBlock oldFits oldSelected newChild point oldRows
    siblingBound updatedBound empty result (MaturityPersistence.branch_frame returned)⟩

#print axioms parent_placement_from_return

end MaturityParentPlacement
