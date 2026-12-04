import Inv51Traversal

namespace Inv51

/-- Logical storage after decoding links and packed fields. Each nonempty
    constructor carries the values read from the node and bid mappings. -/
inductive Stored where
  /-- The zero sentinel, whose decoded height and lots are zero. -/
  | empty
  /-- A node with its bid entry, cached height, cached subtree lots and decoded children. -/
  | node (entry : Entry) (height lots : Nat) (left right : Stored)

/-- Cached height, zero at the sentinel. -/
def Stored.height : Stored → Nat
  | .empty => 0
  | .node _ h _ _ _ => h

/-- Cached subtree lots, zero at the sentinel. -/
def Stored.lots : Stored → Nat
  | .empty => 0
  | .node _ _ w _ _ => w

/-- Drops the caches, leaving the logical tree. -/
def Stored.erase : Stored → Tree
  | .empty => .empty
  | .node a _ _ l r => branch a l.erase r.erase

/-- Mirrors `_refresh`: recomputes the height and subtree lots of `a` from the child caches and
    its own lots. -/
def Stored.refresh (a : Entry) (l r : Stored) : Stored :=
  .node a (max l.height r.height + 1) (l.lots + a.2.2 + r.lots) l r

/-- Storage for a logical tree with every cache refreshed bottom-up. -/
def encode : Tree → Stored
  | .empty => .empty
  | .node i p n l r => Stored.refresh (i,p,n) (encode l) (encode r)

theorem encoded_metadata (t : Tree) :
    (encode t).erase = t ∧ (encode t).height = t.height ∧ (encode t).lots = t.weight := by
  induction t with
  | empty => exact ⟨rfl,rfl,rfl⟩
  | node i p n l r IL IR =>
    change branch (i,p,n) (encode l).erase (encode r).erase = .node i p n l r ∧
      max (encode l).height (encode r).height + 1 = max l.height r.height + 1 ∧
      (encode l).lots + n + (encode r).lots = l.weight + n + r.weight
    rw [IL.1, IR.1, IL.2.1, IR.2.1, IL.2.2, IR.2.2]
    exact ⟨rfl,rfl,rfl⟩

/-- Mirrors `_rotateLeft`: the right child becomes the root, and the old root is refreshed
    before the pivot. -/
def Stored.rotateLeft : Stored → Stored
  | .node a _ _ l (.node b _ _ m r) => refresh b (refresh a l m) r
  | t => t

/-- Mirrors `_rotateRight`: the left child becomes the root, and the old root is refreshed
    before the pivot. -/
def Stored.rotateRight : Stored → Stored
  | .node b _ _ (.node a _ _ l m) r => refresh a l (refresh b m r)
  | t => t

theorem encoded_left (t : Tree) : (encode t).rotateLeft = encode (rotateLeft t) := by
  cases t with
  | empty => rfl
  | node i p n l r =>
    cases r <;> rfl

theorem encoded_right (t : Tree) : (encode t).rotateRight = encode (rotateRight t) := by
  cases t with
  | empty => rfl
  | node i p n l r =>
    cases l <;> rfl

/-- Entry at the root, or `(0, 0, 0)` at the sentinel. -/
def Stored.rootEntry : Stored → Entry
  | .empty => (0,0,0)
  | .node a _ _ _ _ => a

theorem encoded_entry (t : Tree) : (encode t).rootEntry = rootEntry t := by
  cases t <;> rfl

/-- Replaces the left link and keeps the node caches. The sentinel is unchanged. -/
def Stored.setLeft (t left : Stored) : Stored :=
  match t with
  | .empty => .empty
  | .node a h w _ r => .node a h w left r

/-- Replaces the right link and keeps the node caches. The sentinel is unchanged. -/
def Stored.setRight (t right : Stored) : Stored :=
  match t with
  | .empty => .empty
  | .node a h w l _ => .node a h w l right

/-- The parent is refreshed before either height guard. In each rotation
    the old root is refreshed before the pivot. -/
def Stored.repair (x a : Entry) (l r : Stored) : Stored :=
  let refreshed := refresh a l r
  if l.height > r.height + 1 then
    (if precedes x l.rootEntry then refreshed else refreshed.setLeft l.rotateLeft).rotateRight
  else if r.height > l.height + 1 then
    (if precedes x r.rootEntry then refreshed.setRight r.rotateRight else refreshed).rotateLeft
  else refreshed

theorem encoded_repair (x a : Entry) (l r : Tree) :
    Stored.repair x a (encode l) (encode r) = encode (repair x a l r) := by
  unfold Stored.repair repair
  rw [(encoded_metadata l).2.1, (encoded_metadata r).2.1, encoded_entry, encoded_entry]
  split
  · rename_i heavy
    split
    · exact encoded_right (branch a l r)
    · rw [encoded_left]
      have nonempty : rotateLeft l ≠ .empty := by
        cases l with
        | empty => simp [Tree.height] at heavy
        | node i p n u v => cases v <;> simp [rotateLeft, leftAfter]
      cases he : rotateLeft l with
      | empty => exact (nonempty he).elim
      | node i p n u v => rfl
  · split
    · rename_i heavy
      split
      · rw [encoded_right]
        have nonempty : rotateRight r ≠ .empty := by
          cases r with
          | empty => simp [Tree.height] at heavy
          | node i p n u v => cases u <;> simp [rotateRight, leftBefore]
        cases he : rotateRight r with
        | empty => exact (nonempty he).elim
        | node i p n u v => rfl
      · exact encoded_left (branch a l r)
    · rfl

/-- Mirrors `_insert`: the sentinel becomes a leaf of height one carrying its own lots;
    otherwise descend by `precedes` and repair the parent. -/
def Stored.insert (x : Entry) : Stored → Stored
  | .empty => .node x 1 x.2.2 .empty .empty
  | .node a _ _ l r =>
    if precedes x a then repair x a (insert x l) r
    else repair x a l (insert x r)

theorem encoded_insert (x : Entry) (t : Tree) :
    (encode t).insert x = encode (insert x t) := by
  induction t with
  | empty => simp [encode, Stored.insert, insert, Stored.refresh, Stored.height, Stored.lots]
  | node i p n l r IL IR =>
    simp only [encode, Stored.refresh, Stored.insert, insert, IL, IR]
    split <;> exact encoded_repair ..

/-- All decoded nodes, including the zero sentinel, satisfy the catalogue
    metadata equations and the balance inequalities. -/
def Stored.valid : Stored → Prop
  | .empty => True
  | .node a h w l r =>
    h = max l.height r.height + 1 ∧
    w = l.lots + a.2.2 + r.lots ∧
    l.height ≤ r.height + 1 ∧ r.height ≤ l.height + 1 ∧ l.valid ∧ r.valid

theorem encoded_valid (t : Tree) (balanced : t.balanced) : (encode t).valid := by
  induction t with
  | empty => trivial
  | node i p n l r IL IR =>
    obtain ⟨L,R,lr,rl⟩ := balanced
    exact ⟨rfl,rfl,by simpa only [(encoded_metadata l).2.1, (encoded_metadata r).2.1],
      by simpa only [(encoded_metadata l).2.1, (encoded_metadata r).2.1], IL L, IR R⟩

end Inv51
