import Inv21Sweep

namespace Inv21
open Inv51

def detach (old : Nat → Bool) (target : Nat) (id : Nat) : Bool :=
  if id = target then true else old id

theorem detach_extends (old : Nat → Bool) (target : Nat) : Extends old (detach old target) := by
  intro id h
  simp [detach, h]

theorem detach_filter (cap : Nat) (old : Nat → Bool) (target : Nat) (xs : List Slot) :
    xs.filter (live cap (detach old target)) =
      (xs.filter (live cap old)).filter (fun s => decide (s.entry.1 ≠ target)) := by
  rw [List.filter_filter]
  apply List.filter_congr
  intro s _
  by_cases h : s.entry.1 = target <;> simp [live, detach, h]

theorem removed_delta (cap : Nat) (old : Nat → Bool) (s : Slot) (xs : List Slot)
    (fresh : old s.entry.1 = false) (unique : (xs.map fun a => a.entry.1).Nodup)
    (sameSlot : ∀ a ∈ xs, a.entry.1 = s.entry.1 → a = s) :
    removed cap (detach old s.entry.1) xs =
      removed cap old xs + if s ∈ xs then s.fill cap else 0 := by
  induction xs with
  | nil => simp [removed]
  | cons a xs ih =>
    obtain ⟨absent, tailUnique⟩ := List.nodup_cons.mp unique
    have tail := ih tailUnique (fun b hb => sameSlot b (List.mem_cons_of_mem _ hb))
    by_cases id : a.entry.1 = s.entry.1
    · have eq := sameSlot a List.mem_cons_self id
      subst a
      have notMem : s ∉ xs := fun mem => absent (List.mem_map_of_mem mem)
      simp [notMem] at tail
      change (if detach old s.entry.1 s.entry.1 then s.fill cap else 0) + removed cap (detach old s.entry.1) xs =
        (if old s.entry.1 then s.fill cap else 0) + removed cap old xs + (if s ∈ s :: xs then s.fill cap else 0)
      rw [tail]
      simp [detach, fresh, Nat.add_comm]
    · have ne : s ≠ a := fun eq => id (congrArg (fun x : Slot => x.entry.1) eq).symm
      simp only [removed, List.map_cons, List.sum_cons, List.mem_cons, ne, false_or] at ⊢
      rw [show detach old s.entry.1 a.entry.1 = old a.entry.1 from ite_eq_right id]
      change _ + removed cap (detach old s.entry.1) xs = _ + removed cap old xs + _
      rw [tail, Nat.add_assoc]

/-- Observable writes of _removeFees. It adds the target fill once at each
    ancestor and at the target, with an identity frame on every other node. -/
def Writes (s : Slot) (amount : Nat) (cache updated : Nat → Nat) : Tree → Nat → Prop
  | .empty, _ => True
  | .node i p n l r, start =>
      let own : Slot := ⟨(i,p,n), start + l.weight⟩
      updated i = cache i + (if s ∈ slots (.node i p n l r) start then amount else 0) ∧
        Writes s amount cache updated l start ∧ Writes s amount cache updated r own.stop

theorem writes_preserve (cap : Nat) (old : Nat → Bool) (cache updated : Nat → Nat)
    (s : Slot) (t : Tree) (start : Nat)
    (fresh : old s.entry.1 = false)
    (unique : ((slots t start).map fun a => a.entry.1).Nodup)
    (sameSlot : ∀ a ∈ slots t start, a.entry.1 = s.entry.1 → a = s)
    (prior : Exact cap old cache t start)
    (writes : Writes s (s.fill cap) cache updated t start) :
    Exact cap (detach old s.entry.1) updated t start := by
  induction t generalizing start with
  | empty => trivial
  | node i p n l r hl hr =>
    let own : Slot := ⟨(i,p,n), start + l.weight⟩
    obtain ⟨root, left, right⟩ := prior
    obtain ⟨write, writeLeft, writeRight⟩ := writes
    refine ⟨?_, hl _ ?_ ?_ left writeLeft, hr _ ?_ ?_ right writeRight⟩
    · rw [removed_delta _ _ _ _ fresh unique sameSlot, write, root]
    · exact unique.sublist (by simp [slots])
    · exact fun a ha => sameSlot a (by simp [slots, ha])
    · exact unique.sublist (by simp [slots])
    · exact fun a ha => sameSlot a (List.mem_append_right _ ha)

theorem initial_exact (cap : Nat) (t : Tree) (start : Nat) :
    Exact cap (fun _ => false) (fun _ => 0) t start := by
  have zero (xs : List Slot) : removed cap (fun _ => false) xs = 0 := by
    induction xs with
    | nil => rfl
    | cons a xs ih =>
      change 0 + removed cap (fun _ => false) xs = 0
      simp [ih]
  induction t generalizing start with
  | empty => trivial
  | node i p n l r hl hr => exact ⟨(zero _).symm, hl _, hr _⟩

/-- Refund bookkeeping is separate from the flag the cursor reads. -/
structure Flags where
  settled : Nat → Bool
  feesRemoved : Nat → Bool

def Flags.refund (state : Flags) (id : Nat) : Flags :=
  { state with settled := detach state.settled id }

theorem refund_cursor (state : Flags) (id cap : Nat) (t : Tree) (cache : Nat → Nat)
    (after : Option Entry) :
    next cap (state.refund id).feesRemoved cache t after =
      next cap state.feesRemoved cache t after := rfl

theorem unique_slot {xs : List Slot} (unique : (xs.map fun a => a.entry.1).Nodup)
    {a b : Slot} (ha : a ∈ xs) (hb : b ∈ xs) (id : a.entry.1 = b.entry.1) : a = b := by
  induction xs with
  | nil => simp at ha
  | cons s xs ih =>
    obtain ⟨absent, tail⟩ := List.nodup_cons.mp unique
    rcases List.mem_cons.mp ha with atHead | inTail
    · subst s
      rcases List.mem_cons.mp hb with hb | hb
      · exact hb.symm
      · apply False.elim ∘ absent
        change a.entry.1 ∈ xs.map (fun x => x.entry.1)
        rw [id]
        exact List.mem_map_of_mem hb
    · rcases List.mem_cons.mp hb with hb | hb
      · subst s
        apply False.elim ∘ absent
        change b.entry.1 ∈ xs.map (fun x => x.entry.1)
        rw [← id]
        exact List.mem_map_of_mem inTail
      · exact ih tail inTail hb

theorem claim_next {t : Tree} {cap : Nat} {s : Slot} {after : Option Entry} {xs : List Slot}
    {old : Nat → Bool} {cache updated : Nat → Nat}
    (target : s ∈ slots t 0)
    (fresh : old s.entry.1 = false)
    (prior : Exact cap old cache t 0)
    (writes : Writes s (s.fill cap) cache updated t 0)
    (suffix : Suffix (slots t 0) after xs)
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup) :
    next cap (detach old s.entry.1) updated t after =
      ((xs.filter (live cap old)).filter (fun a => decide (a.entry.1 ≠ s.entry.1))).head? := by
  have uniqueSlots : ((slots t 0).map fun a => a.entry.1).Nodup := by
    simpa [List.map_map, Function.comp_def] using
      (show (((slots t 0).map Slot.entry).map Prod.fst).Nodup by simpa [slots_entries] using unique)
  have exactCache := writes_preserve cap old cache updated s t 0 fresh uniqueSlots
    (fun a ha id => unique_slot uniqueSlots ha target id) prior writes
  rw [next_suffix suffix positive ordered unique exactCache, ← List.head?_filter, detach_filter]

theorem stable_sweep {t : Tree} {cap : Nat} {detached : Nat → Bool} {cache : Nat → Nat}
    {after : Option Entry} {xs : List Slot}
    (suffix : Suffix (slots t 0) after xs)
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup)
    (exactCache : Exact cap detached cache t 0) :
    Sweep t cap ⟨fun _ => detached, fun _ => cache, fun _ => exactCache, fun _ _ h => h⟩
      0 after xs (xs.filter (live cap detached)) := by
  let schedule : CallSchedule t cap :=
    ⟨fun _ => detached, fun _ => cache, fun _ => exactCache, fun _ _ h => h⟩
  obtain ⟨out, run⟩ := sweep_terminates schedule (i := 0) suffix positive ordered unique
  obtain ⟨sub, cover, _⟩ := sweep_complete run suffix positive ordered unique
  have eq : out = xs.filter (live cap detached) := sub.eq_of_length_le cover.length_le
  exact eq ▸ run

/-- Compose the cursor result with the published reachable INV-51 tree.
    Positive lot sizes are justified separately by successful submission. -/
theorem reachable_sweep {auction : Auction} {t : Tree} {cap : Nat}
    (reachable : Reachable auction) (decoded : auction.root = encode t)
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (schedule : CallSchedule t cap) :
    ∃ visits, Sweep t cap schedule 0 none (slots t 0) visits ∧
      visits.length + 1 ≤ ((slots t 0).filter (live cap (schedule.detached 0))).length + 1 ∧
      (visits.map Slot.entry).Pairwise precedes ∧
      (visits.map fun a => a.entry.1).Nodup ∧
      visits.Sublist ((slots t 0).filter (live cap (schedule.detached 0))) ∧
      ((slots t 0).filter (live cap (schedule.detached visits.length))).Sublist visits := by
  obtain ⟨_, tree, root, _, ordered, _, unique, _, _⟩ := reachable_invariant reachable
  have eq : tree = t := by
    simpa only [(encoded_metadata tree).1, (encoded_metadata t).1] using
      congrArg Stored.erase (root.symm.trans decoded)
  subst tree
  have suffix : Suffix (slots t 0) none (slots t 0) := rfl
  obtain ⟨visits, run⟩ := sweep_terminates schedule (i := 0) suffix positive ordered unique
  obtain ⟨onlyEligible, allSurvivors, _⟩ := sweep_complete run suffix positive ordered unique
  obtain ⟨priority, noRepeats⟩ := sweep_priority ordered unique (List.Sublist.refl _) onlyEligible
  exact ⟨visits, run, Nat.add_le_add_right onlyEligible.length_le 1,
    priority, noRepeats, onlyEligible, by simpa using allSurvivors⟩

end Inv21
