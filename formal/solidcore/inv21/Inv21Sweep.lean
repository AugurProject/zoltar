import Inv21Cursor

namespace Inv21
open Inv51

def Extends (old new : Nat → Bool) : Prop :=
  ∀ id, old id = true → new id = true

theorem live_before {cap : Nat} {old new : Nat → Bool} (transition : Extends old new)
    {s : Slot} (active : live cap new s = true) : live cap old s = true := by
  simp [live] at active ⊢
  refine ⟨?_, active.2⟩
  cases h : old s.entry.1
  · rfl
  · simp [transition _ h] at active

/-- The suffix represented by the public cursor, including cursors that have detached. -/
def Suffix (book : List Slot) (after : Option Entry) (xs : List Slot) : Prop :=
  match after with
  | none => book = xs
  | some target => ∃ pre s, target = s.entry ∧ book = pre ++ s :: xs

theorem next_suffix {t : Tree} {cap : Nat} {detached : Nat → Bool} {cache : Nat → Nat}
    {after : Option Entry} {xs : List Slot}
    (suffix : Suffix (slots t 0) after xs)
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup)
    (exactCache : Exact cap detached cache t 0) :
    next cap detached cache t after = xs.find? (live cap detached) := by
  cases after with
  | none =>
    change slots t 0 = xs at suffix
    simpa [suffix] using next_first positive exactCache
  | some target =>
    obtain ⟨pre, s, rfl, split⟩ := suffix
    simpa using next_after split positive ordered unique exactCache

/-- The state observed at each successive call on the same frozen book. -/
structure CallSchedule (t : Tree) (cap : Nat) where
  detached : Nat → Nat → Bool
  cache : Nat → Nat → Nat
  exactCache : ∀ i, Exact cap (detached i) (cache i) t 0
  monotone : ∀ i, Extends (detached i) (detached (i + 1))

/-- The trace uses successive schedule snapshots, passes each returned entry
    as the next cursor, and stops on the first zero. -/
inductive Sweep (t : Tree) (cap : Nat) (schedule : CallSchedule t cap) :
    Nat → Option Entry → List Slot → List Slot → Prop
  | stop {i after xs}
      (call : next cap (schedule.detached i) (schedule.cache i) t after = none) :
      Sweep t cap schedule i after xs []
  | visit {i after pre s post rest}
      (call : next cap (schedule.detached i) (schedule.cache i) t after = some s)
      (restOfSweep : Sweep t cap schedule (i + 1) (some s.entry) post rest) :
      Sweep t cap schedule i after (pre ++ s :: post) (s :: rest)

theorem suffix_advance {book xs pre post : List Slot} {after : Option Entry} {s : Slot}
    (suffix : Suffix book after xs) (split : xs = pre ++ s :: post) :
    Suffix book (some s.entry) post := by
  cases after with
  | none => exact ⟨pre, s, rfl, suffix.trans split⟩
  | some target =>
    obtain ⟨front, cursor, _, splitBook⟩ := suffix
    exact ⟨front ++ cursor :: pre, s, rfl, by simpa [split, List.append_assoc] using splitBook⟩

theorem sweep_terminates {t : Tree} {cap : Nat} (schedule : CallSchedule t cap)
    {i : Nat} {after : Option Entry} {xs : List Slot}
    (suffix : Suffix (slots t 0) after xs)
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup) :
    ∃ out, Sweep t cap schedule i after xs out := by
  have call := next_suffix suffix positive ordered unique (schedule.exactCache i)
  cases h : xs.find? (live cap (schedule.detached i)) with
  | none => exact ⟨[], .stop (call.trans h)⟩
  | some s =>
    obtain ⟨_, pre, post, split, _⟩ := List.find?_eq_some_iff_append.mp h
    have shorter : post.length < xs.length := by simp [split]; omega
    obtain ⟨rest, tail⟩ := sweep_terminates schedule (i := i + 1)
      (suffix_advance suffix split) positive ordered unique
    exact ⟨s :: rest, split ▸ (Sweep.visit (call.trans h) tail)⟩
termination_by xs.length

/-- Decomposition at the first qualifying slot. Uniqueness of slot ends makes
    the suffix of a returned slot independent of its detachment state. -/
theorem split_unique {xs pre post pre' post' : List Slot} {s : Slot}
    (ordered : xs.Pairwise (fun a b => a.stop < b.stop))
    (h : xs = pre ++ s :: post) (h' : xs = pre' ++ s :: post') :
    post = post' := by
  have a := filter_after (fun _ => true) pre post s (h ▸ ordered)
  have b := filter_after (fun _ => true) pre' post' s (h' ▸ ordered)
  rw [← h] at a
  rw [← h'] at b
  have clean (ys : List Slot) : ys.filter (fun _ => true) = ys := by
    induction ys with
    | nil => rfl
    | cons x ys ih => simp [ih]
  simpa only [clean] using a.symm.trans b

theorem sweep_complete {t : Tree} {cap : Nat} {after : Option Entry} {xs out : List Slot}
    {i : Nat} {schedule : CallSchedule t cap}
    (run : Sweep t cap schedule i after xs out)
    (suffix : Suffix (slots t 0) after xs)
    (positive : ∀ a ∈ slots t 0, 0 < a.entry.2.2)
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup) :
    let initial := schedule.detached i
    let final := schedule.detached (i + out.length)
    out.Sublist (xs.filter (live cap initial)) ∧
      (xs.filter (live cap final)).Sublist out ∧ Extends initial final := by
  induction run with
  | @stop i after xs call =>
    rw [next_suffix suffix positive ordered unique (schedule.exactCache i)] at call
    have empty := List.filter_eq_nil_iff.mpr (List.find?_eq_none.mp call)
    simp [empty, Extends]
  | @visit i after pre s post rest call tail ih =>
    rw [next_suffix suffix positive ordered unique (schedule.exactCache i)] at call
    obtain ⟨active, missed, later, split, skipped⟩ := List.find?_eq_some_iff_append.mp call
    have postEq := split_unique (slot_order t 0 positive |>.sublist (by
        cases after with
        | none =>
          change slots t 0 = pre ++ s :: post at suffix
          rw [suffix]
          exact List.Sublist.refl _
        | some target =>
          obtain ⟨front, cursor, _, splitBook⟩ := suffix
          rw [splitBook]
          exact (List.Sublist.refl _ |>.cons cursor).trans (List.sublist_append_right front _))) rfl split
    subst later
    let detached := schedule.detached i
    let updated := schedule.detached (i + 1)
    let final := schedule.detached (i + 1 + rest.length)
    have terminal : i + (s :: rest).length = i + 1 + rest.length := by simp; omega
    dsimp only
    rw [terminal]
    obtain ⟨sub, cover, extended⟩ := ih (suffix_advance suffix rfl)
    have step := schedule.monotone i
    have mono : Extends detached final := fun id h => extended id (step id h)
    have oldPrefix : missed.filter (live cap detached) = [] :=
      List.filter_eq_nil_iff.mpr (by simpa using skipped)
    have finalPrefix : missed.filter (live cap final) = [] := by
      apply List.filter_eq_nil_iff.mpr
      exact fun a ha h => (List.filter_eq_nil_iff.mp oldPrefix a ha) (live_before mono h)
    have postSub : (post.filter (live cap updated)).Sublist (post.filter (live cap detached)) :=
      List.sublist_filter_iff.mpr ⟨_, List.filter_sublist, (List.filter_eq_self.mpr
        (fun a ha => live_before step (List.mem_filter.mp ha).2)).symm⟩
    refine ⟨?_, ?_, mono⟩
    · rw [split, List.filter_append, oldPrefix, List.nil_append, List.filter_cons_of_pos active]
      exact (sub.trans postSub).cons_cons _
    · rw [split, List.filter_append, finalPrefix, List.nil_append]
      cases h : live cap (schedule.detached (i + 1 + rest.length)) s
      · simpa [List.filter_cons, h] using cover.cons s
      · simpa [List.filter_cons, h] using cover.cons_cons s

theorem sweep_priority {t : Tree} {xs out : List Slot} {detached : Nat → Bool}
    (ordered : t.ordered) (unique : (t.entries.map Prod.fst).Nodup)
    (suffix : xs.Sublist (slots t 0)) (visits : out.Sublist (xs.filter (live cap detached))) :
    (out.map Slot.entry).Pairwise precedes ∧ (out.map fun s => s.entry.1).Nodup := by
  have sub := (visits.trans List.filter_sublist).trans suffix
  have entries := sub.map Slot.entry
  rw [slots_entries] at entries
  exact ⟨ordered.sublist entries, unique.sublist (by simpa [List.map_map, Function.comp_def] using entries.map Prod.fst)⟩

end Inv21
