import Dominance

namespace Inv03.OperandCaps

/-- At the stored start, the entire remaining calendar liability is covered. -/
def Covered (units rate start finish : Nat) : Prop := rate * (finish - start) ≤ units

theorem normalized_cover (q budget rate start requested limit grid : Nat) (fits : budget ≤ q) :
    let last := min (min requested limit) (start + budget / rate)
    let finish := last - last % grid
    Covered q rate start finish := by
  dsimp only [Covered]
  have bounded := Nat.min_le_right (min requested limit) (start + budget / rate)
  have time : min (min requested limit) (start + budget / rate) -
      min (min requested limit) (start + budget / rate) % grid - start ≤ budget / rate :=
    Nat.sub_le_of_le_add (Nat.le_trans (Nat.sub_le ..) (by simpa [Nat.add_comm] using bounded))
  exact Nat.le_trans (Nat.mul_le_mul_left rate time)
    (Nat.le_trans (Nat.mul_div_le budget rate) fits)

/-- The funded part of the interval cannot consume the time still outstanding
after the new start. This also covers a read after the stream has expired. -/
theorem materialized_cover {q rate start finish now funded : Nat}
    (prior : Covered q rate start finish) (forward : start ≤ now)
    (elapsed : funded ≤ min now finish - start) :
    rate * funded ≤ q ∧ Covered (q - rate * funded) rate now finish := by
  unfold Covered at *
  have span : funded + (finish - now) ≤ finish - start := by omega
  have debt := Nat.le_trans (Nat.mul_le_mul_left rate span) prior
  rw [Nat.mul_add] at debt
  omega

/-- A partial burn rounds the remaining rate down and rounds the remaining
unit balance up by subtracting the floored burned portion. -/
theorem redeemed_cover (q rate start finish shares burn : Nat)
    (prior : Covered q rate start finish) (positive : 0 < shares) (bounded : burn ≤ shares) :
    Covered (q - (if burn = shares then q else q * burn / shares))
      (rate * (shares - burn) / shares) start finish := by
  unfold Covered at *
  split
  · rename_i all
    simp [all]
  · have kept := Nat.mul_le_mul_right (finish - start)
          (Nat.div_mul_le_self (rate * (shares - burn)) shares)
    have used := Nat.div_mul_le_self (q * burn) shares
    have budget := Nat.mul_le_mul_right (shares - burn) prior
    rw [Nat.mul_right_comm (_ / _) shares, Nat.mul_right_comm rate (shares - burn)] at kept
    have parts : q * burn + q * (shares - burn) = q * shares := by
      rw [← Nat.mul_add]; congr 1; omega
    have scaled : ((rate * (shares - burn) / shares) * (finish - start) + q * burn / shares)
        * shares ≤ q * shares := by rw [Nat.add_mul]; omega
    have := Nat.le_of_mul_le_mul_right scaled positive
    omega

/-- Each new mode records the accumulated seconds at the switch and then
adds either all later seconds or none. A child starts with the parent's modes. -/
inductive Modes : (Nat → Nat) → Prop where
  | empty : Modes (fun _ => 0)
  | switch {old} : Modes old → (atTime : Nat) → (enabled : Bool) →
      Modes (fun t => if t < atTime then old t else
        old atTime + (if enabled then t - atTime else 0))

theorem Modes.interval {seconds : Nat → Nat} (modes : Modes seconds) (a b : Nat)
    (ordered : a ≤ b) : seconds a ≤ seconds b ∧ seconds b - seconds a ≤ b - a := by
  induction modes generalizing a b with
  | empty => simp
  | switch _ t enabled ih =>
    by_cases before : b < t
    · simpa [before, Nat.lt_of_le_of_lt ordered before] using ih a b ordered
    · by_cases crosses : a < t
      · have atSwitch := ih a t (Nat.le_of_lt crosses)
        simp only [ite_eq_left crosses, ite_eq_right before]
        split <;> omega
      · simp only [ite_eq_right crosses, ite_eq_right before]
        split <;> omega

theorem read_cover {q rate start finish now : Nat} {seconds : Nat → Nat}
    (modes : Modes seconds) (prior : Covered q rate start finish) (forward : start ≤ now) :
    let debit := if min now finish > start then
      rate * (seconds (min now finish) - seconds start) else 0
    debit ≤ q ∧ Covered (q - debit) rate now finish := by
  dsimp only
  split
  · rename_i active
    exact materialized_cover prior forward (modes.interval _ _ (by omega : start ≤ min now finish)).2
  · have time := materialized_cover (funded := 0) prior forward (Nat.zero_le _)
    simpa using time

def debitAt (rate start finish now : Nat) (seconds : Nat → Nat) :=
  if min now finish > start then rate * (seconds (min now finish) - seconds start) else 0

/-- History of one selected row, including its materialized memory values.
Replacement uses the funded or underfunded result of the preceding budget read. -/
inductive Row : Nat → Nat → Nat → Nat → Nat → Prop where
  | empty : Row 0 0 0 0 0
  | read {q p r a e seconds} : Row q p r a e → Modes seconds →
      (t : Nat) → a ≤ t → Row (q - debitAt r a e t seconds) p r t e
  | first {p r a e} : Row 0 p r a e → (added : Nat) → p + added < limit →
      Row added (p + added) r a e
  | mint {q p r a e} : Row q p r a e → (shares supply : Nat) → 0 < supply →
      p + ceilRatio (shares * p) supply < limit →
      Row (q + ceilRatio (shares * q) supply) (p + ceilRatio (shares * p) supply) r a e
  | redeem {q p r a e} : Row q p r a e → (burn supply : Nat) → 0 < supply → burn ≤ supply →
      Row (q - (if burn = supply then q else q * burn / supply))
        (ceilRatio (p * (supply - burn)) supply) (r * (supply - burn) / supply) a e
  | stream {q p r a e} : Row q p r a e → (rate start requested horizon grid reserve : Nat) → (enough : Bool) →
      Row q p rate start (let budget := if enough then q - reserve else 0
                          let last := min (min requested horizon) (start + budget / rate)
                          last - last % grid)
  | stop {q p r a e} : Row q p r a e → (clock : Nat) → Row q p 0 clock 0
  | resolution {q p a} : Row q p 0 a 0 → (d : Nat) → d ≤ q → Row (q - d) p 0 a 0
  | copy {q p r a e} : Row q p r a e → Row q p r a e

theorem Row.sound {q p r a e} (row : Row q p r a e) : Snapshot q p ∧ Covered q r a e := by
  induction row with
  | empty => exact ⟨.empty, by simp [Covered]⟩
  | read _ modes t forward ih =>
    have fit := read_cover modes ih.2 forward
    exact ⟨.fee ih.1 _ fit.1, fit.2⟩
  | first _ added cap ih => exact ⟨.first ih.1 added cap, Nat.le_trans ih.2 (Nat.zero_le _)⟩
  | mint _ shares supply pos cap ih =>
    exact ⟨.mint ih.1 shares supply pos cap, Nat.le_trans ih.2 (Nat.le_add_right ..)⟩
  | redeem _ burn supply pos bounded ih =>
    exact ⟨.redeem ih.1 burn supply pos bounded, redeemed_cover _ _ _ _ _ _ ih.2 pos bounded⟩
  | stream _ rate start requested horizon grid reserve enough ih =>
    refine ⟨ih.1, normalized_cover _ _ rate start requested horizon grid ?_⟩
    split <;> omega
  | stop _ _ ih => exact ⟨ih.1, by simp [Covered]⟩
  | resolution _ d fits ih => exact ⟨.fee ih.1 d fits, by simp [Covered]⟩
  | copy _ ih => exact ih

/-- A one-third redemption of an active stream after one funded second.
The six-unit subsequent debit is affordable from the inherited twelve units. -/
example : Row 12 14 2 1 6 ∧ debitAt 2 1 6 4 (fun t => t) = 6 := by
  let row := Row.first Row.empty 20 (by decide)
  let stream := Row.stream row 3 0 10 100 1 1 true
  let modes := Modes.switch Modes.empty 0 true
  let touched := Row.read stream modes 1 (by decide)
  exact ⟨Row.copy (Row.redeem touched 1 3 (by decide) (by decide)), by decide⟩

end Inv03.OperandCaps

#print axioms Inv03.OperandCaps.normalized_cover
#print axioms Inv03.OperandCaps.materialized_cover
#print axioms Inv03.OperandCaps.redeemed_cover
#print axioms Inv03.OperandCaps.Modes.interval
#print axioms Inv03.OperandCaps.read_cover
#print axioms Inv03.OperandCaps.Row.sound
