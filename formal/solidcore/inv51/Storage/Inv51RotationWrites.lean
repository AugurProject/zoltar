import Inv51Refresh

namespace Inv51.Storage

/-- Side of a child link. -/
inductive Side where
  /-- The left link. -/
  | left
  /-- The right link. -/
  | right

/-- The other side. -/
def Side.opposite : Side → Side
  | .left => .right
  | .right => .left

/-- Reads the link on this side. -/
def Side.get : Side → Links → Id
  | .left => Links.left
  | .right => Links.right

/-- Replaces the link on this side. -/
def Side.set (side : Side) (links : Links) (id : Id) : Links :=
  match side with
  | .left => { links with left := id }
  | .right => { links with right := id }

/-- Stores the link on `side` of node `id`. -/
def writeLink (side : Side) (base : MappingBase) (memory : Memory) (id value : Id) : Memory :=
  match side with
  | .left => writeNode base memory id nodeLeft value
  | .right => writeNode base memory id nodeRight value

theorem writeLink_decoded (side : Side) (base : MappingBase) (apart : Separated base)
    (memory : Memory) (id value : Id) :
    decodeNode base (writeLink side base memory id value) id =
      { decodeNode base memory id with links := side.set (decodeNode base memory id).links value } := by
  cases side
  · exact write_left_decoded base apart ..
  · exact write_right_decoded base apart ..

theorem writeLink_other (side : Side) (base : MappingBase) (apart : Separated base)
    (memory : Memory) (id other value : Id) (distinct : other ≠ id) :
    decodeNode base (writeLink side base memory id value) other = decodeNode base memory other := by
  cases side
  · exact decodeNode_other base apart _ _ _ _ _ (by decide) distinct
  · exact decodeNode_other base apart _ _ _ _ _ (by decide) distinct

theorem writeLink_bid (side : Side) (base : MappingBase) (apart : Separated base)
    (memory : Memory) (id other value : Id) (slot : Nat) (valid : slot < 3) :
    writeLink side base memory id value (bidCell base other slot) = memory (bidCell base other slot) := by
  cases side
  · exact writeNode_bid base apart _ _ _ _ _ _ (by decide) valid
  · exact writeNode_bid base apart _ _ _ _ _ _ (by decide) valid

/-- Child of `id` on `side`, which the rotation lifts to the root. -/
def rotationPivot (side : Side) (base : MappingBase) (memory : Memory) (id : Id) : Id :=
  side.get (decodeNode base memory id).links

/-- Link writes of a rotation: the inner child of the pivot moves under `id`, then `id` moves
    under the pivot. -/
def rewire (side : Side) (base : MappingBase) (memory : Memory) (id : Id) : Memory :=
  let pivot := rotationPivot side base memory id
  let middle := side.opposite.get (decodeNode base memory pivot).links
  let rootLinked := writeLink side base memory id middle
  writeLink side.opposite base rootLinked pivot id

/-- A left rotation takes the right child as pivot, and vice versa. -/
def rotate (side : Side) (base : MappingBase) (memory : Memory) (id : Id) :
    Option (Id × Memory) := do
  let pivot := rotationPivot side base memory id
  let afterRoot ← refresh base (rewire side base memory id) id
  let afterPivot ← refresh base afterRoot pivot
  pure (pivot, afterPivot)

/-- `_rotateLeft`, whose pivot is the right child. -/
def rotateLeft := rotate .right
/-- `_rotateRight`, whose pivot is the left child. -/
def rotateRight := rotate .left

theorem rewire_decoded (side : Side) (base : MappingBase) (apart : Separated base)
    (memory : Memory) (id : Id)
    (distinct : rotationPivot side base memory id ≠ id) :
    let pivot := rotationPivot side base memory id
    let root := decodeNode base memory id
    let child := decodeNode base memory pivot
    let wired := rewire side base memory id
    decodeNode base wired id = { root with links := side.set root.links (side.opposite.get child.links) } ∧
    decodeNode base wired pivot = { child with links := side.opposite.set child.links id } ∧
    (∀ other, other ≠ id → other ≠ pivot → decodeNode base wired other = decodeNode base memory other) ∧
    (∀ other slot, slot < 3 → wired (bidCell base other slot) = memory (bidCell base other slot)) := by
  dsimp only
  unfold rewire
  refine ⟨?_, ?_, ?_, ?_⟩
  · rw [writeLink_other side.opposite base apart _ _ _ _ distinct.symm,
        writeLink_decoded side base apart]
  · rw [writeLink_decoded side.opposite base apart,
        writeLink_other side base apart _ _ _ _ distinct]
  · intro other notRoot notPivot
    rw [writeLink_other side.opposite base apart _ _ _ _ notPivot,
        writeLink_other side base apart _ _ _ _ notRoot]
  · intro other slot valid
    rw [writeLink_bid side.opposite base apart _ _ _ _ _ valid,
        writeLink_bid side base apart _ _ _ _ _ valid]

theorem rotate_success (side : Side) (base : MappingBase) (apart : Separated base)
    (memory result : Memory) (id returned : Id)
    (distinct : rotationPivot side base memory id ≠ id)
    (success : rotate side base memory id = some (returned, result)) :
    let pivot := rotationPivot side base memory id
    let root := decodeNode base memory id
    let child := decodeNode base memory pivot
    let wired := rewire side base memory id
    returned = pivot ∧ ∃ afterRoot,
      refresh base wired id = some afterRoot ∧
      decodeNode base result id =
        ({ root with links := side.set root.links (side.opposite.get child.links) } : Node).cache
          (refreshHeight base wired id) (refreshLots base wired id) ∧
      decodeNode base result pivot =
        ({ child with links := side.opposite.set child.links id } : Node).cache
          (refreshHeight base afterRoot pivot) (refreshLots base afterRoot pivot) ∧
      (∀ other, other ≠ id → other ≠ pivot →
        decodeNode base result other = decodeNode base memory other) ∧
      (∀ other slot, slot < 3 → result (bidCell base other slot) = memory (bidCell base other slot)) := by
  dsimp only
  unfold rotate at success
  cases first : refresh base (rewire side base memory id) id with
  | none => simp [first] at success
  | some afterRoot =>
    cases second : refresh base afterRoot (rotationPivot side base memory id) with
    | none => simp [first, second] at success
    | some afterPivot =>
      simp [first, second] at success
      obtain ⟨rfl, rfl⟩ := success
      have ⟨root, pivot, others, bids⟩ := rewire_decoded side base apart memory id distinct
      have ⟨_, _, rootCache, rootOthers, rootBids⟩ := refresh_success base apart _ _ _ first
      have ⟨_, _, pivotCache, pivotOthers, pivotBids⟩ := refresh_success base apart _ _ _ second
      exact ⟨rfl, afterRoot, rfl,
        by rw [pivotOthers id distinct.symm, rootCache, root],
        by rw [pivotCache, rootOthers _ distinct, pivot],
        fun other notRoot notPivot =>
          (pivotOthers other notPivot).trans ((rootOthers other notRoot).trans (others other notRoot notPivot)),
        fun other slot valid =>
          (pivotBids other slot valid).trans ((rootBids other slot valid).trans (bids other slot valid))⟩

end Inv51.Storage
