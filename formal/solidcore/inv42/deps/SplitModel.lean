import MaturityInitial
import RetainedRebuild

-- Reuse the generic facts already checked in the parent-return development.
open private MaturityParentReturn.decoded_return MaturityParentReturn.filtered_cache
  from MaturityParentReturn

namespace SplitModel

open MaturityLeaf MaturityPrefix MaturityMismatch MaturityCollapse MaturityPath
  MaturityCombined MaturityPersistence MaturitySplit MaturityParentReturn RetainedRebuild

def splitEntries (rep key : Key) (delta : Amounts) (entries : List Entry)
    (i : Fin 4) : List Entry :=
  let level := splitLevel rep key
  if i.val = radixDigit rep level then entries
  else if i.val = radixDigit key level then [⟨key, delta⟩] else []

theorem join_splitEntries (rep key : Key) (delta : Amounts) (entries : List Entry)
    (distinct : radixDigit rep (splitLevel rep key) ≠ radixDigit key (splitLevel rep key)) :
    join (splitEntries rep key delta entries) =
      if radixDigit rep (splitLevel rep key) < radixDigit key (splitLevel rep key)
      then entries ++ [⟨key, delta⟩] else ⟨key, delta⟩ :: entries := by
  have keep := radixDigit_lt rep (splitLevel rep key)
  have add := radixDigit_lt key (splitLevel rep key)
  unfold join splitEntries
  dsimp only
  generalize radixDigit rep (splitLevel rep key) = r at *
  generalize radixDigit key (splitLevel rep key) = k at *
  have rCases : r = 0 ∨ r = 1 ∨ r = 2 ∨ r = 3 := by omega
  have kCases : k = 0 ∨ k = 1 ∨ k = 2 ∨ k = 3 := by omega
  rcases rCases with rfl | rfl | rfl | rfl <;>
    rcases kCases with rfl | rfl | rfl | rfl <;> simp_all

theorem initial_model (depth : Nat) :
    Model MaturityInitial.initialStore (depth + 1) MaturityInitial.initialRoot [] :=
  .terminal (BitVec.le_refl _) (.inl rfl) MaturityInitial.initial_facts.2.2.2.2.1

/-- The node's level bounds the number of row reads, even when the
    incoming model used a larger common depth for sibling subtrees. -/
theorem at_depth {s : Store} {depth fuel : Nat} {id : Id} {entries : List Entry}
    (model : Model s depth id entries) (positive : 0 < fuel)
    (levelBound : id ≠ 0 → (s.nodes id).level.toNat < fuel) :
    Model s fuel id entries := by
  induction model generalizing fuel with
  | terminal bound stop repr =>
    cases fuel with
    | zero => omega
    | succ fuel => exact .terminal bound stop repr
  | @branch depth id lists bound live levelPos levelMax multiple fits cache children ih =>
    cases fuel with
    | zero => omega
    | succ fuel =>
      have upper := levelBound live
      refine .branch bound live levelPos levelMax multiple fits cache (fun i => ih i ?_ ?_)
      · omega
      · intro nonzero
        have lower := (fits i nonzero).lower
        omega

theorem allocated_leaf {s next : Store} {key : Key} {delta : Amounts} {fresh : Id}
    (scheduled : key ≠ 0) (nonzero : delta ≠ zero)
    (returned : leaf s key delta = .returned next fresh) :
    fresh ≠ 0 ∧ next.nodes fresh = packLeaf key delta ∧
      ∀ depth, Model next (depth + 1) fresh [⟨key, delta⟩] := by
  by_cases full : s.lastId = 281474976710655#48
  · simp [leaf, nonzero, full] at returned
  simp only [leaf, ite_eq_right nonzero, ite_eq_right full, Outcome.returned.injEq] at returned
  obtain ⟨rfl, rfl⟩ := returned
  have live : s.lastId + 1#48 ≠ 0 := by
    intro eq
    have value := checkedNext_toNat _ full
    rw [eq] at value
    change 0 = _ at value
    omega
  have row : (allocate s key delta).nodes (allocate s key delta).lastId = packLeaf key delta := by
    simp [allocate]
  refine ⟨live, row, fun depth => .terminal (BitVec.le_refl _) (.inr ?_) ?_⟩
  · rw [row, packLeaf_level, BitVec.toNat_zero]
  · refine ⟨fun absent => (live absent).elim, ?_, ?_, ?_, ?_, ?_⟩
    · intros
      rw [row, packLeaf_key, packLeaf_amounts]
    · simp [row, packLeaf_level]
    · simp [row, packLeaf_level]
    · simpa only [List.mem_singleton, forall_eq] using scheduled
    · simp [row, packLeaf_amounts, sum]

theorem first_model {next : Store} {out : Id} {key : Key} {delta : Amounts}
    (scheduled : key ≠ 0) (nonzero : delta ≠ zero)
    (returned : leaf MaturityInitial.initialStore key delta = .returned next out) :
    MaturityInitial.FirstInsertion key delta next out ∧
      Reached MaturityRetained.query key delta MaturityInitial.initialStore 0
        MaturityInitial.initialRoot next out ∧
      ∀ depth, Model next (depth + 1) out [⟨key, delta⟩] := by
  have first := MaturityInitial.first_insertion scheduled nonzero returned
  have model := (allocated_leaf scheduled nonzero returned).2.2
  exact ⟨first, .empty next out returned rfl rfl
    (MaturityRetained.reads (FiniteRoot.sentinel 0))
    (MaturityRetained.reads (first.finite 0)), model⟩

private theorem split_low (root fresh : Id) (rep key : Key) :
    splitChildren root fresh rep key >>> (192 : Nat) = 0 := by
  have keep := radixDigit_lt rep (splitLevel rep key)
  have add := radixDigit_lt key (splitLevel rep key)
  unfold splitChildren
  dsimp only
  generalize radixDigit rep (splitLevel rep key) = r at *
  generalize radixDigit key (splitLevel rep key) = k at *
  apply BitVec.eq_of_getLsbD_eq_iff.mpr
  intro bit valid
  have rootOutside := BitVec.getLsbD_of_ge root (192 + bit - 48 * r) (by omega)
  have freshOutside := BitVec.getLsbD_of_ge fresh (192 + bit - 48 * k) (by omega)
  simp [BitVec.getLsbD_ushiftRight, BitVec.getLsbD_shiftLeft,
    BitVec.getLsbD_setWidth, rootOutside, freshOutside]

private theorem split_live (root fresh : Id) (r k : Nat)
    (rootLive : root ≠ 0) (freshLive : fresh ≠ 0)
    (rValid : r < 4) (kValid : k < 4) (distinct : r ≠ k) :
    liveSlots (fun i => if i = r then root else if i = k then fresh else 0) =
      if r < k then [root, fresh] else [fresh, root] := by
  have rCases : r = 0 ∨ r = 1 ∨ r = 2 ∨ r = 3 := by omega
  have kCases : k = 0 ∨ k = 1 ∨ k = 2 ∨ k = 3 := by omega
  have rootNe : root ≠ 0#48 := rootLive
  have freshNe : fresh ≠ 0#48 := freshLive
  rcases rCases with rfl | rfl | rfl | rfl <;>
    rcases kCases with rfl | rfl | rfl | rfl <;> simp_all [liveSlots]

private theorem total_eq {s next : Store} {slots slots' : Nat → Id}
    (rows : ∀ i, i < 4 → next.nodes (slots' i) = s.nodes (slots i)) :
    total next slots' = total s slots := by
  simp only [total, earlier, rows 0 (by decide), rows 1 (by decide),
    rows 2 (by decide), rows 3 (by decide)]

/-- The decoded mismatch arm supplies both the existing Reached witness and a
    recursive model at the new root, including the empty and retained slots. -/
theorem from_returns {s mid next : Store} {root fresh out : Id}
    {key : Key} {delta : Amounts} {entries : List Entry} {depth : Nat}
    (old : Model s (depth + 1) root entries)
    (live : root ≠ 0) (empty : (s.nodes 0).amounts = zero)
    (scheduled : key ≠ 0) (nonzero : delta ≠ zero)
    (mismatch : ((s.nodes root).key ^^^ key).toNat >>> (2 * (s.nodes root).level.toNat) ≠ 0)
    (leafReturn : leaf s key delta = .returned mid fresh)
    (branchReturn : branch mid (BitVec.ofNat 256 (splitLevel (s.nodes root).key key))
      (splitChildren root fresh (s.nodes root).key key) = .returned next out) :
    let lists := splitEntries (s.nodes root).key key delta entries
    Reached MaturityRetained.query key delta s 0 root next out ∧
      Model next (depth + 2) out (join lists) ∧
      (∀ i : Fin 4, Model next (depth + 1) (child (next.nodes out) i.val) (lists i)) ∧
      (∀ cutoff, pinnedPrefix next cutoff 25 out = some (inclusive (join lists) cutoff)) ∧
      Model next 25 out (join lists) ∧
      (∀ e ∈ entries, e.deadline ≠ key) ∧
      ∀ i : Fin 4, child (next.nodes out) i.val ≠ 0 →
        ∃ m : SlotModel MaturityRetained.query next (child (next.nodes out) i.val)
          (next.nodes out).key (next.nodes out).level.toNat i.val, m.entries = lists i := by
  dsimp only
  let rep := (s.nodes root).key
  let level := splitLevel rep key
  let keep := radixDigit rep level
  let add := radixDigit key level
  let packed := splitChildren root fresh rep key
  let lists := splitEntries rep key delta entries
  obtain ⟨lower, bounded, common, distinct, _, _⟩ :=
    split_geometry rep key (s.nodes root).level.toNat mismatch
  have positive : 0 < level := by omega
  obtain ⟨freshLive, leafRow, leafModel⟩ := allocated_leaf scheduled nonzero leafReturn
  have freshModel := leafModel depth
  have leafFrame := leaf_frame leafReturn
  have branchFrame := branch_frame branchReturn
  have frame := leafFrame.trans branchFrame
  have midEmpty : (mid.nodes 0).amounts = zero := by
    rwa [leafFrame.rows 0 (Nat.zero_le _)]
  have nextEmpty : (next.nodes 0).amounts = zero := by
    rwa [frame.rows 0 (Nat.zero_le _)]
  have oldRow := frame.rows root old.bounded
  have midOldRow := leafFrame.rows root old.bounded
  have nextLeafRow := (branchFrame.rows fresh freshModel.bounded).trans leafRow
  have unpack (i : Nat) (valid : i < 4) :
      slotAt packed i = if i = keep then root else if i = add then fresh else 0 :=
    packed_split_slots root fresh rep key _ i mismatch valid
  have occupants : liveSlots (slotAt packed) =
      if keep < add then [root, fresh] else [fresh, root] := by
    simpa only [liveSlots, List.map_cons, List.map_nil, unpack 0 (by decide),
      unpack 1 (by decide), unpack 2 (by decide), unpack 3 (by decide)]
      using split_live root fresh keep add live freshLive (radixDigit_lt ..)
        (radixDigit_lt ..) distinct
  have multiple : 2 ≤ (liveSlots (slotAt packed)).length := by
    rw [occupants]
    split <;> exact Nat.le_refl 2
  have nonempty : ¬ ∀ i, i < 4 → slotAt packed i = 0#48 := by
    intro absent
    apply live
    simpa only [unpack keep (radixDigit_lt ..), ite_eq_left rfl] using absent keep (radixDigit_lt ..)
  let encoded := BitVec.ofNat 8 level
  have decoded : encoded.toNat = level := by
    rw [BitVec.toNat_ofNat]
    exact Nat.mod_eq_of_lt (by omega)
  have returned : branch mid (BitVec.ofNat 256 encoded.toNat) packed = .returned next out := by
    rwa [decoded]
  obtain ⟨branchWitness, geometry⟩ :=
    MaturityParentReturn.decoded_return (split_low root fresh rep key) midEmpty nonempty returned
  rw [decoded] at branchWitness
  have fields : (next.nodes out).level.toNat = level ∧
      ((next.nodes out).key = rep ∨ (next.nodes out).key = key) ∧
      ∀ i, i < 4 → child (next.nodes out) i = slotAt packed i := by
    cases geometry with
    | allocated _ _ nodeLevel representative slots =>
      refine ⟨(congrArg BitVec.toNat nodeLevel).trans decoded, ?_, slots⟩
      rw [representative, occupants]
      split
      · exact .inl (congrArg Node.key midOldRow)
      · exact .inr ((congrArg Node.key leafRow).trans (packLeaf_key ..))
    | surviving _ i valid nonzero exactSlot others =>
      have atKeep : slotAt packed keep = root := by rw [unpack _ (radixDigit_lt ..), ite_eq_left rfl]
      have atAdd : slotAt packed add = fresh := by
        rw [unpack _ (radixDigit_lt ..), ite_eq_right distinct.symm, ite_eq_left rfl]
      by_cases eq : keep = i
      · exact (freshLive (atAdd.symm.trans (others add (radixDigit_lt ..) (fun addEq => distinct (eq.trans addEq.symm))))).elim
      · exact (live (atKeep.symm.trans (others keep (radixDigit_lt ..) eq))).elim
  obtain ⟨outLevel, representative, slots⟩ := fields
  change branch mid (BitVec.ofNat 256 level) packed = .returned next out at branchReturn
  have room : mid.lastId ≠ 281474976710655#48 := by
    intro full
    simp [branch, Nat.not_lt.mpr multiple, full] at branchReturn
  have outFacts : out = next.lastId ∧ out ≠ 0 ∧
      (next.nodes out).amounts = total mid (slotAt packed) := by
    have run := branchReturn
    simp only [branch, ite_eq_right (Nat.not_lt.mpr multiple), ite_eq_right room,
      Outcome.returned.injEq] at run
    obtain ⟨rfl, rfl⟩ := run
    refine ⟨rfl, ?_, ?_⟩
    · intro absent
      have nat := checkedNext_toNat _ room
      change mid.lastId + 1#48 = 0#48 at absent
      rw [absent] at nat
      change 0 = _ at nat
      omega
    · change (if mid.lastId + 1#48 = mid.lastId + 1#48 then
          (⟨_, _⟩ : Node) else mid.nodes (mid.lastId + 1)).amounts = _
      rw [ite_eq_left rfl]
      exact MaturityParentReturn.filtered_cache mid _ midEmpty
  have outCache : (next.nodes out).amounts = total next (child (next.nodes out)) := by
    rw [outFacts.2.2]
    symm
    apply total_eq
    intro i valid
    rw [slots i valid]
    apply branchFrame.rows
    rw [unpack i valid]
    split
    · exact BitVec.le_trans old.bounded leafFrame.frontier
    split
    · exact freshModel.bounded
    · exact Nat.zero_le _
  have outBlock : high (next.nodes out).key level = high rep level := by
    rcases representative with same | same
    · rw [same]
    · rw [same, ← common]
  have fits (i : Fin 4) (nonempty : child (next.nodes out) i.val ≠ 0) :
      MaturityParentPlacement.Fits next (child (next.nodes out) i.val) (next.nodes out).key (next.nodes out).level.toNat i.val := by
    rw [outLevel, slots _ i.isLt, unpack _ i.isLt]
    rw [slots _ i.isLt, unpack _ i.isLt] at nonempty
    by_cases atKeep : i.val = keep
    · rw [ite_eq_left atKeep]
      exact ⟨by rwa [oldRow], by rw [oldRow, outBlock, atKeep]; exact parent_slot _ _ positive⟩
    by_cases atAdd : i.val = add
    · rw [ite_eq_right atKeep, ite_eq_left atAdd]
      exact ⟨by simpa only [nextLeafRow, packLeaf_level, BitVec.toNat_zero] using positive,
        by rw [nextLeafRow, packLeaf_key, outBlock, common, atAdd]; exact parent_slot _ _ positive⟩
    · simp [atKeep, atAdd] at nonempty
  have children (i : Fin 4) :
      Model next (depth + 1) (child (next.nodes out) i.val) (lists i) := by
    rw [slots _ i.isLt, unpack _ i.isLt]
    change Model next (depth + 1) _ (if i.val = keep then entries
      else if i.val = add then [⟨key, delta⟩] else [])
    split
    · exact old.preserve frame
    split
    · exact freshModel.preserve branchFrame
    · exact .terminal (Nat.zero_le _) (.inl rfl)
        ⟨fun _ => rfl, fun live => (live rfl).elim, fun live => (live rfl).elim,
          fun live => (live rfl).elim, by simp, fun live => (live rfl).elim⟩
  have multipleStored : 2 ≤ (liveSlots (child (next.nodes out))).length := by
    simpa only [liveSlots, List.map_cons, List.map_nil, slots 0 (by decide), slots 1 (by decide),
      slots 2 (by decide), slots 3 (by decide)] using multiple
  have rebuilt : Model next (depth + 2) out (join lists) :=
    .branch (BitVec.le_of_eq outFacts.1) outFacts.2.1
      (by rwa [outLevel]) (by rwa [outLevel]) multipleStored fits outCache children
  have kept := (old.preserve frame).sound nextEmpty
  have before := old.sound empty
  have freshBefore := freshModel.sound midEmpty
  have freshAfter := (freshModel.preserve branchFrame).sound nextEmpty
  have split : SplitResult MaturityRetained.query s mid next root fresh out key entries :=
    ⟨live, oldRow, fun c => (kept.2.2 c).trans (before.2.2 c).symm, kept.2.1, kept.2.2,
      mismatch, nextEmpty, MaturityRetained.reads (FiniteRoot.sentinel depth),
      ⟨congrArg Node.amounts (branchFrame.rows fresh freshModel.bounded),
        fun c => (freshAfter.2.2 c).trans (freshBefore.2.2 c).symm⟩,
      outFacts.2.1, branchWitness, outLevel, representative, slots, outCache,
      MaturityRetained.reads (rebuilt.sound nextEmpty).1⟩
  have fixed : Model next 25 out (join lists) :=
    at_depth rebuilt (by decide) (fun _ => by rw [outLevel]; omega)
  exact ⟨.mismatch root fresh out mid next entries leafReturn
    (MaturityRetained.reads freshBefore.1) split, rebuilt, children, fixed.pinned nextEmpty, fixed,
    split_key_fresh s root entries key live before.2.1 mismatch,
    fun i live => (children i).slot nextEmpty (fits i live)⟩

#print axioms join_splitEntries
#print axioms initial_model
#print axioms at_depth
#print axioms first_model
#print axioms allocated_leaf
#print axioms from_returns

end SplitModel
