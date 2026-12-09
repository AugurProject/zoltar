import Inv51History

/-! Claimed winning lots on the frozen auction tree.

`SecurityPoolRepairAuction.claimBid` (main `4e35331bcc`) marks a bid claimed once. When the
bid's filled lots `f` are positive it walks the frozen tree from the root and adds `f` to
`claimedWinningLots` of every node on the search path to the bid, ending at the bid's own node.
`claimStep` projects that statement sequence. `Claims` is the history from finalization:
bids claimed before finalization carry no lots, and later calls either claim a new bid or
leave both the flags and the counters unchanged. -/

namespace Inv51

/-- The filled lots of the claimed bids in a list of entries. -/
def claimedSum (claimed : Nat → Bool) (fill : Nat → Nat) : List Entry → Nat
  | [] => 0
  | e :: es => (if claimed e.1 then fill e.1 else 0) + claimedSum claimed fill es

/-- Every node's counter equals the filled lots of the claimed bids in its subtree. -/
def Matches (claimed : Nat → Bool) (fill : Nat → Nat) (counter : Nat → Nat) : Tree → Prop
  | .empty => True
  | .node i p n l r =>
    counter i = claimedSum claimed fill (Tree.node i p n l r).entries ∧
      Matches claimed fill counter l ∧ Matches claimed fill counter r

def bump (counter : Nat → Nat) (i amount : Nat) : Nat → Nat :=
  fun k => if k = i then counter k + amount else counter k

/-- The `claimBid` loop: add at the current node, stop at the bid, otherwise descend by
    `_before(bidId, id)`. -/
def walk (b : Entry) (amount : Nat) (counter : Nat → Nat) : Tree → (Nat → Nat)
  | .empty => counter
  | .node i p n l r =>
    if b.1 = i then bump counter i amount
    else if precedes b (i,p,n) then walk b amount (bump counter i amount) l
    else walk b amount (bump counter i amount) r

def mark (claimed : Nat → Bool) (id : Nat) : Nat → Bool :=
  fun k => if k = id then true else claimed k

/-- A first claim of `b`: set the flag; with positive fill, walk the path. -/
def claimStep (t : Tree) (fill : Nat → Nat) (claimed : Nat → Bool) (counter : Nat → Nat)
    (b : Entry) : (Nat → Bool) × (Nat → Nat) :=
  (mark claimed b.1, if fill b.1 = 0 then counter else walk b (fill b.1) counter t)

inductive Claims (t : Tree) (fill : Nat → Nat) : (Nat → Bool) → (Nat → Nat) → Prop
  /-- At finalization no counter has been written; bids claimed before it fill no lots. -/
  | start (claimed : Nat → Bool) (zero : ∀ e ∈ t.entries, claimed e.1 = true → fill e.1 = 0) :
      Claims t fill claimed (fun _ => 0)
  | claim {claimed counter} (b : Entry) (previous : Claims t fill claimed counter)
      (mem : b ∈ t.entries) (fresh : claimed b.1 = false) :
      Claims t fill (claimStep t fill claimed counter b).1 (claimStep t fill claimed counter b).2
  /-- Repeated claims, refunds, views and reverted calls write neither flags nor counters. -/
  | unchanged {claimed counter} (previous : Claims t fill claimed counter) :
      Claims t fill claimed counter

theorem claimedSum_append (c : Nat → Bool) (f : Nat → Nat) (xs ys : List Entry) :
    claimedSum c f (xs ++ ys) = claimedSum c f xs + claimedSum c f ys := by
  induction xs with
  | nil => simp [claimedSum]
  | cons e es ih => simp only [List.cons_append, claimedSum, ih]; omega

theorem claimedSum_absent (c : Nat → Bool) (f : Nat → Nat) (id : Nat) (es : List Entry)
    (absent : ∀ e ∈ es, e.1 ≠ id) : claimedSum (mark c id) f es = claimedSum c f es := by
  induction es with
  | nil => rfl
  | cons e es ih =>
    have ne : e.1 ≠ id := absent e (by simp)
    simp only [claimedSum, mark, ne, ite_false]
    rw [ih (fun x hx => absent x (by simp [hx]))]

theorem claimedSum_present (c : Nat → Bool) (f : Nat → Nat) (b : Entry) (es : List Entry)
    (mem : b ∈ es) (unique : (es.map Prod.fst).Nodup) (fresh : c b.1 = false) :
    claimedSum (mark c b.1) f es = claimedSum c f es + f b.1 := by
  induction es with
  | nil => cases mem
  | cons e es ih =>
    simp only [List.map_cons, List.nodup_cons] at unique
    rcases List.mem_cons.mp mem with h | h
    · subst h
      have absent : ∀ x ∈ es, x.1 ≠ b.1 := by
        intro x hx same
        exact unique.1 (List.mem_map.mpr ⟨x, hx, same⟩)
      simp only [claimedSum, mark, ite_true, fresh]
      rw [claimedSum_absent c f b.1 es absent]
      simp
      omega
    · have ne : e.1 ≠ b.1 := by
        intro same
        exact unique.1 (List.mem_map.mpr ⟨b, h, same.symm⟩)
      simp only [claimedSum, mark, ne, ite_false]
      rw [ih h unique.2]
      omega

theorem claimedSum_zero (c : Nat → Bool) (f : Nat → Nat) (es : List Entry)
    (zero : ∀ e ∈ es, c e.1 = true → f e.1 = 0) : claimedSum c f es = 0 := by
  induction es with
  | nil => rfl
  | cons e es ih =>
    simp only [claimedSum]
    rw [ih (fun x hx => zero x (by simp [hx]))]
    by_cases h : c e.1 = true
    · simp [h, zero e (by simp) h]
    · simp [h]

theorem claimedSum_mark_zero (c : Nat → Bool) (f : Nat → Nat) (id : Nat) (es : List Entry)
    (zero : f id = 0) : claimedSum (mark c id) f es = claimedSum c f es := by
  induction es with
  | nil => rfl
  | cons e es ih =>
    simp only [claimedSum, ih]
    by_cases h : e.1 = id
    · subst h; simp [mark, zero]
    · simp [mark, h]

/-- Counters that agree on the tree's ids, with the same flags, match alike. -/
theorem matches_congr (c : Nat → Bool) (f : Nat → Nat) (counter other : Nat → Nat) (t : Tree)
    (same : ∀ e ∈ t.entries, other e.1 = counter e.1) (m : Matches c f counter t) :
    Matches c f other t := by
  induction t with
  | empty => trivial
  | node i p n l r IL IR =>
    obtain ⟨here, ml, mr⟩ := m
    refine ⟨?_, IL (fun e he => same e (by simp [Tree.entries, he])) ml,
      IR (fun e he => same e (by simp [Tree.entries, he])) mr⟩
    rw [same (i,p,n) (by simp [Tree.entries]), here]

/-- Marking a bid outside the subtree, and changing counters outside it, keeps matching. -/
theorem matches_frame (c : Nat → Bool) (f : Nat → Nat) (counter other : Nat → Nat) (id : Nat)
    (t : Tree) (absent : ∀ e ∈ t.entries, e.1 ≠ id)
    (same : ∀ e ∈ t.entries, other e.1 = counter e.1) (m : Matches c f counter t) :
    Matches (mark c id) f other t := by
  induction t with
  | empty => trivial
  | node i p n l r IL IR =>
    obtain ⟨here, ml, mr⟩ := m
    refine ⟨?_, IL (fun e he => absent e (by simp [Tree.entries, he]))
        (fun e he => same e (by simp [Tree.entries, he])) ml,
      IR (fun e he => absent e (by simp [Tree.entries, he]))
        (fun e he => same e (by simp [Tree.entries, he])) mr⟩
    rw [same (i,p,n) (by simp [Tree.entries]), here, claimedSum_absent c f id _ absent]

/-- The walk changes only counters of ids in the tree. -/
theorem walk_outside (b : Entry) (amount : Nat) (counter : Nat → Nat) (t : Tree) (k : Nat)
    (absent : ∀ e ∈ t.entries, e.1 ≠ k) : walk b amount counter t k = counter k := by
  induction t generalizing counter with
  | empty => rfl
  | node i p n l r IL IR =>
    have ne : k ≠ i := fun h => absent (i,p,n) (by simp [Tree.entries]) h.symm
    have bumped : bump counter i amount k = counter k := by simp [bump, ne]
    simp only [walk]
    split
    · exact bumped
    · split
      · rw [IL _ (fun e he => absent e (by simp [Tree.entries, he]))]; exact bumped
      · rw [IR _ (fun e he => absent e (by simp [Tree.entries, he]))]; exact bumped

private theorem precedes_irrefl (a : Entry) : ¬ precedes a a := before_irrefl _ _

theorem walk_matches (c : Nat → Bool) (f : Nat → Nat) (b : Entry) (t : Tree)
    (sorted : t.ordered) (unique : (t.entries.map Prod.fst).Nodup) (mem : b ∈ t.entries)
    (fresh : c b.1 = false) (counter : Nat → Nat) (m : Matches c f counter t) :
    Matches (mark c b.1) f (walk b (f b.1) counter t) t := by
  induction t generalizing counter with
  | empty => cases mem
  | node i p n l r IL IR =>
    let a : Entry := (i,p,n)
    obtain ⟨L, R, left, right⟩ := (sorted_node a l r).mp sorted
    have entries : (Tree.node i p n l r).entries = l.entries ++ [a] ++ r.entries := rfl
    rw [entries, List.map_append, List.map_append] at unique
    have uL : (l.entries.map Prod.fst).Nodup := (List.nodup_append.mp (List.nodup_append.mp unique).1).1
    have uR : (r.entries.map Prod.fst).Nodup := (List.nodup_append.mp unique).2.1
    have notL : ∀ e ∈ l.entries, e.1 ≠ i := by
      intro e he same
      have := (List.nodup_append.mp (List.nodup_append.mp unique).1).2.2
      exact this _ (List.mem_map.mpr ⟨e, he, rfl⟩) i (by simp [a]) same
    have notR : ∀ e ∈ r.entries, e.1 ≠ i := by
      intro e he same
      have := (List.nodup_append.mp unique).2.2
      exact this i (by simp [a]) _ (List.mem_map.mpr ⟨e, he, rfl⟩) same.symm
    have apart : ∀ x ∈ l.entries, ∀ y ∈ r.entries, x.1 ≠ y.1 := by
      intro x hx y hy same
      have := (List.nodup_append.mp unique).2.2
      exact this x.1 (by simp [List.mem_map.mpr ⟨x, hx, rfl⟩]) y.1 (List.mem_map.mpr ⟨y, hy, rfl⟩) same
    obtain ⟨here, ml, mr⟩ := m
    have uNode : ((Tree.node i p n l r).entries.map Prod.fst).Nodup := by
      rw [entries, List.map_append, List.map_append]; exact unique
    simp only [walk]
    split
    · -- The bid is this node.
      rename_i hb
      have isA : b = a := by
        rcases List.mem_append.mp mem with h | h
        · rcases List.mem_append.mp h with h | h
          · exact absurd hb (notL b h)
          · simpa using h
        · exact absurd hb (notR b h)
      refine ⟨?_, matches_frame c f counter _ b.1 l (fun e he => hb ▸ notL e he)
          (fun e he => by simp [bump, notL e he]) ml,
        matches_frame c f counter _ b.1 r (fun e he => hb ▸ notR e he)
          (fun e he => by simp [bump, notR e he]) mr⟩
      rw [claimedSum_present c f b _ mem uNode fresh]
      simp [bump, here]
    · rename_i hb
      split
      · -- The bid ranks before this node, so it lies in the left subtree.
        rename_i before
        have inL : b ∈ l.entries := by
          rcases List.mem_append.mp mem with h | h
          · rcases List.mem_append.mp h with h | h
            · exact h
            · have : b = a := by simpa using h
              exact absurd (this ▸ rfl : b.1 = i) hb
          · exact absurd (precedes_trans before (right b h)) (precedes_irrefl b)
        have mlb : Matches c f (bump counter i (f b.1)) l :=
          matches_congr c f counter _ l (fun e he => by simp [bump, notL e he]) ml
        refine ⟨?_, IL L uL inL _ mlb, ?_⟩
        · rw [walk_outside b (f b.1) _ l i (fun e he => notL e he)]
          rw [claimedSum_present c f b _ mem uNode fresh]
          simp [bump, here]
        · refine matches_frame c f counter _ b.1 r (fun e he same => apart b inL e he same.symm) ?_ mr
          intro e he
          rw [walk_outside b (f b.1) _ l e.1 (fun x hx same => apart x hx e he same)]
          simp [bump, notR e he]
      · -- Otherwise it lies in the right subtree.
        rename_i notBefore
        have inR : b ∈ r.entries := by
          rcases List.mem_append.mp mem with h | h
          · rcases List.mem_append.mp h with h | h
            · exact absurd (left b h) notBefore
            · have : b = a := by simpa using h
              exact absurd (this ▸ rfl : b.1 = i) hb
          · exact h
        have mrb : Matches c f (bump counter i (f b.1)) r :=
          matches_congr c f counter _ r (fun e he => by simp [bump, notR e he]) mr
        refine ⟨?_, ?_, IR R uR inR _ mrb⟩
        · rw [walk_outside b (f b.1) _ r i (fun e he => notR e he)]
          rw [claimedSum_present c f b _ mem uNode fresh]
          simp [bump, here]
        · refine matches_frame c f counter _ b.1 l (fun e he same => apart e he b inR same) ?_ ml
          intro e he
          rw [walk_outside b (f b.1) _ r e.1 (fun x hx same => apart e he x hx same.symm)]
          simp [bump, notL e he]

/-- Claimed winning lots after finalization: every node's counter equals the filled lots of
    the claimed bids in its subtree, for every claim history on an ordered tree with
    distinct ids. -/
theorem claims_match (t : Tree) (f : Nat → Nat) (sorted : t.ordered)
    (unique : (t.entries.map Prod.fst).Nodup) {c : Nat → Bool} {counter : Nat → Nat}
    (h : Claims t f c counter) : Matches c f counter t := by
  induction h with
  | start c zero =>
    have : ∀ (s : Tree), (∀ e ∈ s.entries, e ∈ t.entries) → Matches c f (fun _ => 0) s := by
      intro s sub
      induction s with
      | empty => trivial
      | node i p n l r IL IR =>
        refine ⟨(claimedSum_zero c f _ (fun e he => zero e (sub e he))).symm,
          IL (fun e he => sub e (by simp [Tree.entries, he])),
          IR (fun e he => sub e (by simp [Tree.entries, he]))⟩
    exact this t (fun e he => he)
  | @claim prior earlier b _ mem fresh IH =>
    unfold claimStep
    by_cases zero : f b.1 = 0
    · simp only [zero, ite_true]
      -- A zero-fill claim only sets the flag, and the flag adds nothing to any sum.
      have : ∀ (s : Tree), Matches prior f earlier s → Matches (mark prior b.1) f earlier s := by
        intro s ms
        induction s with
        | empty => trivial
        | node i p n l r IL IR =>
          obtain ⟨here, ml, mr⟩ := ms
          exact ⟨by rw [claimedSum_mark_zero prior f b.1 _ zero, here], IL ml, IR mr⟩
      exact this t IH
    · simp only [zero, ite_false]
      exact walk_matches prior f b t sorted unique mem fresh earlier IH
  | unchanged _ IH => exact IH

end Inv51
