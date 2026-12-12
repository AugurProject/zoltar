import Inv51History

namespace Inv21
open Inv51

structure Slot where
  entry : Entry
  start : Nat
  deriving DecidableEq

def Slot.stop (s : Slot) : Nat := s.start + s.entry.2.2

def fill (cap start stop : Nat) : Nat := min stop cap - min start cap

def Slot.fill (s : Slot) (cap : Nat) : Nat := Inv21.fill cap s.start s.stop

def slots : Tree → Nat → List Slot
  | .empty, _ => []
  | .node i p n l r, start =>
      let own : Slot := ⟨(i,p,n), start + l.weight⟩
      slots l start ++ [own] ++ slots r own.stop

def removed (cap : Nat) (detached : Nat → Bool) (xs : List Slot) : Nat :=
  (xs.map fun s => if detached s.entry.1 then s.fill cap else 0).sum

def live (cap : Nat) (detached : Nat → Bool) (s : Slot) : Bool :=
  !detached s.entry.1 && decide (0 < s.fill cap)

def eligible (cap : Nat) (detached : Nat → Bool) (cutoff : Nat) (s : Slot) : Bool :=
  decide (cutoff < s.stop) && live cap detached s

def search (cap : Nat) (detached : Nat → Bool) (cache : Nat → Nat)
    (cutoff : Nat) : Tree → Nat → Option Slot
  | .empty, _ => none
  | .node i p n l r, start =>
      let stop := start + (l.weight + n + r.weight)
      let own : Slot := ⟨(i,p,n), start + l.weight⟩
      if stop ≤ cutoff || fill cap start stop - cache i == 0 then none
      else (search cap detached cache cutoff l start).orElse fun _ =>
        if eligible cap detached cutoff own then some own
        else search cap detached cache cutoff r own.stop

/-- Cache correspondence is per subtree and uses its absolute raw offset. -/
def Exact (cap : Nat) (detached : Nat → Bool) (cache : Nat → Nat) : Tree → Nat → Prop
  | .empty, _ => True
  | .node i p n l r, start =>
      let own : Slot := ⟨(i,p,n), start + l.weight⟩
      cache i = removed cap detached (slots (.node i p n l r) start) ∧
        Exact cap detached cache l start ∧ Exact cap detached cache r own.stop

theorem slots_entries (t : Tree) (start : Nat) :
    (slots t start).map Slot.entry = t.entries := by
  induction t generalizing start with
  | empty => rfl
  | node i p n l r hl hr => simp [slots, Tree.entries, hl, hr]

theorem slot_bounds {t : Tree} {start : Nat} {s : Slot} (mem : s ∈ slots t start) :
    start ≤ s.start ∧ s.stop ≤ start + t.weight := by
  induction t generalizing start with
  | empty => simp [slots] at mem
  | node i p n l r hl hr =>
    simp only [slots, List.mem_append, List.mem_singleton] at mem
    rcases mem with (mem | rfl) | mem
    · have h := hl mem
      simp only [Tree.weight]
      omega
    · simp [Slot.stop, Tree.weight]
      omega
    · have h := hr mem
      simp [Slot.stop] at h ⊢
      simp only [Tree.weight]
      omega

theorem slot_order (t : Tree) (start : Nat)
    (positive : ∀ s ∈ slots t start, 0 < s.entry.2.2) :
    (slots t start).Pairwise (fun a b => a.stop < b.stop) := by
  induction t generalizing start with
  | empty => simp [slots]
  | node i p n l r hl hr =>
    let own : Slot := ⟨(i,p,n), start + l.weight⟩
    change (slots l start ++ [own] ++ slots r own.stop).Pairwise _
    have pos (s : Slot) (h : s ∈ slots l start ++ [own] ++ slots r own.stop) :=
      positive s h
    apply List.pairwise_append.mpr
    refine ⟨List.pairwise_append.mpr ⟨hl _ (fun s h => pos s (by simp [h])), by simp, ?_⟩,
      hr _ (fun s h => pos s (by simp [h])), ?_⟩
    · intro a ha b hb
      have := (slot_bounds ha).2
      have hn := pos own (by simp)
      rw [List.mem_singleton.mp hb]
      change 0 < n at hn
      change a.stop < start + l.weight + n
      omega
    · intro a ha b hb
      have br := (slot_bounds hb).1
      have bp := pos b (by simp [hb])
      rcases List.mem_append.mp ha with ha | ha
      · have al := (slot_bounds ha).2
        simp only [Slot.stop] at *
        change start + l.weight + n ≤ b.start at br
        omega
      · rw [List.mem_singleton.mp ha]
        change own.start + own.entry.2.2 < b.start + b.entry.2.2
        change own.start + own.entry.2.2 ≤ b.start at br
        omega

def remaining (cap : Nat) (detached : Nat → Bool) (xs : List Slot) : Nat :=
  (xs.map fun s => if detached s.entry.1 then 0 else s.fill cap).sum

theorem partition_fills (cap : Nat) (detached : Nat → Bool) (xs : List Slot) :
    removed cap detached xs + remaining cap detached xs = (xs.map (·.fill cap)).sum := by
  induction xs with
  | nil => rfl
  | cons s xs ih =>
    simp only [removed, remaining, List.map_cons, List.sum_cons] at *
    split <;> simp_all <;> omega

theorem sum_append (a b : List Nat) : (a ++ b).sum = a.sum + b.sum := by
  induction a with
  | nil => simp
  | cons x a ih => simp [ih, Nat.add_assoc]

theorem total_fill (cap : Nat) (t : Tree) (start : Nat) :
    ((slots t start).map (·.fill cap)).sum = fill cap start (start + t.weight) := by
  induction t generalizing start with
  | empty => simp [slots, Tree.weight, fill]
  | node i p n l r hl hr =>
    simp only [slots, List.map_append, sum_append, List.map_cons,
      List.map_nil, List.sum_cons, List.sum_nil, Nat.add_zero]
    rw [hl, hr]
    simp only [Slot.fill, Slot.stop, Tree.weight, fill, Nat.add_assoc]
    omega

theorem live_weight {cap : Nat} {detached : Nat → Bool} {xs : List Slot} {s : Slot}
    (mem : s ∈ xs) (active : live cap detached s = true) :
    0 < remaining cap detached xs := by
  induction xs with
  | nil => simp at mem
  | cons a xs ih =>
    simp only [remaining, List.map_cons, List.sum_cons]
    rcases List.mem_cons.mp mem with rfl | mem
    · simp [live] at active
      simp only [active.1, Bool.false_eq_true, ite_false]
      omega
    · have h := ih mem
      change 0 < (_ + remaining cap detached xs)
      omega

theorem search_correct (cap : Nat) (detached : Nat → Bool) (cache : Nat → Nat)
    (cutoff : Nat) (t : Tree) (start : Nat) (exactCache : Exact cap detached cache t start) :
    search cap detached cache cutoff t start =
      ((slots t start).filter (eligible cap detached cutoff)).head? := by
  induction t generalizing start with
  | empty => rfl
  | node i p n l r hl hr =>
    let own : Slot := ⟨(i,p,n), start + l.weight⟩
    let tree := Tree.node i p n l r
    obtain ⟨cached, left, right⟩ := exactCache
    change cache i = removed cap detached (slots tree start) at cached
    have weight : fill cap start (start + tree.weight) - cache i =
        remaining cap detached (slots tree start) := by
      rw [← total_fill, ← partition_fills cap detached, ← cached, Nat.add_sub_cancel_left]
    change fill cap start (start + (l.weight + n + r.weight)) - cache i = _ at weight
    simp only [search, weight, beq_iff_eq,
      Bool.or_eq_true, decide_eq_true_eq]
    split
    · rename_i pruned
      suffices (slots tree start).filter (eligible cap detached cutoff) = [] by
        rw [this]
        rfl
      apply List.filter_eq_nil_iff.mpr
      intro s mem
      rcases pruned with h | h
      · have bounds := (slot_bounds mem).2
        change s.stop ≤ start + (l.weight + n + r.weight) at bounds
        have no : ¬ cutoff < s.stop := by omega
        simp [eligible, no]
      · cases enabled : eligible cap detached cutoff s with
        | false => simp
        | true =>
          have active : live cap detached s = true := by
            simp [eligible] at enabled
            exact enabled.2
          have := live_weight mem active
          omega
    · rw [hl _ left, hr _ right]
      change _ = ((slots l start ++ [own] ++ slots r own.stop).filter _).head?
      simp only [List.filter_append, List.head?_append, List.filter_cons, List.filter_nil]
      change (((slots l start).filter _).head?.orElse fun _ =>
        if eligible cap detached cutoff own then some own else ((slots r own.stop).filter _).head?) = _
      cases ((slots l start).filter (eligible cap detached cutoff)).head? <;>
        cases eligible cap detached cutoff own <;> rfl

/-- Loop accumulator of _bidPrefix, combined with the final read of bid lots. -/
def locate (target : Entry) : Tree → Nat → Option Slot
  | .empty, _ => none
  | .node i p n l r, start =>
      let own : Slot := ⟨(i,p,n), start + l.weight⟩
      if target.1 = i then some own
      else if precedes target own.entry then locate target l start
      else locate target r own.stop

theorem locate_correct {t : Tree} {start : Nat} {s : Slot}
    (ordered : t.ordered) (mem : s ∈ slots t start)
    (unique : (t.entries.map Prod.fst).Nodup) :
    locate s.entry t start = some s := by
  induction t generalizing start with
  | empty => simp [slots] at mem
  | node i p n l r hl hr =>
    let own : Slot := ⟨(i,p,n), start + l.weight⟩
    obtain ⟨lo, ro, lb, rb⟩ := (sorted_node own.entry l r).mp ordered
    change s ∈ slots l start ++ [own] ++ slots r own.stop at mem
    have leftUnique : (l.entries.map Prod.fst).Nodup := by
      exact unique.sublist (by simp [Tree.entries])
    have rightUnique : (r.entries.map Prod.fst).Nodup := by
      exact unique.sublist (by simp [Tree.entries])
    have different (xs ys : List Nat) (eq : (Tree.node i p n l r).entries.map Prod.fst = xs ++ i :: ys)
        (id : Nat) (member : id ∈ xs ∨ id ∈ ys) : id ≠ i := by
      rintro rfl
      rw [eq, List.nodup_append] at unique
      rcases member with left | right
      · exact (unique.2.2 id left id List.mem_cons_self) rfl
      · exact (List.nodup_cons.mp unique.2.1).1 right
    have ids : (Tree.node i p n l r).entries.map Prod.fst = l.entries.map Prod.fst ++ i :: r.entries.map Prod.fst := by
      simp [Tree.entries]
    rcases List.mem_append.mp mem with left | right
    · rcases List.mem_append.mp left with left | same
      · have e : s.entry ∈ l.entries := slots_entries l start ▸ List.mem_map_of_mem left
        have ne := different _ _ ids s.entry.1 (Or.inl (List.mem_map_of_mem e))
        simpa [locate, own, ne, lb _ e] using hl lo left leftUnique
      · have eq := List.mem_singleton.mp same
        subst s
        simp [locate, own]
    · have e : s.entry ∈ r.entries := slots_entries r own.stop ▸ List.mem_map_of_mem right
      have ne := different _ _ ids s.entry.1 (Or.inr (List.mem_map_of_mem e))
      have notBefore : ¬ precedes s.entry own.entry := by
        intro h
        have bad := precedes_trans (rb _ e) h
        exact before_irrefl p i bad
      simpa [locate, own, ne, notBefore] using hr ro right rightUnique

def next (cap : Nat) (detached : Nat → Bool) (cache : Nat → Nat)
    (t : Tree) (after : Option Entry) : Option Slot :=
  match after with
  | none => search cap detached cache 0 t 0
  | some target => (locate target t 0).bind fun s => search cap detached cache s.stop t 0

theorem filter_after (p : Slot → Bool) (pre suffix : List Slot) (s : Slot)
    (ordered : (pre ++ s :: suffix).Pairwise (fun a b => a.stop < b.stop)) :
    ((pre ++ s :: suffix).filter fun a => decide (s.stop < a.stop) && p a) =
      suffix.filter p := by
  obtain ⟨_, rest, cross⟩ := List.pairwise_append.mp ordered
  have before : pre.filter (fun a => decide (s.stop < a.stop) && p a) = [] := by
    apply List.filter_eq_nil_iff.mpr
    intro a ha
    have h := cross a ha s (by simp)
    simp [show ¬ s.stop < a.stop by omega]
  rw [List.filter_append, before, List.nil_append]
  simp only [List.filter_cons, Nat.lt_irrefl, decide_false, Bool.false_and, Bool.false_eq_true, ite_false]
  apply List.filter_congr
  intro a ha
  have h := (List.pairwise_cons.mp rest).1 a ha
  simp [h]

theorem next_after {t : Tree} {cap : Nat} {detached : Nat → Bool} {cache : Nat → Nat}
    {s : Slot} {pre post : List Slot} (split : slots t 0 = pre ++ s :: post)
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup)
    (exactCache : Exact cap detached cache t 0) :
    next cap detached cache t (some s.entry) = (post.filter (live cap detached)).head? := by
  have mem : s ∈ slots t 0 := by simp [split]
  simp only [next, locate_correct ordered mem unique, Option.bind]
  rw [search_correct _ _ _ _ _ _ exactCache, split]
  apply congrArg List.head?
  exact filter_after _ _ _ _ (split ▸ slot_order t 0 positive)

theorem next_first {t : Tree} {cap : Nat} {detached : Nat → Bool} {cache : Nat → Nat}
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (exactCache : Exact cap detached cache t 0) :
    next cap detached cache t none = ((slots t 0).filter (live cap detached)).head? := by
  simp only [next, search_correct _ _ _ _ _ _ exactCache]
  apply congrArg List.head?
  apply List.filter_congr
  intro s mem
  have h := positive s mem
  have stop : 0 < s.stop := by simp [Slot.stop]; omega
  simp [eligible, stop]

end Inv21
