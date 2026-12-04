import Lean
set_option maxRecDepth 8192
set_option maxHeartbeats 4000000
namespace Inv51
/-- Empty height zero; a singleton bid has height one. -/
inductive Tree where
 /-- The empty subtree, modeling the zero sentinel ID. -/
 | empty
 /-- A bid with its ID, minimum price and lot count, above its left and right subtrees. -/
 | node (id price lots : Nat) (left right : Tree)
deriving Repr, DecidableEq
/-- Height with the sentinel at zero: one more than the taller child. -/
def Tree.height : Tree → Nat
 | .empty => 0
 | .node _ _ _ l r => max l.height r.height + 1
/-- Number of bids in the tree. -/
def Tree.size : Tree → Nat
 | .empty => 0
 | .node _ _ _ l r => l.size + r.size + 1
/-- Total lots over all bids in the tree, the value cached as `subtreeLots`. -/
def Tree.weight : Tree → Nat
 | .empty => 0
 | .node _ _ n l r => l.weight + n + r.weight
/-- AVL balance: at every node the child heights differ by at most one. -/
def Tree.balanced : Tree → Prop
 | .empty => True
 | .node _ _ _ l r => l.balanced ∧ r.balanced ∧ l.height ≤ r.height + 1 ∧ r.height ≤ l.height + 1
/-- Exact minimum bid count at a given AVL height, not a logarithmic approximation. -/
def minimum : Nat → Nat
 | 0 => 0
 | 1 => 1
 | n+2 => minimum (n+1) + minimum n + 1
theorem minimum_step (n : Nat) : minimum n ≤ minimum (n+1) := by
 cases n with
 | zero => decide
 | succ n => simp only [minimum]; omega
theorem minimum_mono {a b : Nat} (h : a ≤ b) : minimum a ≤ minimum b := by
 induction h with
 | refl => exact Nat.le_refl _
 | step h ih => exact Nat.le_trans ih (minimum_step _)
theorem minimum_children (a b : Nat) (ab : a ≤ b+1) (ba : b ≤ a+1) :
 minimum (max a b+1) ≤ minimum a + minimum b+1 := by
 cases a with
 | zero => cases b with
   | zero => decide
   | succ b =>
     have z : b=0 := by omega
     subst b
     decide
 | succ a =>
   cases b with
   | zero =>
     have z : a=0 := by omega
     subst a
     decide
   | succ b =>
     by_cases h : a ≤ b
     · rw [Nat.max_eq_right (by omega : a+1 ≤ b+1), minimum]
       have low := minimum_mono (by omega : b ≤ a+1)
       omega
     · rw [Nat.max_eq_left (by omega : b+1 ≤ a+1), minimum]
       have low := minimum_mono (by omega : a ≤ b+1)
       omega
theorem size_lower (t : Tree) (valid : t.balanced) : minimum t.height ≤ t.size := by
 induction t with
 | empty => exact Nat.le_refl 0
 | node id p n l r L R =>
   obtain ⟨hl,hr,ab,ba⟩ := valid
   have a := L hl
   have b := R hr
   have c := minimum_children l.height r.height ab ba
   simp only [Tree.height,Tree.size]
   omega
theorem maximum_height (t : Tree) (valid : t.balanced) (count : t.size ≤ 2^96-1) : t.height ≤ 137 := by
 have low := size_lower t valid
 have cutoff : 2^96-1 < minimum 138 := by decide
 by_cases h : t.height ≤ 137
 · exact h
 have m := minimum_mono (by omega : 138 ≤ t.height)
 omega
theorem exact_cutoff :
    minimum 137 = 50095301248058391139327916260 ∧
    minimum 138 = 81055900096023504197206408604 := by decide

end Inv51
