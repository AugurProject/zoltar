import Inv51InsertionTree

namespace Inv51.Refresh
open Storage Insertion

private def nodeRead (base : MappingBase) (m : Memory) (id : Id) (field : Field) :
    BitVec field.width :=
  readField field (m (nodeCell base id field.slot))

private def linkField : Side → Field
  | .left => nodeLeft
  | .right => nodeRight

private def readLink (side : Side) (base : MappingBase) (m : Memory) (id : Id) : Id :=
  match side with
  | .left => nodeRead base m id nodeLeft
  | .right => nodeRead base m id nodeRight

private def checkedAdd (width x y : Nat) : Option Nat :=
  if x + y < 2^width then some (x + y) else none

private def checkedLots (l w r : Nat) : Option Nat := do
  let subtotal ← checkedAdd 256 l w
  let total ← checkedAdd 256 subtotal r
  if total < 2^128 then some total else none

/-- Source-ordered reads and masked writes for the uint96 IDs used by the tree.
    The two uint256 additions are checked before the uint128 narrowing. -/
def refreshWrites (base : MappingBase) (m : Memory) (id : Id) : Option Memory := do
  let leftHeight := (nodeRead base m (readLink .left base m id) nodeHeight).toNat
  let rightHeight := (nodeRead base m (readLink .right base m id) nodeHeight).toNat
  let h ← checkedAdd 8 (if leftHeight > rightHeight then leftHeight else rightHeight) 1
  let step := writeNode base m id nodeHeight (BitVec.ofNat 8 h)
  let leftLots := (nodeRead base step (readLink .left base step id) nodeSubtreeLots).toNat
  let ownLots := (readField bidLots (step (bidCell base id bidLots.slot))).toNat
  let rightLots := (nodeRead base step (readLink .right base step id) nodeSubtreeLots).toNat
  let total ← checkedLots leftLots ownLots rightLots
  pure (writeNode base step id nodeSubtreeLots (BitVec.ofNat 128 total))

/-- Field-level `_rotateLeft` or `_rotateRight`: relink the inner child and the old root, then
    refresh the old root before the pivot. -/
def rotateWrites (side : Side) (base : MappingBase) (m : Memory) (id : Id) :
    Option (Id × Memory) := do
  let pivot := readLink side base m id
  let middle := readLink side.opposite base m pivot
  let linked := writeNode base m id (linkField side) (BitVec.ofNat _ middle.toNat)
  let wired := writeNode base linked pivot (linkField side.opposite) (BitVec.ofNat _ id.toNat)
  let step ← refreshWrites base wired id
  let final ← refreshWrites base step pivot
  pure (pivot, final)

private theorem readLink_decoded (side : Side) (base : MappingBase) (m : Memory) (id : Id) :
    readLink side base m id = side.get (decodeNode base m id).links := by
  cases side <;> rfl

private theorem writeLink_field (side : Side) (base : MappingBase) (m : Memory)
    (id value : Id) :
    writeNode base m id (linkField side) (BitVec.ofNat _ value.toNat) =
      writeLink side base m id value := by
  cases side <;> simp [linkField, nodeLeft, nodeRight, writeLink]

private theorem max_cond (l r : Nat) : (if l > r then l else r) = max l r := by
  split <;> omega

private theorem checkedLots_eq (l w r : Nat) :
    checkedLots l w r = if l + w + r < 2^128 then some (l + w + r) else none := by
  by_cases bound : l + w + r < 2^128
  · have first : l + w < 2^256 := by omega
    have second : l + w + r < 2^256 := by omega
    simp [checkedLots, checkedAdd, first, second, bound]
  · by_cases first : l + w < 2^256 <;>
      by_cases second : l + w + r < 2^256 <;>
      simp [checkedLots, checkedAdd, first, second, bound]

/-- Characterize the whole post-memory from pre-state reads, including failure. -/
theorem refreshWrites_prestate (base : MappingBase) (sep : Separated base) (m : Memory)
    (id : Id) :
    refreshWrites base m id =
      if refreshHeight base m id < 2^8 ∧ refreshLots base m id < 2^128 then
        some (writeNode base
          (writeNode base m id nodeHeight (BitVec.ofNat 8 (refreshHeight base m id)))
          id nodeSubtreeLots (BitVec.ofNat 128 (refreshLots base m id)))
      else none := by
  simp only [refreshWrites, max_cond, checkedAdd, checkedLots_eq]
  change (do
    let h ← (if refreshHeight base m id < 2^8 then some (refreshHeight base m id) else none)
    let step := writeNode base m id nodeHeight (BitVec.ofNat 8 h)
    let w ← (if refreshLots base step id < 2^128 then some (refreshLots base step id) else none)
    pure (writeNode base step id nodeSubtreeLots (BitVec.ofNat 128 w))) = _
  simp only [refreshLots_after_height base sep]
  by_cases h : refreshHeight base m id < 2^8 <;>
    by_cases w : refreshLots base m id < 2^128 <;> simp [h, w]

theorem refreshWrites_eq (base : MappingBase) (sep : Separated base) (m : Memory) (id : Id) :
    refreshWrites base m id = Storage.refresh base m id := by
  rw [refreshWrites_prestate base sep]
  simp only [Storage.refresh, refreshLots_after_height base sep]
  by_cases h : refreshHeight base m id < 2^8 <;>
    by_cases w : refreshLots base m id < 2^128 <;> simp [h, w, ge_iff_le, Nat.not_le]

theorem rotateWrites_eq (side : Side) (base : MappingBase) (sep : Separated base)
    (m : Memory) (id : Id) : rotateWrites side base m id = rotate side base m id := by
  simp only [rotateWrites, rotate, rewire, rotationPivot, readLink_decoded, writeLink_field,
    refreshWrites_eq base sep]

/-- The pivot's inner child is the old root. Both caches can therefore be
    read from the final packed state along the links of the represented tree. -/
theorem rotation_cache_reads {base m n id out} {side : Side}
    {b : Entry} {h w : Nat} {l r : Stored}
    (sep : Separated base) (distinct : rotationPivot side base m id ≠ id)
    (run : rotateWrites side base m id = some (out, n))
    (rep : Rep base n out (.node b h w l r)) :
    child side.opposite base n out = id ∧
    height base n id = (match side with | .right => l | .left => r).height ∧
    weight base n id = (match side with | .right => l | .left => r).lots ∧
    height base n out = h ∧ weight base n out = w := by
  obtain ⟨pick, _, _, _, pivot, _⟩ :=
    rotate_success side base sep m n id out distinct ((rotateWrites_eq side base sep m id).symm.trans run)
  have link : child side.opposite base n out = id := by
    unfold child
    rw [pick, pivot]
    cases side <;> rfl
  cases rep with
  | node _ head left right _ _ _ =>
    cases side
    · have eq := head.2.2.2.2.symm.trans link
      exact ⟨link, eq ▸ right.metadata.1, eq ▸ right.metadata.2, head.2.1, head.2.2.1⟩
    · have eq := head.2.2.2.1.symm.trans link
      exact ⟨link, eq ▸ left.metadata.1, eq ▸ left.metadata.2, head.2.1, head.2.2.1⟩

private theorem rotateWrites_return {side base m n id out}
    (run : rotateWrites side base m id = some (out, n)) : out = child side base m id := by
  simp only [rotateWrites, readLink_decoded] at run
  simp only [Bind.bind, Option.bind_eq_some_iff] at run
  obtain ⟨_, _, _, _, pairs⟩ := run
  exact (congrArg Prod.fst (Option.some.inj pairs)).symm

/-- The ordered writes rebuild the represented node even if its old cache is stale. -/
theorem refreshWrites_rep {base m n id a h w l r} (sep : Separated base)
    (rep : Rep base m id (.node a h w l r))
    (run : refreshWrites base m id = some n) :
    Rep base n id (Stored.refresh a l r) ∧ Change base m n (.node a h w l r) :=
  refresh_rep sep rep ((refreshWrites_eq base sep m id).symm.trans run)

theorem rotateWrites_left_rep {base m n id out a b h w j v l mid r}
    (sep : Separated base) (rep : Rep base m id (.node a h w l (.node b j v mid r)))
    (run : rotateWrites .right base m id = some (out, n)) :
    let oldRoot := Stored.refresh a l mid
    let newRoot := Stored.refresh b oldRoot r
    out = child .right base m id ∧
    Rep base n out newRoot ∧
    child .left base n out = id ∧
    height base n id = oldRoot.height ∧ weight base n id = oldRoot.lots ∧
    height base n out = newRoot.height ∧ weight base n out = newRoot.lots ∧
    Change base m n (.node a h w l (.node b j v mid r)) := by
  have success := (rotateWrites_eq .right base sep m id).symm.trans run
  have ⟨final, frame⟩ := rotate_left_rep sep rep success
  have distinct : rotationPivot .right base m id ≠ id := by
    cases rep with
    | node _ head left right offLeft offRight _ =>
      have pick := head.2.2.2.2
      change rotationPivot .right base m id = _ at pick
      rw [pick]
      cases right with
      | node _ pivot _ _ _ _ _ =>
        exact fun eq => offRight (.inl (pivot.id_eq.mpr eq.symm))
  have ⟨link, oldHeight, oldLots, pivotHeight, pivotLots⟩ := rotation_cache_reads sep distinct run final
  exact ⟨rotateWrites_return run, final, link, oldHeight, oldLots, pivotHeight, pivotLots, frame⟩

theorem rotateWrites_right_rep {base m n id out a b h w j v l mid r}
    (sep : Separated base) (rep : Rep base m id (.node a h w (.node b j v l mid) r))
    (run : rotateWrites .left base m id = some (out, n)) :
    let oldRoot := Stored.refresh a mid r
    let newRoot := Stored.refresh b l oldRoot
    out = child .left base m id ∧
    Rep base n out newRoot ∧
    child .right base n out = id ∧
    height base n id = oldRoot.height ∧ weight base n id = oldRoot.lots ∧
    height base n out = newRoot.height ∧ weight base n out = newRoot.lots ∧
    Change base m n (.node a h w (.node b j v l mid) r) := by
  have success := (rotateWrites_eq .left base sep m id).symm.trans run
  have ⟨final, frame⟩ := rotate_right_rep sep rep success
  have distinct : rotationPivot .left base m id ≠ id := by
    cases rep with
    | node _ head left right offLeft offRight _ =>
      have pick := head.2.2.2.1
      change rotationPivot .left base m id = _ at pick
      rw [pick]
      cases left with
      | node _ pivot _ _ _ _ _ =>
        exact fun eq => offLeft (.inl (pivot.id_eq.mpr eq.symm))
  have ⟨link, oldHeight, oldLots, pivotHeight, pivotLots⟩ := rotation_cache_reads sep distinct run final
  exact ⟨rotateWrites_return run, final, link, oldHeight, oldLots, pivotHeight, pivotLots, frame⟩

end Inv51.Refresh
