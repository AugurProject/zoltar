import PublicReservations.Projection

namespace Inv67.PublicReservations

open Inv66 Portfolio PublicRun
open OrdinaryPrefixes (Metadata)

def activeRead (m : Metadata) (s : World) (q : Position) (through : Bool) (clock : Nat) :=
  PublicQuote.readCash s.project.active q.toQuestionRow.project through false true
    (m.deadline q.id) m.cutoff clock none

def frozenRead (m : Metadata) (s : World) (q : Position) (cash : Nat) (through sameSource : Bool) (clock : Nat) :=
  PublicQuote.readCash s.project.active q.toQuestionRow.project through false true
    (m.deadline q.id) m.cutoff clock (some ⟨cash,q.units,sameSource⟩)

private theorem cash_mono (cash w carry x y : Nat) (xy : x ≤ y) (yw : y ≤ w) :
    PublicQuote.cashForUnits cash w carry x ≤ PublicQuote.cashForUnits cash w carry y := by
  by_cases x0 : x = 0
  · simp [PublicQuote.cashForUnits,x0]
  have y0 : y ≠ 0 := by omega
  by_cases full : x = w
  · have eq : x = y := by omega
    exact eq ▸ Nat.le_refl _
  by_cases last : y = w
  · simp only [PublicQuote.cashForUnits,ite_eq_right x0,ite_eq_right y0,ite_eq_right full,ite_eq_left last,scaled_eq]
    have cap : x * netCash cash carry / w ≤ netCash cash carry :=
      floor_le (netCash cash carry) w x (by omega)
    apply Nat.div_le_of_le_mul
    exact Nat.le_trans cap (by simp [netCash,Nat.mul_comm])
  · simp only [PublicQuote.cashForUnits,ite_eq_right x0,ite_eq_right y0,ite_eq_right full,ite_eq_right last,scaled_eq]
    exact Nat.div_le_div_right (Nat.div_le_div_right (Nat.mul_le_mul_right _ xy))

private theorem active_bound {m s q} (wf : s.project.WellFormed) (route : Routed m s)
    (member : q ∈ s.rows) (through : Bool) (clock value : Nat)
    (read : activeRead m s q through clock = some value) :
    value ≤ (s.project.active.account q.upper).quote := by
  have mem : q.upper ∈ s.project.active.questions := List.mem_map_of_mem member
  have upper := wf.1.2.1 q.upper mem
  have owned : q.balances.held ≤ q.upper.held := Nat.le_add_right _ _
  have actual : q.toQuestionRow.project.WellFormed := ⟨Nat.le_trans owned upper.1, upper.2⟩
  unfold activeRead at read
  rw [PublicQuote.read_active _ _ _ actual] at read
  by_cases zero : q.balances.held = 0
  · have units : redeemed q.units q.supply q.balances.held = 0 := by
      rw [redeemed_eq q.units q.supply q.balances.held upper.2, zero]; simp
    simp [PublicQuote.activeCash, QuestionRow.project, units, PublicQuote.cashForUnits] at read
    omega
  have deadline := route q member (by have := Nat.pos_of_ne_zero zero; omega)
  simp [deadline] at read
  rw [← PublicQuote.active_source _ _ upper, ← read]
  change PublicQuote.cashForUnits _ _ _ (redeemed q.units q.supply q.balances.held) ≤
    PublicQuote.cashForUnits _ _ _ (redeemed q.units q.supply q.upper.held)
  rw [redeemed_eq q.units q.supply _ upper.2, redeemed_eq q.units q.supply _ upper.2]
  apply cash_mono
  · exact Nat.div_le_div_right (Nat.mul_le_mul_right _ owned)
  · apply Nat.le_trans (floor_le _ _ _ upper.1)
    obtain ⟨l,r,sel⟩ := List.append_of_mem mem
    have cap := wf.1.2.2.1
    simp [sel, units, List.sum_append_nat, Position.upper, QuestionRow.project] at cap
    omega

private theorem frozen_zero {m s q cash} (wf : s.project.WellFormed)
    (member : (q,cash) ∈ s.frozen) (through sameSource : Bool) (clock value : Nat)
    (read : frozenRead m s q cash through sameSource clock = some value) : value = 0 := by
  have mem : (q.upper,cash) ∈ s.project.frozen := List.mem_map_of_mem member
  have empty := wf.2.1 _ mem
  change q.balances.held + q.gifted = 0 at empty
  have zero : q.balances.held = 0 := by omega
  by_cases supply : q.supply = 0
  · simpa [frozenRead, PublicQuote.readCash, QuestionRow.project, supply] using read.symm
  · have ne := Ne.symm supply
    cases sameSource <;> simpa [frozenRead, PublicQuote.readCash, QuestionRow.project, zero,
      supply, ne, PublicQuote.cashForUnits, redeemed] using read.symm

def observed (s : World) (value : Position → Nat) :=
  (s.rows.map value).sum + (s.frozen.map fun e => value e.1).sum

structure Reads (m : Metadata) (s : World) (value : Position → Nat) (clock : Nat) : Prop where
  active : ∀ q ∈ s.rows, ∃ through, activeRead m s q through clock = some (value q)
  frozen : ∀ e ∈ s.frozen, ∃ through sameSource,
    frozenRead m s e.1 e.2 through sameSource clock = some (value e.1)

theorem endpoint {m o cs s value clock} (run : Prefix m o cs s) (empty : Opening o)
    (reads : Reads m s value clock) : observed s value ≤ s.project.quote := by
  obtain ⟨route, wf, _⟩ := project run empty
  have sum_le {α} (xs : List α) (f g : α → Nat) (h : ∀ x ∈ xs, f x ≤ g x) :
      (xs.map f).sum ≤ (xs.map g).sum := by
    induction xs with
    | nil => exact Nat.le_refl _
    | cons x xs ih => exact Nat.add_le_add (h x (by simp)) (ih (fun r hr => h r (by simp [hr])))
  apply Nat.add_le_add
  · change _ ≤ ((s.rows.map Position.upper).map _).sum
    rw [List.map_map]
    apply sum_le
    intro q hq
    obtain ⟨through, h⟩ := reads.active q hq
    exact active_bound wf route hq through clock (value q) h
  · change _ ≤ ((s.frozen.map _).map _).sum
    rw [List.map_map]
    apply sum_le
    rintro ⟨q,c⟩ member
    obtain ⟨through, same, h⟩ := reads.frozen _ member
    have zero := frozen_zero wf member through same clock (value q) h
    simp [zero]

theorem opening_zero {o : World} (empty : Opening o) :
    ∀ q ∈ o.project.active.questions, q.held = 0 := by
  intro q hq
  obtain ⟨row, member, rfl⟩ := List.mem_map.mp hq
  obtain ⟨zero, gifted⟩ := empty.1 _ member
  simp [Position.upper,zero,gifted]

#print axioms endpoint
#print axioms opening_zero

end Inv67.PublicReservations
