import GreatestPrefix
import Inv54Book

namespace Inv18.Book

open Inv51 FixedPrefix

def shape : Tree → BidTree
  | .empty => .empty
  | .node id _ _ l r => .node id (shape l) (shape r)

/-- Each row gives the list of IDs at this cursor and the three economic
    quantities observed in the bid and node tables. -/
def Rows (inorder : Nat → List Nat) (lots price cache : Nat → Nat) : Tree → Prop
  | .empty => inorder 0 = [] ∧ cache 0 = 0
  | .node id p n l r =>
    id ≠ 0 ∧ 0 < n ∧ 0 < p ∧ lots id = n ∧ price id = p ∧
    inorder id = l.entries.map Prod.fst ++ [id] ++ r.entries.map Prod.fst ∧
    cache id = l.weight + n + r.weight ∧
    Rows inorder lots price cache l ∧ Rows inorder lots price cache r

theorem row_facts {inorder lots price cache} (t : Tree) (rows : Rows inorder lots price cache t) :
    inorder (shape t).cursor = t.entries.map Prod.fst ∧
    cache (shape t).cursor = t.weight ∧
    lotSum lots (t.entries.map Prod.fst) = t.weight ∧
    (shape t).Valid inorder lots price cache := by
  induction t with
  | empty => exact ⟨rows.1, rows.2, rfl, rows⟩
  | node id p n l r il ir =>
    obtain ⟨live, pos, priced, own, key, list, cached, hl, hr⟩ := rows
    obtain ⟨ll, _, wl, vl⟩ := il hl
    obtain ⟨lr, _, wr, vr⟩ := ir hr
    have sum : lotSum lots ((l.entries.map Prod.fst ++ [id]) ++ r.entries.map Prod.fst) =
        l.weight + n + r.weight := by
      unfold lotSum at wl wr ⊢
      simp only [List.map_append, List.sum_append_nat, List.map_cons, List.map_nil,
        List.sum_cons, List.sum_nil, Nat.add_zero, wl, wr, own]
    simp only [shape, BidTree.cursor, Tree.entries, Tree.weight, List.map_append,
      List.map_cons, List.map_nil, BidTree.Valid]
    exact ⟨list, cached, sum, live, own.symm ▸ pos, key.symm ▸ priced,
      by change inorder id = inorder (shape l).cursor ++ [id] ++ inorder (shape r).cursor
         rw [ll, lr, list], by rw [list, sum, cached], vl, vr⟩

theorem funded_eq {inorder lots price cache} (t : Tree) (rows : Rows inorder lots price cache t)
    (cap inventory floor accepted : Nat) :
    (shape t).funded lots price cache cap inventory floor accepted =
      Inv54.funded cap inventory floor (encode t) accepted := by
  induction t generalizing accepted with
  | empty => rfl
  | node id p n l r il ir =>
    obtain ⟨_, _, _, own, key, _, _, hl, hr⟩ := rows
    simp only [shape, BidTree.funded, encode, Stored.refresh, Inv54.funded, Inv54.capacity,
      (encoded_metadata l).2.2, key, own, (row_facts l hl).2.1, il hl, ir hr]

end Inv18.Book

#print axioms Inv18.Book.row_facts
#print axioms Inv18.Book.funded_eq
