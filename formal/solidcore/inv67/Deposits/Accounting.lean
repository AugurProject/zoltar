import Portfolio.Proof
import Maturity.Reachability
import Reservation.Proof

/-!
# INV-67 deposits-only accounting

The raw-cash ledger bounds every prefix of the reservation projection when
opening active cash is zero. Opening escrow and frozen cash may be positive.
A separate scaled ledger treats zero opening actor holdings on a prefunded
book, where opening carry can still be positive.

These results assume the supplied accounting run. A deployment-level result
needs a projection of the permitted successful calls, including their gates,
consistent clock and question metadata, funding and fee conditions, and
well-formedness of each boundary. The reservation projection freezes only
questions with zero actor holdings. Actor-held mature and frozen positions
require additional coverage. For a prefunded opening, the scaled ledger
identifies a budget inequality whose preservation on reachable prefixes
remains to be established.
-/

namespace Inv67.Deposits

open Inv66 Portfolio
open Reservation (State)

def frozenCash (s : State) : Nat := (s.frozen.map Prod.snd).sum

def bookCash (s : State) : Nat := s.active.cash + s.active.escrow + frozenCash s

private theorem portfolio_cash (step : Portfolio.Step b d p z) :
    z.cash + z.escrow + p ≤ b.cash + b.escrow + d := by
  cases step with
  | mint left right q deposit selected valid positive shares emptyTarget =>
    let credit := (mintQuote d b.weight b.net q.units q.supply).2
    let moved := (carry b.carry (mintDust d b.weight b.net credit)).1
    change b.cash + d - moved + (b.escrow + moved) + 0 ≤ _
    have cap : moved ≤ b.cash + d := by
      by_cases hw : b.weight = 0
      · simp [moved, hw, mintDust, carry, Nat.div_eq_of_lt valid.2.2.2.1]
      · have creditCap : credit ≤ purchased d b.weight b.net := by
          by_cases ht : q.supply = 0
          · simp [credit, mintQuote, ht]
          · exact (existing_mint d b.weight b.net q.units q.supply (Nat.pos_of_ne_zero ht)).1
        exact (mint_backing b.cash b.escrow b.carry d b.weight credit
          valid.2.2.2.2.1 (Nat.pos_of_ne_zero hw) creditCap).1
    omega
  | redeem left right q shares selected valid positive owned =>
    have qvalid := valid.2.1 q (by simp [selected])
    have unitCap : q.units ≤ b.weight := by
      have total := valid.2.2.1
      simp [selected, units, List.sum_append_nat] at total
      omega
    let burned := redeemed q.units q.supply shares
    have cap : burned ≤ q.units := by
      rw [show burned = shares * q.units / q.supply from
        redeemed_eq q.units q.supply shares qvalid.2]
      exact floor_le _ _ _ (by have := qvalid.1; omega)
    by_cases last : redeemed q.units q.supply shares = b.weight
    · simp [afterBurn, replace, Book.account, last, Nat.add_comm]
    · obtain ⟨_, _, _, cash, _⟩ := funded_release b.cash b.escrow b.carry burned b.weight
        valid.2.2.2.2.1 (by change burned ≠ b.weight at last; omega)
      simpa [afterBurn, replace, Book.account, Account.net, last, burned, carry] using Nat.le_of_eq cash

theorem step_cash (step : Reservation.Step s d p r z) :
    bookCash z + p ≤ bookCash s + d ∧
      s.active.escrow + frozenCash s ≤ z.active.escrow + frozenCash z := by
  cases step with
  | ordinary z d p step =>
    have cash := portfolio_cash step
    constructor
    · change z.cash + z.escrow + frozenCash s + p ≤ bookCash s + d
      unfold bookCash
      omega
    · change s.active.escrow + frozenCash s ≤ z.escrow + frozenCash s
      apply Nat.add_le_add_right
      cases step <;> simp [replace, afterMint, afterBurn, Book.account]
  | reserveZeroBurn left right q view t selected valid zeroHeld account clock live mature positive =>
    have unitsNe : view.account.question ≠ 0 := by
      simpa [account, Book.account] using positive
    rw [Reservation.zeroBurn_reserves view t live mature unitsNe]
    have cap : q.units ≤ s.active.weight := by
      have total := valid.1.2.2.1
      simp [selected, units, List.sum_append_nat] at total
      omega
    by_cases last : q.units = s.active.weight
    · simp [bookCash, frozenCash, Reservation.applyCheckpoint, Maturity.reserve,
        Maturity.advance, account, Book.account, last]
      omega
    · obtain ⟨_, _, _, cash, _⟩ :=
        funded_release s.active.cash s.active.escrow s.active.carry q.units s.active.weight
          valid.1.2.2.2.2.1 (by omega)
      simp [bookCash, frozenCash, Reservation.applyCheckpoint, Maturity.reserve,
        Maturity.advance, account, Book.account, Account.net, last, carry]
      constructor
      · omega
      · generalize (s.active.carry +
          scaledValue q.units (netCash s.active.cash s.active.carry) s.active.weight % scale) /
            scale = moved
        generalize scaledValue q.units (netCash s.active.cash s.active.carry) s.active.weight /
          scale = paid
        omega

theorem run_cash (run : Reservation.Run a d p r z) :
    bookCash z + p ≤ bookCash a + d ∧
      a.active.escrow + frozenCash a ≤ z.active.escrow + frozenCash z := by
  induction run with
  | nil => simp
  | snoc _ step _ ih =>
    obtain ⟨cash, excluded⟩ := step_cash step
    exact ⟨by omega, Nat.le_trans ih.2 excluded⟩

private theorem quote_eq_active (valid : State.WellFormed s) :
    s.quote = s.active.aggregateQuote := by
  have zero : ∀ entries : List (Question × Nat),
      (∀ entry ∈ entries, entry.1.held = 0) →
      (entries.map fun (q, cash) => Maturity.frozenQuote cash q.units q.claim).sum = 0 := by
    intro entries
    induction entries with
    | nil => simp
    | cons entry rest ih =>
      intro empty
      obtain ⟨q, cash⟩ := entry
      have head := empty (q, cash) (by simp)
      simp only [List.map_cons, List.sum_cons, ih (fun x hx => empty x (by simp [hx])), Nat.add_zero]
      simp [Question.claim, Maturity.frozenQuote, show q.held = 0 from head]
  simp only [State.quote, zero _ valid.2.1, Nat.add_zero]

private theorem quote_le_cash (valid : State.WellFormed s) : s.quote ≤ s.active.cash := by
  have claimCap : claims s.active.questions ≤ s.active.weight := by
    have listCap : ∀ qs : List Question, (∀ q ∈ qs, q.WellFormed) → claims qs ≤ units qs := by
      intro qs
      induction qs with
      | nil => simp [claims, units]
      | cons q qs ih =>
        intro h
        exact Nat.add_le_add (floor_le _ _ _ (h q (by simp)).1)
          (ih (fun x hx => h x (by simp [hx])))
    exact Nat.le_trans (listCap _ valid.1.2.1) valid.1.2.2.1
  have valueCap : s.active.value ≤ s.active.net := floor_le _ _ _ claimCap
  have backed := valid.1.2.2.2.2.1
  have quoteBound := aggregate_quote_bound s.active valid.1
  simp only [Book.net, netCash] at valueCap
  simp only [Book.potential] at quoteBound
  rw [quote_eq_active valid]
  exact Nat.le_of_mul_le_mul_right (by omega) (show 0 < scale by decide)

-- Escrow and frozen cash are counted on both sides of the balance.
theorem run_redemption_cash (run : Reservation.Run a d p r z) :
    p + z.quote + (z.active.escrow + frozenCash z) ≤ d + bookCash a := by
  have cash := (run_cash run).1
  have quote := quote_le_cash run.finite_potential.1
  unfold bookCash at cash ⊢
  omega

theorem deposits_of_opening_cash_covered (run : Reservation.Run a d p r z)
    (covered : bookCash a ≤ z.active.escrow + frozenCash z) :
    p + z.quote ≤ d := by
  have cash := run_redemption_cash run
  omega

theorem deposits_of_zero_opening_cash (run : Reservation.Run a d p r z)
    (emptyCash : a.active.cash = 0) :
    p + z.quote ≤ d := by
  apply deposits_of_opening_cash_covered run
  simpa [bookCash, emptyCash] using (run_cash run).2

theorem deposits_of_zero_opening_weight (run : Reservation.Run a d p r z)
    (emptyWeight : a.active.weight = 0) :
    p + z.quote ≤ d := by
  have valid : a.WellFormed := by
    induction run with
    | nil valid => exact valid
    | snoc _ _ _ ih => exact ih
  exact deposits_of_zero_opening_cash run (valid.1.2.2.2.2.2.1 emptyWeight)

private def credit (s : State) (d : Nat) : Nat := s.active.potential + d * scale

private def debit (z : State) (p : Nat) : Nat := z.active.potential + p * scale

-- Split each step's exact scaled cost into its positive and negative parts.
-- Ordinary steps can only save budget. Passive reservations can consume it.
inductive Ledger (a : State) : Nat → Nat → Nat → Nat → Nat → State → Prop where
  | nil : a.WellFormed → Ledger a 0 0 0 0 0 a
  | snoc :
      Ledger a d p r saved spent s → Reservation.Step s deposit payout cost z →
      z.WellFormed →
      Ledger a (d + deposit) (p + payout) (r + cost)
        (saved + (credit s deposit - debit z payout))
        (spent + (debit z payout - credit s deposit)) z

theorem ledger_of_run (run : Reservation.Run a d p r z) :
    ∃ saved spent, Ledger a d p r saved spent z := by
  induction run with
  | nil valid => exact ⟨0, 0, .nil valid⟩
  | snoc _ step valid ih =>
    obtain ⟨_, _, ledger⟩ := ih
    exact ⟨_, _, ledger.snoc step valid⟩

theorem Ledger.accounting (ledger : Ledger a d p r saved spent z) :
    z.WellFormed ∧
    z.active.potential + p * scale + saved = a.active.potential + d * scale + spent ∧
    spent ≤ r := by
  induction ledger with
  | nil valid => exact ⟨valid, by simp⟩
  | snoc _ step valid ih =>
    have next := step.potential_bound
    simp only [Nat.mul_comm scale] at next
    obtain ⟨_, identity, capped⟩ := ih
    refine ⟨valid, ?_, ?_⟩
    · simp only [credit, debit, Nat.add_mul]
      omega
    · simp only [credit, debit]
      omega

private theorem opening_carry (a : State)
    (empty : ∀ q ∈ a.active.questions, q.held = 0) :
    a.active.potential = a.active.carry := by
  have zero : ∀ qs : List Question, (∀ q ∈ qs, q.held = 0) → claims qs = 0 := by
    intro qs
    induction qs with
    | nil => intro _; rfl
    | cons q qs ih =>
      intro h
      have head := h q (by simp)
      have tail := ih (fun x hx => h x (by simp [hx]))
      change q.claim + claims qs = 0
      simp [Question.claim, head, tail]
  simp [Book.potential, Book.value, zero _ empty]

-- Exact criterion for the potential to certify the whole-unit bound at a prefix.
theorem Ledger.potential_budget_iff (ledger : Ledger a d p r saved spent z)
    (empty : ∀ q ∈ a.active.questions, q.held = 0) :
    p + z.active.potential / scale ≤ d ↔
      a.active.carry + spent < saved + scale := by
  have identity := ledger.accounting.2.1
  rw [opening_carry a empty] at identity
  have hs : 0 < scale := by decide
  have divided := Nat.div_add_mod z.active.potential scale
  have rem := Nat.mod_lt z.active.potential hs
  rw [Nat.mul_comm scale] at divided
  constructor <;> intro h
  · have mul := Nat.mul_le_mul_right scale h
    rw [Nat.add_mul] at mul
    omega
  · apply Nat.le_of_not_gt
    intro h'
    have mul := Nat.mul_le_mul_right scale (Nat.lt_iff_add_one_le.mp h')
    simp only [Nat.add_mul, Nat.one_mul] at mul
    omega

theorem Ledger.deposits_of_rounding_budget (ledger : Ledger a d p r saved spent z)
    (empty : ∀ q ∈ a.active.questions, q.held = 0)
    (budget : a.active.carry + spent < saved + scale) :
    p + z.quote ≤ d := by
  have valid := ledger.accounting.1
  have active := aggregate_quote_bound z.active valid.1
  rw [← quote_eq_active valid] at active
  have quote := (Nat.le_div_iff_mul_le (show 0 < scale by decide)).2 active
  have total := (ledger.potential_budget_iff empty).2 budget
  omega

#print axioms step_cash
#print axioms run_cash
#print axioms run_redemption_cash
#print axioms deposits_of_zero_opening_cash
#print axioms deposits_of_zero_opening_weight
#print axioms deposits_of_opening_cash_covered
#print axioms ledger_of_run
#print axioms Ledger.accounting
#print axioms Ledger.potential_budget_iff
#print axioms Ledger.deposits_of_rounding_budget

end Inv67.Deposits
