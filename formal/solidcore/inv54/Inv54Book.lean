import Inv51History

set_option autoImplicit false

namespace Inv54
open Inv51

def demand (entries : List Entry) : Nat := (entries.map (fun b => b.2.2)).sum

def rank (target : Entry) (entries : List Entry) : Nat :=
  demand (entries.filter (fun b => decide (precedes b target)))

def capacity (bid : Entry) (cap inventory floor : Nat) : Nat :=
  min cap (inventory / max bid.2.1 floor)

/-- The decoded _bidPrefix search, totalized with none on a missing target. -/
def bidPrefix (target : Entry) : Stored → Option Nat
  | .empty => none
  | .node bid _ _ left right =>
    if bid.1 = target.1 then some left.lots
    else if precedes target bid then bidPrefix target left
    else (bidPrefix target right).map (fun n => left.lots + bid.2.2 + n)

/-- The decoded _fundedLots traversal, including its running prefix. -/
def funded (cap inventory floor : Nat) : Stored → Nat → Nat
  | .empty, accepted => accepted
  | .node bid _ _ left right, accepted =>
    let before := accepted + left.lots
    let limit := capacity bid cap inventory floor
    if limit < before then funded cap inventory floor left accepted
    else if limit ≤ before + bid.2.2 then limit
    else funded cap inventory floor right (before + bid.2.2)

private theorem demand_append (a b : List Entry) :
    demand (a ++ b) = demand a + demand b := by
  simp [demand]

private theorem demand_entries (t : Tree) : demand t.entries = t.weight := by
  induction t with
  | empty => rfl
  | node id p n l r hl hr =>
    rw [Tree.entries, demand_append, demand_append, hl, hr]
    rfl

private theorem rank_append (target : Entry) (a b : List Entry) :
    rank target (a ++ b) = rank target a + rank target b := by
  simp [rank, demand_append]

private theorem rank_all (target : Entry) (t : Tree)
    (earlier : ∀ b ∈ t.entries, precedes b target) : rank target t.entries = t.weight := by
  rw [← demand_entries]
  unfold rank
  congr 1
  apply List.filter_eq_self.mpr
  simpa using earlier

private theorem rank_none (target : Entry) (t : Tree)
    (later : ∀ b ∈ t.entries, ¬ precedes b target) : rank target t.entries = 0 := by
  unfold rank
  suffices List.filter (fun b => decide (precedes b target)) t.entries = [] by rw [this]; rfl
  apply List.eq_nil_iff_forall_not_mem.mpr
  intro b mem
  obtain ⟨entry, earlier⟩ := List.mem_filter.mp mem
  exact later b entry (of_decide_eq_true earlier)

private theorem asymm {a b : Entry} (h : precedes a b) : ¬ precedes b a := by
  unfold precedes before at *
  omega

private theorem capacity_order {a b : Entry} (h : precedes a b)
    (cap inventory floor : Nat) (positive : 0 < a.2.1) :
    capacity b cap inventory floor ≤ capacity a cap inventory floor := by
  have prices : a.2.1 ≤ b.2.1 := by unfold precedes before at h; omega
  have div := Nat.div_le_div_left (a := inventory)
    (show max a.2.1 floor ≤ max b.2.1 floor by omega) (show 0 < max a.2.1 floor by omega)
  unfold capacity
  omega

private theorem funded_bounds (t : Tree) (cap inventory floor accepted : Nat) :
    accepted ≤ funded cap inventory floor (encode t) accepted ∧
    funded cap inventory floor (encode t) accepted ≤ accepted + t.weight := by
  induction t generalizing accepted with
  | empty => simp [encode, funded, Tree.weight]
  | node id p n l r hl hr =>
    simp only [encode, Stored.refresh, funded, (encoded_metadata l).2.2, Tree.weight]
    split
    · have h := hl accepted
      omega
    · rename_i lower
      split
      · omega
      · have h := hr (accepted + l.weight + n)
        omega

private theorem rank_lt {target : Entry} (entries : List Entry)
    (member : target ∈ entries) (positive : 0 < target.2.2) :
    rank target entries < demand entries := by
  have bound (xs : List Entry) : rank target xs ≤ demand xs := by
    induction xs with
    | nil => simp [rank, demand]
    | cons b bs ih =>
      by_cases h : precedes b target <;> simp [rank, demand, h] at ih ⊢ <;> omega
  induction entries with
  | nil => simp at member
  | cons b bs ih =>
    rcases List.mem_cons.mp member with rfl | tail
    · have h := bound bs
      simp [rank, demand, precedes, before] at h ⊢
      omega
    · have h := ih tail
      by_cases earlier : precedes b target <;>
        simp [rank, demand, earlier] at h ⊢ <;> omega

private theorem rank_cons (target bid : Entry) (tail : List Entry) :
    rank target (bid :: tail) =
      (if precedes bid target then bid.2.2 else 0) + rank target tail := by
  by_cases earlier : precedes bid target <;> simp [rank, demand, earlier]

theorem model_rank (t : Tree) (bid : Entry) (member : bid ∈ t.entries)
    (sorted : t.ordered) (unique : (t.entries.map Prod.fst).Nodup) :
    bidPrefix bid (encode t) = some (rank bid t.entries) := by
  induction t with
  | empty => simp [Tree.entries] at member
  | node i p n l r hl hr =>
    let a : Entry := (i,p,n)
    have entries : (Tree.node i p n l r).entries = l.entries ++ a :: r.entries := by
      simp [Tree.entries, a, List.append_assoc]
    obtain ⟨ls, rs, left, right⟩ := (sorted_node a l r).mp sorted
    rw [entries, List.map_append, List.map_cons] at unique
    obtain ⟨lu, rest, disjoint⟩ := List.nodup_append.mp unique
    obtain ⟨noRootRight, ru⟩ := List.nodup_cons.mp rest
    rw [entries, List.mem_append, List.mem_cons] at member
    rw [entries, rank_append, rank_cons]
    simp only [encode, Stored.refresh, bidPrefix, (encoded_metadata l).2.2]
    change (if a.1 = bid.1 then _ else if precedes bid a then _ else _) = _
    rcases member with inLeft | rfl | inRight
    · have earlier := left bid inLeft
      have neq : a.1 ≠ bid.1 := fun eq =>
        disjoint _ (List.mem_map.mpr ⟨bid, inLeft, eq.symm⟩) _ List.mem_cons_self rfl
      rw [ite_eq_right neq, ite_eq_left earlier, ite_eq_right (asymm earlier), hl inLeft ls lu,
        rank_none bid r (fun b hb => asymm (precedes_trans earlier (right b hb)))]
      simp
    · rw [ite_eq_left rfl, rank_all a l left, rank_none a r (fun b hb => asymm (right b hb))]
      simp [precedes, before]
    · have later := right bid inRight
      have neq : a.1 ≠ bid.1 := fun eq =>
        noRootRight (List.mem_map.mpr ⟨bid, inRight, eq.symm⟩)
      rw [ite_eq_right neq, ite_eq_right (asymm later), ite_eq_left later, hr inRight rs ru,
        rank_all bid l (fun b hb => precedes_trans (left b hb) later)]
      simp [a, Nat.add_assoc]

/-- Computes the rank and decides exclusion on the same encoded AVL tree.
    The offset is the raw number of lots before the active subtree. -/
theorem traversals (t : Tree) (target : Entry) (member : target ∈ t.entries)
    (sorted : t.ordered) (unique : (t.entries.map Prod.fst).Nodup)
    (positive : ∀ b ∈ t.entries, 0 < b.2.1 ∧ 0 < b.2.2)
    (cap inventory floor accepted : Nat) :
    bidPrefix target (encode t) = some (rank target t.entries) ∧
    (funded cap inventory floor (encode t) accepted ≤ accepted + rank target t.entries ↔
      capacity target cap inventory floor ≤ accepted + rank target t.entries) := by
  refine ⟨model_rank t target member sorted unique, ?_⟩
  induction t generalizing accepted with
  | empty => simp [Tree.entries] at member
  | node id p n l r hl hr =>
    let bid : Entry := (id,p,n)
    have entries : (Tree.node id p n l r).entries = l.entries ++ bid :: r.entries := by
      simp [Tree.entries, bid, List.append_assoc]
    rw [entries] at member unique positive ⊢
    obtain ⟨ls, rs, left, right⟩ := (sorted_node bid l r).mp sorted
    rw [List.map_append, List.map_cons] at unique
    obtain ⟨lu, rootRight, _⟩ := List.nodup_append.mp unique
    obtain ⟨_, ru⟩ := List.nodup_cons.mp rootRight
    let offset := accepted + l.weight
    let limit := capacity bid cap inventory floor
    have lb := funded_bounds l cap inventory floor accepted
    have rb := funded_bounds r cap inventory floor (offset + n)
    have lp : ∀ b ∈ l.entries, 0 < b.2.1 ∧ 0 < b.2.2 := fun b h => positive b (by simp [h])
    have rp : ∀ b ∈ r.entries, 0 < b.2.1 ∧ 0 < b.2.2 := fun b h => positive b (by simp [h])
    simp only [encode, Stored.refresh, funded, (encoded_metadata l).2.2]
    change
      ((if limit < offset then funded cap inventory floor (encode l) accepted
        else if limit ≤ offset + n then limit
        else funded cap inventory floor (encode r) (offset + n)) ≤
          accepted + rank target (l.entries ++ bid :: r.entries) ↔
        capacity target cap inventory floor ≤ accepted + rank target (l.entries ++ bid :: r.entries))
    rcases List.mem_append.mp member with inLeft | rest
    · have earlier := left target inLeft
      have endRank : rank target (l.entries ++ bid :: r.entries) = rank target l.entries := by
        rw [rank_append, show bid :: r.entries = [bid] ++ r.entries from rfl, rank_append,
          rank_none target r (fun b h => asymm (precedes_trans earlier (right b h)))]
        simp [rank, demand, asymm earlier]
      have rankBound : rank target l.entries < l.weight := by
        rw [← demand_entries]
        exact rank_lt _ inLeft (lp target inLeft).2
      have excluded := hl inLeft ls lu lp accepted
      have order := capacity_order earlier cap inventory floor (lp target inLeft).1
      rw [endRank]
      split
      · exact excluded
      · split <;> dsimp [offset] at * <;> omega
    · rcases List.mem_cons.mp rest with same | inRight
      · subst target
        have endRank : rank bid (l.entries ++ bid :: r.entries) = l.weight := by
          rw [rank_append, rank_all bid l left, show bid :: r.entries = [bid] ++ r.entries from rfl,
            rank_append, rank_none bid r (fun b h => asymm (right b h))]
          simp [rank, demand, precedes, before]
        have sizePos : 0 < n := (positive bid (List.mem_append_right _ List.mem_cons_self)).2
        rw [endRank]
        change (if limit < offset then _ else _) ≤ offset ↔ limit ≤ offset
        split
        · dsimp [offset] at *; omega
        · split <;> omega
      · have later := right target inRight
        have endRank : rank target (l.entries ++ bid :: r.entries) =
            l.weight + n + rank target r.entries := by
          rw [rank_append, rank_all target l (fun b h => precedes_trans (left b h) later),
            show bid :: r.entries = [bid] ++ r.entries from rfl, rank_append]
          simp [rank, demand, later, bid, Nat.add_assoc]
        have order := capacity_order later cap inventory floor (positive bid (List.mem_append_right _ List.mem_cons_self)).1
        have excluded := hr inRight rs ru rp (offset + n)
        rw [endRank]
        split
        · dsimp [offset] at *; omega
        · split
          · dsimp [offset] at *; omega
          · simpa only [offset, Nat.add_assoc] using excluded

end Inv54
