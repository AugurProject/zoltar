import Composition

namespace Inv09.ReservationHistory.Examples

open PositionStorage ReadyRead

private def fresh : Store := fun _ => 0
private def first := assign fresh 11 1
private def second := assign first 22 2
private def third := assign second 33 3

private def observed (s : Store) (old amount : Nat) : Nat → Nat → BucketUpdates
  | 0, _ => []
  | fuel + 1, k =>
    if capacity < k then []
    else (k, (changeBucket old amount (bucket s k)).getD 0) ::
      observed s old amount fuel (up k)

private def install (s : Store) (id amount : Nat) : BucketUpdates :=
  observed s (reservation s id) amount 65 (order s id)

private def aUpdates := install third 11 7
private def a := sync third 11 7 aUpdates
private def bUpdates := install a 22 11
private def b := sync a 22 11 bUpdates
private def cUpdates := install b 11 0
private def c := sync b 11 0 cUpdates
private def dUpdates := install c 11 5
private def d := sync c 11 5 dUpdates

private def advance : Nat → Nat → Nat
  | 0, cursor => cursor
  | fuel + 1, cursor => advance fuel (up cursor)

private theorem example_loop (s : Store) (old amount : Nat) (fuel cursor : Nat)
    (positive : 0 < cursor)
    (finished : (advance fuel cursor) > capacity)
    (checked : ∀ i : Fin fuel, advance i.val cursor ≤ capacity →
      (changeBucket old amount (bucket s (advance i cursor))).isSome) :
    Loop s old amount cursor (observed s old amount fuel cursor) := by
  induction fuel generalizing cursor with
  | zero => exact .stop finished
  | succ fuel ih =>
    by_cases past : capacity < cursor
    · simpa only [observed, ite_eq_left past] using
        (Loop.stop past : Loop s old amount cursor [])
    · have checkFirst := checked ⟨0, by omega⟩ (Nat.le_of_not_gt past)
      cases eq : changeBucket old amount (bucket s cursor) with
      | none =>
        change (changeBucket old amount (bucket s cursor)).isSome = true at checkFirst
        simp [eq] at checkFirst
      | some value =>
        simp only [observed, ite_eq_right past, eq, Option.getD_some]
        apply Loop.step positive (Nat.le_of_not_gt past) eq
        apply ih (up cursor) (Nat.lt_trans positive (up_gt positive))
        · simpa only [advance] using finished
        · intro i guard
          exact checked ⟨i.val + 1, Nat.succ_lt_succ i.isLt⟩ guard

-- Each example uses the full uint64 tree, with checked bucket writes at each visit.
set_option maxRecDepth 8192 in
set_option maxHeartbeats 0 in
private theorem dHistory : History d
    (updated c (updated b (updated a (updated third (fun _ => 0) 11 7) 22 11) 11 0) 11 5) := by
  have h0 : History fresh (fun _ => 0) := .fresh (fun _ => rfl) (fun _ => rfl) (fun _ => rfl)
  have h1 : History first (fun _ => 0) := h0.assign (next_assignment (last := 0)
    (fun _ => Nat.le_refl _) (by decide) rfl)
  have h2 : History second (fun _ => 0) := h1.assign (next_assignment (last := 1)
    (fun other => by
      unfold first
      rw [assign_order]
      change (if other = 11 then 1 else 0) ≤ 1
      by_cases eq : other = 11 <;> simp [eq]) (by decide) rfl)
  have h3 : History third (fun _ => 0) := h2.assign (next_assignment (last := 2)
    (fun other => by
      unfold second first
      simp only [assign_order]
      change (if other = 22 then 2 else if other = 11 then 1 else 0) ≤ 2
      by_cases eq : other = 22 <;> by_cases otherEq : other = 11 <;> simp [eq, otherEq])
    (by decide) rfl)
  have ha := h3.sync (Sync.changed (id := 11) (amount := 7) (by decide) (by decide) (by decide)
    (example_loop third 0 7 65 1 (by decide) (by decide) (by decide)))
  have hb := ha.sync (Sync.changed (id := 22) (amount := 11) (by decide) (by decide) (by decide)
    (example_loop a 0 11 65 2 (by decide) (by decide) (by decide)))
  have hc := hb.sync (Sync.changed (id := 11) (amount := 0) (by decide) (by decide) (by decide)
    (example_loop b 7 0 65 1 (by decide) (by decide) (by decide)))
  exact hc.sync (Sync.changed (id := 11) (amount := 5) (by decide) (by decide) (by decide)
    (example_loop c 0 5 65 1 (by decide) (by decide) (by decide)))

set_option maxRecDepth 8192
set_option maxHeartbeats 0

example : queuedAhead (order b 33) (bucket b) 65 = some 18 := by decide
example : queuedAhead (order c 33) (bucket c) 65 = some 11 := by decide
example : queuedAhead (order d 33) (bucket d) 65 = some 16 := by decide
example : queuedAhead (order d 22) (bucket d) 65 = some 5 := by decide
example : queuedAhead (order d 11) (bucket d) 65 = some 0 := by decide
example : queuedAhead (order d 99) (bucket d) 65 = some 0 := by decide
example : reservation d 22 = 11 :=
  (read_point (id := 22) (leftFuel := 65) (rightFuel := 65) (left := 5) (right := 16)
    (value := 11) dHistory (by decide) (by decide) (by decide) (by decide)).symm

example : (16 : Int) = pointPrefix
    (updated c (updated b (updated a (updated third (fun _ => 0) 11 7) 22 11) 11 0) 11 5) 2 :=
  ahead_read (id := 33) (fuel := 65) dHistory (by decide)

end Inv09.ReservationHistory.Examples
