import Maturity.Reachability
import Inv07Current

namespace Inv67.Frozen

open Inv66
open Maturity
open Inv07.Current

private theorem scale_pos : 0 < scale := by decide

private theorem frozen_floor (cash units burned : Nat) (fits : burned ≤ units) :
    frozenQuote cash units burned = burned * cash / units := by
  by_cases zero : burned = 0
  · simp [frozenQuote, zero]
  have positive : 0 < units := by omega
  by_cases full : burned = units
  · simp [frozenQuote, full, Nat.ne_of_gt positive, Nat.mul_comm units cash,
      Nat.mul_div_cancel _ positive]
  · rw [frozenQuote, if_neg zero, if_neg full, scaled_eq, Nat.div_div_eq_div_mul,
      ← Nat.mul_assoc, Nat.mul_div_mul_right _ _ scale_pos]

theorem withdraw_source (cash units burned : Nat) (fits : burned ≤ units) :
    withdraw ⟨cash, units⟩ burned =
      (frozenQuote cash units burned,
        ⟨cash - frozenQuote cash units burned, units - burned⟩) := by
  by_cases zero : burned = 0
  · simp [withdraw, frozenQuote, zero]
  have positive : units ≠ 0 := by omega
  simp [withdraw, frozenQuote, FrozenBook.net, netCash, raw_payout_floor, zero, positive]

theorem quote_source (s : State) (cash : Nat) (frozen : s.frozenCash = some cash)
    (wf : s.WellFormed) :
    s.quote = (withdraw ⟨cash, s.account.question⟩
      (redeemed s.account.question s.account.supply s.account.held)).1 := by
  simp [State.WellFormed, frozen] at wf
  rw [redeemed_eq _ _ _ wf.2.1, withdraw_source _ _ _ (floor_le _ _ _ wf.1)]
  simp [State.quote, checkpoint, advance, frozen, Account.claim]

private theorem remaining_units (q t h b : Nat) (held : h ≤ t)
    (empty : t = 0 → q = 0) (burn : b ≤ h) :
    let u := redeemed q t b
    u ≤ q ∧ (h - b) * (q - u) / (t - b) + u ≤ h * q / t := by
  rw [redeemed_eq _ _ _ empty]
  have cap := floor_le q t b (by omega)
  refine ⟨cap, ?_⟩
  by_cases strict : b < t
  · have price := (partial_redemption q t b strict).2.1
    rw [redeemed_eq _ _ _ empty] at price
    have bound := residual q t h (q - b * q / t) (t - b) (h - b)
      held (by omega) (by omega) (by omega) (by omega) price
    omega
  · have eq : h = t ∧ b = t := by omega
    simp [eq.1, eq.2]

theorem burn_source (s : State) (cash shares : Nat) (frozen : s.frozenCash = some cash)
    (wf : s.WellFormed) (available : shares ≤ s.account.held) :
    let a := s.account
    let (paid, tranche) := withdraw ⟨cash, a.question⟩ (redeemed a.question a.supply shares)
    let (actual, next) := burn s shares
    actual = paid ∧ next.frozenCash = some tranche.cash ∧
    next.account.question = tranche.units ∧ next.account.supply = a.supply - shares ∧
    next.account.held = a.held - shares := by
  simp only [State.WellFormed, frozen] at wf
  have cap := (remaining_units _ _ _ _ wf.1 wf.2.1 available).1
  simp [withdraw_source _ _ _ cap, burn, frozen]

private theorem cash_bound (c q x u y : Nat) (claim : x ≤ q) (units : y + u ≤ x) :
    frozenQuote c q u + frozenQuote (c - frozenQuote c q u) (q - u) y ≤
      frozenQuote c q x := by
  have fits : u ≤ q := by omega
  have left : y ≤ q - u := by omega
  rw [frozen_floor c q u fits, frozen_floor c q x claim,
    frozen_floor _ _ y left]
  by_cases full : u = q
  · have hy : y = 0 := by omega
    have hx : x = q := by omega
    simp [full, hx, hy]
  · have strict : u < q := by omega
    have backing := (frozen_partial ⟨c, q⟩ u strict).2.2.2.1
    change FrozenBook.net ⟨c, q⟩ * (q - u) ≤
      (withdraw ⟨c, q⟩ u).2.net * q at backing
    rw [withdraw_source _ _ _ fits, frozen_floor c q u fits] at backing
    simp only [FrozenBook.net, netCash, Nat.sub_zero] at backing
    have price : c * (q - u) ≤ (c - u * c / q) * q := by
      apply Nat.le_of_mul_le_mul_right (c := scale) _ scale_pos
      simpa only [mulRotate _ scale _] using backing
    have paidFits := floor_le c q u fits
    have bound := residual c q x (c - u * c / q) (q - u) y
      claim left (by omega) (by omega) (by omega) price
    omega

-- A complete-set burn can consume only this holder's shares.
-- A zero burn represents the already-frozen checkpoint stutter.
theorem burn_bound (s : State) (cash shares : Nat) (frozen : s.frozenCash = some cash)
    (wf : s.WellFormed) (available : shares ≤ s.account.held) :
    let (paid, next) := burn s shares
    next.WellFormed ∧ (∃ c, next.frozenCash = some c) ∧
    next.account.supply - next.account.held = s.account.supply - s.account.held ∧
    paid + next.quote ≤ s.quote := by
  have validity := wf
  simp only [State.WellFormed, frozen] at validity
  obtain ⟨held, empty, zeroCash⟩ := validity
  let a := s.account
  change a.held ≤ a.supply at held
  change shares ≤ a.held at available
  let u := redeemed a.question a.supply shares
  let paid := frozenQuote cash a.question u
  let next := { s with
    account := { a with question := a.question - u, supply := a.supply - shares,
                        held := a.held - shares }
    frozenCash := some (cash - paid) }
  have transition : burn s shares = (paid, next) := by simp [burn, frozen, paid, next, u, a]
  rw [transition]
  obtain ⟨cap, remaining⟩ := remaining_units a.question a.supply a.held shares held empty available
  have nextEmpty : a.supply - shares = 0 → a.question - u = 0 := by
    intro exhausted
    have eq : shares = a.supply := by omega
    simp [u, eq, last_question_burn]
  refine ⟨⟨by change a.held - shares ≤ a.supply - shares; omega, nextEmpty, ?_⟩,
    ⟨cash - paid, rfl⟩, ?_, ?_⟩
  · intro exhausted
    change a.question - u = 0 at exhausted
    have eq : u = a.question := by omega
    by_cases zero : u = 0
    · have h : s.account.question = 0 := by change a.question = 0; omega
      change cash - paid = 0
      simp [zeroCash h]
    · change cash - paid = 0
      simp [paid, frozenQuote, eq, show a.question ≠ 0 by omega]
  · change a.supply - shares - (a.held - shares) = a.supply - a.held
    omega
  · have budget := cash_bound cash a.question a.claim u next.account.claim
        (floor_le _ _ _ held) remaining
    simpa [State.quote, checkpoint, advance, frozen, next, paid, u, a] using budget

inductive Run : State → State → Nat → Prop where
  | nil (s : State) : Run s s 0
  | burn {initial s : State} {total shares : Nat} :
      Run initial s total → shares ≤ s.account.held →
      Run initial (Maturity.burn s shares).2 (total + (Maturity.burn s shares).1)

theorem finite_withdrawal_bound {initial final : State} {total cash : Nat}
    (run : Run initial final total) (frozen : initial.frozenCash = some cash)
    (wf : initial.WellFormed) :
    final.WellFormed ∧ (∃ c, final.frozenCash = some c) ∧
    final.account.supply - final.account.held = initial.account.supply - initial.account.held ∧
    total + final.quote ≤ initial.quote := by
  induction run with
  | nil => exact ⟨wf, ⟨cash, frozen⟩, rfl, by simp⟩
  | burn _ available ih =>
    obtain ⟨valid, ⟨c, frozen'⟩, outside, budget⟩ := ih
    obtain ⟨valid', frozen'', outside', budget'⟩ := burn_bound _ c _ frozen' valid available
    exact ⟨valid', frozen'', outside'.trans outside, by
      rw [Nat.add_assoc]
      exact Nat.le_trans (Nat.add_le_add_left budget' _) budget⟩

theorem reservation_outputs (s : State) :
    let a := s.account
    let book : ActiveBook := ⟨a.cash, a.escrow, a.carry, a.weight⟩
    let (active, tranche) := reservation book a.question true true
    let next := reserve s
    next.frozenCash = some tranche.cash ∧ next.account.question = tranche.units ∧
    next.account.supply = a.supply ∧ next.account.held = a.held ∧
    (⟨next.account.cash, next.account.escrow, next.account.carry, next.account.weight⟩ :
      ActiveBook) = active := by
  by_cases last : s.account.question = s.account.weight <;>
    simp [reserve, reservation, release, last, ActiveBook.net, Account.net, carry]

theorem reserved_withdrawal_bound (s : State) (valid : s.account.WellFormed)
    (positive : 0 < s.account.question) {final : State} {total : Nat}
    (run : Run (reserve s) final total) :
    let a := s.account
    let tranche := (reservation ⟨a.cash, a.escrow, a.carry, a.weight⟩ a.question true true).2
    total + final.quote ≤ (withdraw tranche (redeemed a.question a.supply a.held)).1 := by
  dsimp
  obtain ⟨frozen, units, supply, held, _⟩ := reservation_outputs s
  have wf : (reserve s).WellFormed := by
    rw [State.WellFormed, frozen]
    change s.account.held ≤ s.account.supply ∧
      (s.account.supply = 0 → s.account.question = 0) ∧
      (s.account.question = 0 → _)
    exact ⟨valid.1, valid.2.2.1, by omega⟩
  have budget := (finite_withdrawal_bound run frozen wf).2.2.2
  rw [quote_source _ _ frozen wf, units, supply, held] at budget
  exact budget

theorem matured_withdrawal_bound (s : State) (t : Clock) (valid : s.account.WellFormed)
    (live : s.frozenCash = none) (scheduled : s.deadline ≠ 0)
    (elapsed : s.deadline < t.book) (floorElapsed : s.minimumFinalAfter < t.book)
    (positive : 0 < s.account.question) {final : State} {total : Nat}
    (run : Run (checkpoint s t) final total) :
    let a := s.account
    let tranche := (reservation ⟨a.cash, a.escrow, a.carry, a.weight⟩ a.question true true).2
    total + final.quote ≤ (withdraw tranche (redeemed a.question a.supply a.held)).1 := by
  rw [checkpoint_after_deadline s t live scheduled elapsed floorElapsed (Nat.ne_of_gt positive)] at run
  exact reserved_withdrawal_bound (advance s t) valid positive run

#print axioms withdraw_source
#print axioms quote_source
#print axioms burn_source
#print axioms burn_bound
#print axioms finite_withdrawal_bound
#print axioms reservation_outputs
#print axioms reserved_withdrawal_bound
#print axioms matured_withdrawal_bound

end Inv67.Frozen
