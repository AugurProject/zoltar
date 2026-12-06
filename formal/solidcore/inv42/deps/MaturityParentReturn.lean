import MaturityReplacement
import MaturityPersistence

namespace MaturityParentReturn

open MaturityLeaf MaturityPrefix MaturityCollapse MaturityPath MaturityCombined

private theorem replacement_low (path : Word) (digit : Nat) (id : Id) (valid : digit < 4) :
    (replaceSlot path digit id >>> (192 : Nat)) = 0 := by
  apply BitVec.eq_of_getLsbD_eq_iff.mpr
  intro bit bitValid
  have mask : ¬ 192 + bit < 192 := by omega
  have outside : ¬ 192 + bit - 48 * digit < 48 := by omega
  have inserted : id.getLsbD (192 + bit - 48 * digit) = false :=
    BitVec.getLsbD_of_ge _ _ (by omega)
  simp only [replaceSlot, BitVec.getLsbD_ushiftRight, BitVec.getLsbD_or,
    BitVec.getLsbD_and, BitVec.getLsbD_not, BitVec.getLsbD_shiftLeft,
    BitVec.getLsbD_setWidth, BitVec.getLsbD_ofNat, Nat.testBit_two_pow_sub_one,
    mask, outside, inserted]
  simp

private theorem read_packed (packed : Word) (level : BitVec 8) (rep : Key)
    (low : packed >>> (192 : Nat) = 0) :
    let path := packed ||| (level.setWidth 256 <<< (192 : Nat)) |||
      (rep.setWidth 256 <<< (200 : Nat))
    path.extractLsb' 192 8 = level ∧ path.extractLsb' 200 48 = rep ∧
      ∀ i, i < 4 → slotAt path i = slotAt packed i := by
  dsimp only
  have above (b : Nat) : packed.getLsbD (192 + b) = false := by
    simpa [BitVec.getLsbD_ushiftRight] using congrArg (fun w : Word => w.getLsbD b) low
  refine ⟨?_, ?_, ?_⟩
  · apply BitVec.eq_of_getLsbD_eq_iff.mpr
    intro bit valid
    simp only [BitVec.getLsbD_extractLsb', BitVec.getLsbD_or,
      BitVec.getLsbD_shiftLeft, BitVec.getLsbD_setWidth, above]
    simp [valid, show bit < 256 by omega, show 192 + bit < 200 by omega, show 192 + bit < 256 by omega]
  · apply BitVec.eq_of_getLsbD_eq_iff.mpr
    intro bit valid
    have clean : packed.getLsbD (200 + bit) = false := by
      simpa only [show 192 + (8 + bit) = 200 + bit by omega] using above (8 + bit)
    have levelBit := BitVec.getLsbD_of_ge level (200 + bit - 192) (by omega)
    simp only [BitVec.getLsbD_extractLsb', BitVec.getLsbD_or,
      BitVec.getLsbD_shiftLeft, BitVec.getLsbD_setWidth, clean, levelBit]
    simp [valid, show bit < 256 by omega, show 200 + bit < 256 by omega,
      show 200 + bit - 200 = bit by omega]
  · intro i valid
    apply BitVec.eq_of_getLsbD_eq_iff.mpr
    intro bit lt
    have lowBit : 48 * i + bit < 192 := by omega
    simp [slotAt, BitVec.getLsbD_ushiftRight, lt, lowBit,
      show 48 * i + bit < 200 by omega]

private theorem filtered_cache (s : Store) (slots : Nat → Id) (empty : (s.nodes 0).amounts = zero) :
    (liveSlots slots).foldl (fun acc id => acc.plus (s.nodes id).amounts) zero = total s slots := by
  change (s.nodes 0#48).amounts = zero at empty
  by_cases a : slots 0 = 0#48 <;> by_cases b : slots 1 = 0#48 <;>
    by_cases c : slots 2 = 0#48 <;> by_cases d : slots 3 = 0#48 <;>
    simp [liveSlots, total, earlier, a, b, c, d, empty, plus_zero]

private theorem level_word (level : BitVec 8) :
    BitVec.ofNat 256 level.toNat = level.setWidth 256 := by
  apply BitVec.toNat_inj.mp
  rw [BitVec.toNat_setWidth_of_le (by decide), BitVec.toNat_ofNat]
  exact Nat.mod_eq_of_lt (by have bound := level.isLt; omega)

/-- The allocated case reads back the new row. The collapse case identifies
    the unique nonzero slot of the reached parent replacement. -/
inductive ParentGeometry (mid next : Store) (level : BitVec 8) (packed : Word) (out : Id) : Prop where
  | allocated
      (fresh : out = mid.lastId + 1)
      (multiple : 2 ≤ (liveSlots (slotAt packed)).length)
      (nodeLevel : (next.nodes out).level = level)
      (representative : (next.nodes out).key = (mid.nodes ((liveSlots (slotAt packed)).headD 0)).key)
      (slots : ∀ i, i < 4 → child (next.nodes out) i = slotAt packed i) :
      ParentGeometry mid next level packed out
  | surviving (sameStore : next = mid) (i : Nat) (valid : i < 4)
      (live : out ≠ 0) (exactSlot : slotAt packed i = out)
      (others : ∀ j, j < 4 → j ≠ i → slotAt packed j = 0) :
      ParentGeometry mid next level packed out

private theorem surviving_geometry {mid : Store} {packed : Word} {out : Id} {level : BitVec 8}
    (nonempty : ¬ ∀ i, i < 4 → slotAt packed i = 0#48)
    (collapsed : Collapsed (slotAt packed) out) : ParentGeometry mid mid level packed out := by
  cases collapsed with
  | empty allZero => exact (nonempty allZero).elim
  | single i valid live others => exact .surviving rfl i valid live rfl others

/-- Bridge the shared-store decoding of the pinned branch body to the
    existing successful-return witness and recover the stored fields. -/
private theorem decoded_return {mid next : Store} {level : BitVec 8} {packed : Word} {out : Id}
    (low : packed >>> (192 : Nat) = 0)
    (empty : (mid.nodes 0).amounts = zero)
    (nonempty : ¬ ∀ i, i < 4 → slotAt packed i = 0#48)
    (returned : MaturityPersistence.branch mid (BitVec.ofNat 256 level.toNat) packed =
      .returned next out) :
    BranchReturn mid level.toNat packed next out ∧ ParentGeometry mid next level packed out := by
  by_cases small : (liveSlots (slotAt packed)).length < 2
  · simp only [MaturityPersistence.branch, ite_eq_left small, Outcome.returned.injEq] at returned
    obtain ⟨rfl, rfl⟩ := returned
    have collapse : runCollapse MaturityBranch.Imported._branchBody mid (slotAt packed) =
        some (mid, (liveSlots (slotAt packed)).headD 0) := by
      simp [runCollapse, importedCollapseArm, small]
    exact ⟨.collapse _ collapse, surviving_geometry nonempty
      (classified_collapse mid (slotAt packed) _ collapse)⟩
  by_cases full : mid.lastId = 281474976710655#48
  · simp [MaturityPersistence.branch, small, full] at returned
  · have multiple : 2 ≤ (liveSlots (slotAt packed)).length := by omega
    simp only [MaturityPersistence.branch, ite_eq_right small, ite_eq_right full, Outcome.returned.injEq,
      filtered_cache mid (slotAt packed) empty] at returned
    obtain ⟨rfl, rfl⟩ := returned
    refine ⟨BranchReturn.allocate empty multiple full, ?_⟩
    let rep := (mid.nodes ((liveSlots (slotAt packed)).headD 0)).key
    let node : Node := ⟨packed ||| (BitVec.ofNat 256 level.toNat <<< (192 : Nat)) |||
      (rep.setWidth 256 <<< (200 : Nat)), total mid (slotAt packed)⟩
    let row := if mid.lastId + 1#48 = mid.lastId + 1#48 then node
      else mid.nodes (mid.lastId + 1)
    have rowEq : row = node := ite_eq_left rfl
    have fields := read_packed packed level rep low
    refine .allocated rfl multiple ?_ ?_ ?_
    · change row.level = level
      rw [rowEq]
      simpa only [node, Node.level, level_word] using fields.1
    · change row.key = rep
      rw [rowEq]
      simpa only [node, Node.key, level_word] using fields.2.1
    · intro i valid
      change child row i = slotAt packed i
      rw [rowEq, ← slotAt_node]
      simpa only [node, level_word] using fields.2.2 i valid

/-- At the recursive parent, the reached replacement cannot erase every
    slot: the original branch has at least two occupied digits. -/
theorem parent_branch_return {q : Query} {s mid next : Store} {root updated out : Id}
    {key : Key}
    (parent : Branch q s root)
    (empty : (mid.nodes 0).amounts = zero)
    (returned : MaturityPersistence.branch mid (BitVec.ofNat 256 (s.nodes root).level.toNat)
      (replaceSlot (s.nodes root).path (radixDigit key (s.nodes root).level.toNat) updated) =
      .returned next out) :
    let level := (s.nodes root).level
    let packed := replaceSlot (s.nodes root).path (radixDigit key level.toNat) updated
    BranchReturn mid level.toNat packed next out ∧ ParentGeometry mid next level packed out := by
  dsimp only
  have digitValid := radixDigit_lt key (s.nodes root).level.toNat
  refine decoded_return (replacement_low _ _ _ digitValid) empty ?_ returned
  intro allZero
  refine single_replacement_nonempty _ _ (radixDigit key (s.nodes root).level.toNat)
    parent.multiple ?_ allZero
  intro i valid other
  rw [MaturityReplacement.packed_slots _ _ _ _ digitValid valid, ite_eq_right other, slotAt_node]

#print axioms parent_branch_return

/-- Run the decoded branch with the arguments recovered from the pinned tail
    after the selected child returns. -/
def reachedBranch (s : Store) (path : Word) (level : Nat) (key : Key) (updated : Id) : Outcome :=
  match MaturityReplacement.branchArguments path level key updated with
  | some (levelWord, packed) => MaturityPersistence.branch s levelWord packed
  | none => .outsideReachedArm

/-- Build the reached ancestor from a successful return of the decoded tail.
    The caller supplies the structural rebuild and read stability premises. -/
theorem parentReached_checked {q : Query} {key : Key} {delta : Amounts} {s mid next : Store}
    {depth : Nat} {oldChild newChild root out : Id}
    (below : Reached q key delta s depth oldChild mid newChild)
    (parent : Branch q s root)
    (keyBlock : high key (s.nodes root).level.toNat =
      high (s.nodes root).key (s.nodes root).level.toNat)
    (childLower : (s.nodes oldChild).level.toNat < (s.nodes root).level.toNat)
    (oldSelected : child (s.nodes root) (radixDigit key (s.nodes root).level.toNat) = oldChild)
    (sibling : ∀ i, i < 4 → i ≠ radixDigit key (s.nodes root).level.toNat →
      Stable q s next (child (s.nodes root) i))
    (selected : Stable q mid next newChild)
    (midEmpty : (mid.nodes 0).amounts = zero)
    (emptyCache : (next.nodes 0).amounts = zero)
    (emptyQuery : ∀ cutoff, q next 0 cutoff = zero)
    (rebuilt : Rebuild q s next root out
      (replaceSlot (s.nodes root).path (radixDigit key (s.nodes root).level.toNat) newChild))
    (returned : reachedBranch mid (s.nodes root).path (s.nodes root).level.toNat key newChild =
      .returned next out) :
    Reached q key delta s (depth + 1) root next out := by
  simp only [reachedBranch, MaturityReplacement.branch_receives_exact_word] at returned
  have checked := parent_branch_return parent midEmpty returned
  exact MaturityReplacement.parentReached below parent keyBlock childLower oldSelected
    sibling selected emptyCache emptyQuery rebuilt checked.1

#print axioms parentReached_checked

end MaturityParentReturn
