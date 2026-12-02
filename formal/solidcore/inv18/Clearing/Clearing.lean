import RankedBook
import OrdinalPrices
import FundedFloorOrder

namespace Inv18.Clearing

open Inv51 FixedPrefix Inv18.Book Inv18.OrdinalPrices

/-- All per-bid reads used to identify ordinal prices come from the same
    table that supplies the traversal. -/
theorem table_of_rows {inorder lots price cache} (t : Tree)
    (rows : Rows inorder lots price cache t) :
    TableConsistent t.entries lots price := by
  induction t with
  | empty => intro bid h; simp [Tree.entries] at h
  | node id p n l r il ir =>
    obtain ⟨_, _, _, own, key, _, _, hl, hr⟩ := rows
    intro bid member
    simp only [Tree.entries, List.mem_append, List.mem_singleton] at member
    rcases member with (left | rfl) | right
    · exact il hl bid left
    · exact ⟨own, key⟩
    · exact ir hr bid right

theorem catalogue {inorder lots price cache} (t : Tree)
    (rows : Rows inorder lots price cache t) (sorted : t.entries.Pairwise precedes)
    (cap inventory floor higher : Nat) (raised : floor ≤ higher) :
    let fill := Inv54.funded cap inventory floor (encode t) 0
    let feasible := PrefixFeasible t.weight cap inventory floor (selectedMinimum t.entries)
    feasible fill ∧ (∀ j, feasible j → j ≤ fill) ∧
      Inv54.funded cap inventory higher (encode t) 0 ≤ fill := by
  obtain ⟨ids, _, weight, valid⟩ := row_facts t rows
  obtain ⟨intervals, monotone⟩ := selectedMinimum_spec t.entries lots price sorted (table_of_rows t rows)
  rw [← ids] at intervals monotone
  have greatest := funded_greatest inorder lots price cache _ (shape t) cap inventory floor
    valid intervals monotone
  have floors := funded_floor_antitone inorder lots price cache _ (shape t) cap inventory floor higher
    valid intervals monotone raised
  rw [ids, weight, funded_eq t rows] at greatest
  rw [funded_eq t rows, funded_eq t rows] at floors
  exact ⟨greatest.1, greatest.2, floors⟩

end Inv18.Clearing

#print axioms Inv18.Clearing.catalogue
