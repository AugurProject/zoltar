import MaturityParentPlacement
import MaturityRetained

namespace RetainedRebuild

open MaturityLeaf MaturityPrefix MaturityMismatch MaturityCollapse
  MaturityPath MaturityCombined MaturityParentReturn
open MaturityPersistence (FiniteRoot)
open MaturityRetained (query reads)

open MaturityParentPlacement

def join (lists : Fin 4 → List Entry) : List Entry :=
  lists 0 ++ lists 1 ++ lists 2 ++ lists 3

private theorem through_join (lists : Fin 4 → List Entry) (cutoff : Key) :
    through (join lists) cutoff = join (fun i => through (lists i) cutoff) := by
  simp [through, join, List.filter_append]

theorem query_join {s : Store} {id : Id} {lists : Fin 4 → List Entry}
    (b : Branch query s id)
    (repr : Represents s id (join lists))
    (subtree : ∀ i, Represents s (child (s.nodes id) i.val) (lists i))
    (fits : ∀ i : Fin 4, child (s.nodes id) i.val ≠ 0 →
      Fits s (child (s.nodes id) i.val) (s.nodes id).key (s.nodes id).level.toNat i.val)
    (empty : (s.nodes 0).amounts = zero)
    (meaning : ∀ (i : Fin 4) cutoff,
      query s (child (s.nodes id) i.val) cutoff = sum (through (lists i) cutoff))
    (cutoff : Key) :
    query s id cutoff = sum (through (join lists) cutoff) := by
  let level := (s.nodes id).level.toNat
  let digit := radixDigit cutoff level
  by_cases matched : high cutoff level = high (s.nodes id).key level
  · have placed (i : Fin 4) (e : Entry) (mem : e ∈ lists i) :
        high e.deadline level = high cutoff level ∧ radixDigit e.deadline level = i.val := by
      have live : child (s.nodes id) i.val ≠ 0 := by
        intro absent
        rw [(subtree i).sentinel absent] at mem
        exact List.not_mem_nil mem
      have fit := fits i live
      obtain ⟨block, digit⟩ :=
        child_entry_slot s _ _ (subtree i) _ _ _ i.isLt live fit.lower fit.placement e mem
      exact ⟨block.trans matched.symm, digit⟩
    have earlierList (i : Fin 4) (lt : i.val < digit) :
        through (lists i) cutoff = lists i := by
      apply List.filter_eq_self.mpr
      intro e mem
      obtain ⟨block, atDigit⟩ := placed i e mem
      exact decide_eq_true (BitVec.le_of_lt
        (key_lt_of_digit_lt _ _ level b.positive block (atDigit ▸ lt)))
    have laterList (i : Fin 4) (lt : digit < i.val) :
        through (lists i) cutoff = [] := by
      apply List.filter_eq_nil_iff.mpr
      intro e mem
      obtain ⟨block, atDigit⟩ := placed i e mem
      exact fun yes => (BitVec.not_le.mpr
        (key_lt_of_digit_lt _ _ level b.positive block.symm (atDigit ▸ lt)))
        (of_decide_eq_true yes)
    have cache (i : Fin 4) : cacheAt s id i.val = sum (lists i) := by
      by_cases absent : child (s.nodes id) i.val = 0
      · rw [cacheAt, absent, empty, (subtree i).sentinel absent, sum]
      · exact (subtree i).cached absent
    have cache0 : cacheAt s id 0 = sum (lists 0) := cache 0
    have cache1 : cacheAt s id 1 = sum (lists 1) := cache 1
    have cache2 : cacheAt s id 2 = sum (lists 2) := cache 2
    have step := b.view query s id (s.nodes id).key rfl cutoff
    rw [parentPrefix, ite_eq_left matched] at step
    change query s id cutoff =
      (earlier (cacheAt s id) zero digit).plus (query s (child (s.nodes id) digit) cutoff) at step
    rw [step, through_join]
    have valid : digit < 4 := radixDigit_lt _ _
    have digits : digit = 0 ∨ digit = 1 ∨ digit = 2 ∨ digit = 3 := by omega
    rcases digits with h | h | h | h
    · rw [h]
      erw [meaning 0 cutoff]
      simp [join, earlier, laterList 1 (by omega), laterList 2 (by omega),
        laterList 3 (by omega), plus_comm zero, plus_zero]
    · rw [h]
      erw [meaning 1 cutoff]
      simp [join, sum_append, earlier, earlierList 0 (by omega), laterList 2 (by omega),
        laterList 3 (by omega), cache0, plus_comm zero, plus_zero]
    · rw [h]
      erw [meaning 2 cutoff]
      simp [join, sum_append, earlier, earlierList 0 (by omega), earlierList 1 (by omega),
        laterList 3 (by omega), cache0, cache1, plus_assoc, plus_comm zero, plus_zero]
    · rw [h]
      erw [meaning 3 cutoff]
      simp [join, sum_append, earlier, earlierList 0 (by omega), earlierList 1 (by omega),
        earlierList 2 (by omega), cache0, cache1, cache2, plus_assoc, plus_comm zero, plus_zero]
  · exact (b.reads.terminal cutoff _
      (by simpa only [plus_comm zero, plus_zero] using
        (mismatch_cached_pair s id (join lists) cutoff zero repr b.live b.positive matched).2))

private theorem cache_four {s : Store} {id : Id}
    (cache : (s.nodes id).amounts = total s (child (s.nodes id))) :
    (s.nodes id).amounts =
      (((cacheAt s id 0).plus (cacheAt s id 1)).plus (cacheAt s id 2)).plus
        (cacheAt s id 3) := by
  simpa only [total, cacheAt, earlier, plus_comm zero, plus_zero] using cache

/-- Recursive refinement of the local entry projection. The common depth is
    an upper bound on the number of row reads along a path. -/
inductive Model (s : Store) : Nat → Id → List Entry → Prop where
  | terminal {depth : Nat} {id : Id} {entries : List Entry}
      (bound : id ≤ s.lastId)
      (stop : id = 0 ∨ (s.nodes id).level.toNat = 0)
      (repr : Represents s id entries) :
      Model s (depth + 1) id entries
  | branch {depth : Nat} {id : Id} {lists : Fin 4 → List Entry}
      (bound : id ≤ s.lastId) (live : id ≠ 0)
      (positive : 0 < (s.nodes id).level.toNat)
      (levelBound : (s.nodes id).level.toNat ≤ 24)
      (multiple : 2 ≤ (liveSlots (child (s.nodes id))).length)
      (fits : ∀ i : Fin 4, child (s.nodes id) i.val ≠ 0 →
        Fits s (child (s.nodes id) i.val) (s.nodes id).key (s.nodes id).level.toNat i.val)
      (cache : (s.nodes id).amounts = total s (child (s.nodes id)))
      (children : ∀ i : Fin 4, Model s depth (child (s.nodes id) i.val) (lists i)) :
      Model s (depth + 1) id (join lists)

theorem Model.sound {s : Store} {depth : Nat} {id : Id} {entries : List Entry}
    (model : Model s depth id entries) (empty : (s.nodes 0).amounts = zero) :
    FiniteRoot s depth id ∧ Represents s id entries ∧
      ∀ cutoff, query s id cutoff = sum (through entries cutoff) := by
  induction model with
  | @terminal depth id entries bound stop repr =>
    have finite : FiniteRoot s (depth + 1) id := by
      by_cases absent : id = 0
      · subst id
        exact .sentinel _
      · exact .leaf absent bound (BitVec.toNat_inj.mp (stop.resolve_left absent))
    refine ⟨finite, repr, fun cutoff => (reads finite).terminal cutoff _ ?_⟩
    rcases stop with rfl | stop
    · simpa only [plus_comm zero, plus_zero] using sentinel_cached_pair s entries cutoff zero repr
    · by_cases absent : id = 0
      · subst id
        simpa only [plus_comm zero, plus_zero] using sentinel_cached_pair s entries cutoff zero repr
      · simpa only [plus_comm zero, plus_zero] using
          leaf_cached_pair s id entries cutoff zero repr absent stop
  | @branch depth id lists bound live pos levelBound multiple fits cache children ih =>
    have finite : FiniteRoot s (depth + 1) id :=
      .branch live bound (fun eq => (Nat.ne_of_gt pos) (congrArg BitVec.toNat eq))
        (fun i valid => (ih ⟨i, valid⟩).1)
    have repr : Represents s id (join lists) :=
      branch_represents s id lists live pos levelBound (fun i => (ih i).2.1)
        (fun i nonzero => ⟨(fits i nonzero).lower, (fits i nonzero).placement⟩)
        empty (cache_four cache)
    exact ⟨finite, repr, query_join ⟨live, pos, levelBound, multiple, cache, reads finite⟩ repr (fun i => (ih i).2.1)
      fits empty (fun i => (ih i).2.2)⟩

theorem Model.extend {s : Store} {depth larger : Nat} {id : Id} {entries : List Entry}
    (model : Model s depth id entries) (le : depth ≤ larger) :
    Model s larger id entries := by
  induction model generalizing larger with
  | terminal bound stop repr =>
    cases larger with
    | zero => omega
    | succ larger => exact .terminal bound stop repr
  | branch bound live pos levelBound multiple fits cache children ih =>
    cases larger with
    | zero => omega
    | succ larger =>
      exact .branch bound live pos levelBound multiple fits cache
        (fun i => ih i (by omega))

theorem Model.pinned {s : Store} {depth : Nat} {id : Id} {entries : List Entry}
    (model : Model s depth id entries) (empty : (s.nodes 0).amounts = zero)
    (cutoff : Key) :
    MaturityPersistence.pinnedPrefix s cutoff depth id = some (sum (through entries cutoff)) := by
  have sound := model.sound empty
  rw [MaturityRetained.pinned_eq_query sound.1, sound.2.2]

theorem Model.bounded {s : Store} {depth : Nat} {id : Id} {entries : List Entry}
    (model : Model s depth id entries) : id ≤ s.lastId := by
  cases model with
  | terminal bound _ _ => exact bound
  | branch bound _ _ _ _ _ _ _ => exact bound

theorem Model.preserve {s next : Store} {depth : Nat} {id : Id} {entries : List Entry}
    (model : Model s depth id entries) (frame : MaturityPersistence.Frame s next) :
    Model next depth id entries := by
  induction model with
  | @terminal depth id entries bound stop repr =>
    have row := frame.rows id bound
    refine .terminal (BitVec.le_trans bound frame.frontier) (by rwa [row]) ?_
    exact ⟨repr.sentinel, by rw [row]; exact repr.leaf,
      by rw [row]; exact repr.branchBound, by rw [row]; exact repr.inBranch,
      repr.scheduled, by rw [row]; exact repr.cached⟩
  | @branch depth id lists bound live pos levelBound multiple fits cache children ih =>
    have row := frame.rows id bound
    have rows (i : Fin 4) :
        next.nodes (child (next.nodes id) i.val) = s.nodes (child (s.nodes id) i.val) := by
      rw [row]
      apply frame.rows
      exact (children i).bounded
    refine .branch (BitVec.le_trans bound frame.frontier) live (by rwa [row])
      (by rwa [row]) (by rwa [row]) ?_ ?_ (fun i => by rw [row]; exact ih i)
    · intro i nonzero
      have fit := fits i (by rwa [row] at nonzero)
      exact ⟨by rw [rows i, row]; exact fit.lower,
        by rw [rows i, row]; exact fit.placement⟩
    · have same (j : Nat) (valid : j < 4) :
          next.nodes (child (next.nodes id) j) = s.nodes (child (s.nodes id) j) :=
        rows ⟨j, valid⟩
      simp only [total, earlier]
      rw [same 0 (by decide), same 1 (by decide), same 2 (by decide),
        same 3 (by decide), row]
      exact cache

theorem Model.slot {s : Store} {depth level digit : Nat} {id : Id}
    {entries : List Entry} {rep : Key}
    (model : Model s depth id entries) (empty : (s.nodes 0).amounts = zero)
    (fits : Fits s id rep level digit) :
    ∃ m : SlotModel query s id rep level digit, m.entries = entries :=
  let sound := model.sound empty
  ⟨⟨entries, sound.2.1, fits.lower, fits.placement, sound.2.2⟩, rfl⟩

/-- All conclusions refer to the store and ID of the decoded helper return. -/
theorem allocated_from_return {s mid next : Store} {root updated out : Id}
    {key : Key} {oldEntries newEntries : List Entry} {depth : Nat}
    (lists : Fin 4 → List Entry)
    (parent : Branch query s root)
    (oldRows : MaturityPersistence.Frame s mid)
    (empty : (mid.nodes 0).amounts = zero)
    (returned : reachedBranch mid (s.nodes root).path (s.nodes root).level.toNat key updated =
      .returned next out)
    (allocated : 2 ≤ (liveSlots (slotAt
      (replaceSlot (s.nodes root).path (radixDigit key (s.nodes root).level.toNat) updated))).length)
    (keyBlock : high key (s.nodes root).level.toNat = high (s.nodes root).key (s.nodes root).level.toNat)
    (oldFits : ∀ i, i < 4 → child (s.nodes root) i ≠ 0 →
      Fits s (child (s.nodes root) i) (s.nodes root).key (s.nodes root).level.toNat i)
    (oldSelected : Represents s
      (child (s.nodes root) (radixDigit key (s.nodes root).level.toNat)) oldEntries)
    (newChild : ValidChild mid updated newEntries)
    (point : DeadlinePoint key oldEntries newEntries)
    (selectedEntries : lists ⟨radixDigit key (s.nodes root).level.toNat, radixDigit_lt _ _⟩ = newEntries)
    (selected : Model mid depth updated newEntries)
    (siblings : ∀ i : Fin 4, i.val ≠ radixDigit key (s.nodes root).level.toNat →
      Model s depth (child (s.nodes root) i.val) (lists i)) :
    let level := (s.nodes root).level.toNat
    let packed := replaceSlot (s.nodes root).path (radixDigit key level) updated
    Rebuild query s next root out packed ∧
      Model next (depth + 1) out (join lists) ∧
      (∀ cutoff, query next out cutoff = sum (through (join lists) cutoff)) ∧
      ∀ i : Fin 4, slotAt packed i.val ≠ 0 →
        ∃ m : SlotModel query next (slotAt packed i.val) (s.nodes root).key level i.val,
          m.entries = lists i := by
  dsimp only
  let level := (s.nodes root).level.toNat
  let digit := radixDigit key level
  let packed := replaceSlot (s.nodes root).path digit updated
  have digitValid : digit < 4 := radixDigit_lt _ _
  have decoded := returned
  simp only [reachedBranch, MaturityReplacement.branch_receives_exact_word] at decoded
  have midRows := MaturityPersistence.branch_frame decoded
  have nextEmpty : (next.nodes 0).amounts = zero := by
    rwa [midRows.rows 0 (Nat.zero_le _)]
  obtain ⟨branchReturn, placement⟩ :=
    parent_placement_from_return parent keyBlock oldFits oldSelected newChild point oldRows
      (fun i valid other => (siblings ⟨i, valid⟩ other).bounded) selected.bounded empty returned
  have geometry :
      2 ≤ (liveSlots (slotAt packed)).length ∧
      (next.nodes out).level = (s.nodes root).level ∧
      high (next.nodes out).key level = high (s.nodes root).key level ∧
      (∀ i, i < 4 → child (next.nodes out) i = slotAt packed i) ∧
      (next.nodes out).amounts = total next (child (next.nodes out)) ∧
      ∀ i, i < 4 → child (next.nodes out) i ≠ 0 →
        Fits next (child (next.nodes out) i) (next.nodes out).key (next.nodes out).level.toNat i := by
    cases placement with
    | collapsed _ _ _ _ _ _ _ _ count _ _ =>
      have multiple : 2 ≤ (liveSlots (slotAt packed)).length := allocated
      change (liveSlots (slotAt packed)).length = 1 at count
      omega
    | retained _ multiple levelEq block slots cache fits =>
      exact ⟨multiple, levelEq, block, slots, cache, fits⟩
  obtain ⟨multiple, levelEq, block, slots, cache, fits⟩ := geometry
  have outFrontier : out = next.lastId ∧ out ≠ 0 := by
    cases branchReturn with
    | collapse _ run =>
      simp [runCollapse, importedCollapseArm, Nat.not_lt.mpr allocated] at run
    | allocate _ _ room =>
      refine ⟨rfl, fun eq => ?_⟩
      have value := MaturityPersistence.checkedNext_toNat _ room
      change mid.lastId + 1#48 = 0#48 at eq
      rw [eq] at value
      exact Nat.noConfusion value
  have preserved (i : Fin 4) : Model next depth (child (next.nodes out) i.val) (lists i) := by
    rw [slots i.val i.isLt,
      MaturityReplacement.packed_slots _ _ _ _ digitValid i.isLt]
    by_cases same : i.val = digit
    · rw [ite_eq_left same]
      have eq : i = ⟨digit, digitValid⟩ := Fin.ext same
      rw [eq, selectedEntries]
      exact selected.preserve midRows
    · rw [ite_eq_right same, slotAt_node]
      exact (siblings i same).preserve (oldRows.trans midRows)
  have multipleStored : 2 ≤ (liveSlots (child (next.nodes out))).length := by
    simpa only [liveSlots, List.map_cons, List.map_nil, slots 0 (by decide), slots 1 (by decide),
      slots 2 (by decide), slots 3 (by decide)] using multiple
  have rebuilt : Model next (depth + 1) out (join lists) :=
    .branch (BitVec.le_of_eq outFrontier.1) outFrontier.2
      (by rw [levelEq]; exact parent.positive) (by rw [levelEq]; exact parent.bounded)
      multipleStored (fun i => fits i.val i.isLt) cache preserved
  have sound := rebuilt.sound nextEmpty
  refine ⟨.retained ⟨outFrontier.2, by rw [levelEq]; exact parent.positive,
    by rw [levelEq]; exact parent.bounded, multipleStored, cache, reads sound.1⟩
    levelEq block slots, rebuilt, sound.2.2, ?_⟩
  intro i live
  rw [← slots i.val i.isLt] at live ⊢
  have fit := fits i.val i.isLt live
  have lower := fit.lower
  have placed := fit.placement
  rw [levelEq] at lower placed
  rw [block] at placed
  exact (preserved i).slot nextEmpty ⟨lower, placed⟩

#print axioms Model.sound
#print axioms Model.extend
#print axioms Model.slot
#print axioms Model.preserve
#print axioms Model.pinned
#print axioms allocated_from_return

end RetainedRebuild
