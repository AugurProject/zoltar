import Lean

namespace Inv67.ScheduledClaims

/-- Settlement and actor quantities for one registered question. Other questions may
    change the shared exchange rate without modifying these fields. -/
structure Row where
  held : Nat
  units : Nat
  supply : Nat
  frozen : Bool
  deposited : Nat
  withdrawn : Nat
  reserves : Nat

def reserveNow (deadline cutoff clock : Nat) (r : Row) : Bool :=
  !r.frozen && deadline != 0 && deadline < clock && cutoff < clock && r.units != 0

def written (r : Row) (reserve : Bool) : Row :=
  { r with frozen := r.frozen || reserve, reserves := r.reserves + (if reserve then 1 else 0) }

/-- Project every successful call on a fixed book onto one question. The deadline
    is fixed for the history. Opening registration of an empty new question has
    the same projection as its all-zero default map entry. -/
inductive Call (deadline cutoff : Nat) : Row → Row → Prop where
  | elsewhere (r) : Call deadline cutoff r r
  | mint (r : Row) (cash shares credited received : Nat)
      (openGate : deadline = 0) (live : r.frozen = false)
      (amount : 0 < cash) (issued : 0 < shares) (toActor : received ≤ shares) :
      Call deadline cutoff r { r with
        held := r.held + received
        units := r.units + credited
        supply := r.supply + shares
        deposited := r.deposited + cash }
  | burn (r : Row) (clock shares burned paid : Nat)
      (owned : shares ≤ r.held) (skip : shares = 0 → burned = 0 ∧ paid = 0) :
      Call deadline cutoff r { (written r (reserveNow deadline cutoff clock r)) with
        held := r.held - shares
        units := r.units - burned
        supply := r.supply - shares
        withdrawn := r.withdrawn + paid }

inductive History (deadline cutoff : Nat) (opening : Row) : Row → Prop where
  | start : History deadline cutoff opening opening
  | next {s z} : History deadline cutoff opening s → Call deadline cutoff s z →
      History deadline cutoff opening z

def Passive (o r : Row) : Prop :=
  r.held = 0 ∧ r.units = o.units ∧ r.supply = o.supply ∧
  r.deposited = o.deposited ∧ r.withdrawn = o.withdrawn

theorem scheduled_passive {deadline cutoff : Nat} {o r : Row}
    (h : History deadline cutoff o r) (scheduled : deadline ≠ 0) (empty : o.held = 0) :
    Passive o r := by
  induction h with
  | start => exact ⟨empty, rfl, rfl, rfl, rfl⟩
  | @next s z prev op ih =>
    cases op with
    | elsewhere => exact ih
    | mint _ _ _ _ _ gate => contradiction
    | burn clock shares burned paid owned skip =>
      have zero : shares = 0 := Nat.eq_zero_of_le_zero (ih.1 ▸ owned)
      obtain ⟨hu, hp⟩ := skip zero
      simpa [Passive, zero, hu, hp] using! ih

theorem single_reservation {deadline cutoff : Nat} {o r : Row}
    (h : History deadline cutoff o r) :
    r.reserves + (if r.frozen then 0 else 1) = o.reserves + (if o.frozen then 0 else 1) := by
  induction h with
  | start => rfl
  | @next s z prev op ih =>
    cases op with
    | elsewhere => exact ih
    | mint => exact ih
    | burn clock shares burned paid owned skip =>
      cases hf : s.frozen <;> cases hr : reserveNow deadline cutoff clock s <;>
        simp_all [written, reserveNow]

theorem selected_zero_burn {deadline cutoff clock shares : Nat} {o r : Row}
    (h : History deadline cutoff o r) (empty : o.held = 0)
    (selected : reserveNow deadline cutoff clock r = true) (owned : shares ≤ r.held) :
    shares = 0 ∧ Passive o r ∧ 0 < o.units ∧ deadline < clock ∧ cutoff < clock := by
  simp [reserveNow] at selected
  obtain ⟨⟨⟨⟨_, scheduled⟩, elapsed⟩, mature⟩, units⟩ := selected
  have passive := scheduled_passive h scheduled empty
  exact ⟨by have := passive.1; omega, passive, by rw [← passive.2.1]; omega, elapsed, mature⟩

/-- A positive outstanding complete set necessarily has the ordinary active
    quote route, even when other questions in the book are mature. -/
theorem held_route {deadline cutoff : Nat} {o r : Row}
    (h : History deadline cutoff o r) (empty : o.held = 0) (held : 0 < r.held) :
    deadline = 0 ∧ r.frozen = false := by
  have unscheduled : deadline = 0 := by
    by_cases zero : deadline = 0
    · exact zero
    · have := (scheduled_passive h zero empty).1
      omega
  refine ⟨unscheduled, ?_⟩
  induction h with
  | start => omega
  | @next s z prev op ih =>
    cases op with
    | elsewhere => exact ih held
    | mint _ _ _ _ _ live => exact live
    | burn clock shares burned paid owned skip =>
      have prior : 0 < s.held := by
        change 0 < s.held - shares at held
        omega
      simp [written, reserveNow, unscheduled, ih prior]

/-- A funded partial release deducts exactly the scaled floor from net backing.
    The residual stays funded at the same target, independently of opening price. -/
theorem partial_keeps_funded {n w u num den : Nat} (proper : u < w)
    (funded : w * num ≤ n * den) :
    (w-u) * num ≤ (n - u*n/w) * den := by
  have floor := Nat.div_mul_le_self (u*n) w
  have changePrice : n * (w-u) ≤ (n - u*n/w)*w := by
    rw [Nat.mul_sub, Nat.sub_mul, Nat.mul_comm n u]
    omega
  apply Nat.le_of_mul_le_mul_right (c := w) _ (by omega)
  calc
    (w-u)*num*w = w*num*(w-u) := by ac_rfl
    _ ≤ n*den*(w-u) := Nat.mul_le_mul_right _ funded
    _ = n*(w-u)*den := by ac_rfl
    _ ≤ (n-u*n/w)*w*den := Nat.mul_le_mul_right _ changePrice
    _ = (n-u*n/w)*den*w := by ac_rfl

#print axioms scheduled_passive
#print axioms single_reservation
#print axioms selected_zero_burn
#print axioms held_route
#print axioms partial_keeps_funded

end Inv67.ScheduledClaims
