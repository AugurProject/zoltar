import Deposits.Accounting
import Frozen.Accounting

namespace Inv67.Combined

open Inv66 Portfolio

structure Tranche where
  id : Nat
  questionId : Nat
  snapshot : Maturity.State

def Tranche.cash (t : Tranche) : Nat := t.snapshot.frozenCash.getD 0

-- No trace step can make actor holdings positive in an existing frozen tranche.
def Tranche.idleCash (t : Tranche) : Nat :=
  if t.snapshot.account.held = 0 then t.cash else 0

def Tranche.Valid (t : Tranche) : Prop :=
  t.snapshot.frozenCash = some t.cash ∧ t.snapshot.WellFormed

structure State where
  active : Book
  tranches : List Tranche

def State.questionIds (s : State) : List Nat :=
  s.active.questions.map Question.id ++ s.tranches.map Tranche.questionId

def State.Valid (s : State) : Prop :=
  s.active.WellFormed ∧ s.questionIds.Nodup ∧
  (s.tranches.map Tranche.id).Nodup ∧ ∀ t ∈ s.tranches, t.Valid

def State.cash (s : State) : Nat :=
  s.active.cash + s.active.escrow + (s.tranches.map Tranche.cash).sum

def State.excluded (s : State) : Nat :=
  s.active.escrow + (s.tranches.map Tranche.idleCash).sum

def State.quote (s : State) : Nat :=
  s.active.aggregateQuote + (s.tranches.map (fun t => t.snapshot.quote)).sum

-- The checkpoint supplies both the residual active book and the dedicated claim.
def reserve (s : State) (left right : List Question) (q : Question)
    (id : Nat) (result : Maturity.State) : State :=
  ⟨(Reservation.applyCheckpoint ⟨s.active, []⟩ left right q result).active,
    ⟨id, q.id, result⟩ :: s.tranches⟩

inductive Step : State → Nat → Nat → State → Prop where
  | ordinary : Portfolio.Step s.active d p b → Step s d p {s with active := b}
  | reservation (left right : List Question) (q : Question) (id : Nat)
      (view : Maturity.State) (clock : Maturity.Clock)
      (selected : s.active.questions = left ++ q :: right)
      (fresh : id ∉ s.tranches.map Tranche.id)
      (account : view.account = s.active.account q)
      (validClock : clock.Valid view) (live : view.frozenCash = none)
      (mature : Maturity.mature view clock = true) (positive : q.units ≠ 0) :
      Step s 0 0 (reserve s left right q id (Reservation.zeroBurn view clock))
  | burn (left right : List Tranche) (t : Tranche) (shares : Nat)
      (selected : s.tranches = left ++ t :: right)
      (positive : 0 < shares) (owned : shares ≤ t.snapshot.account.held) :
      Step s 0 (Maturity.burn t.snapshot shares).1
        {s with tranches := left ++ {t with snapshot := (Maturity.burn t.snapshot shares).2} :: right}

inductive Run (opening : State) : Nat → Nat → State → Prop where
  | nil : opening.Valid → Run opening 0 0 opening
  | snoc : Run opening d p s → Step s deposit payout z → z.active.WellFormed →
      Run opening (d + deposit) (p + payout) z

private theorem selected_units {b : Book} (valid : b.WellFormed)
    (selected : b.questions = left ++ q :: right) : q.units ≤ b.weight := by
  have cap := valid.2.2.1
  simp [selected, units, List.sum_append_nat] at cap
  omega

private theorem active_cash_identity (step : Portfolio.Step b d p z) :
    z.cash + z.escrow + p = b.cash + b.escrow + d := by
  cases step with
  | mint left right q deposit selected valid positive shares emptyTarget =>
    by_cases zero : b.weight = 0
    · simp [replace, afterMint, Book.account, zero, mintDust, carry,
        Nat.div_eq_of_lt valid.2.2.2.1, Nat.add_right_comm]
    · let credit := (mintQuote d b.weight b.net q.units q.supply).2
      have cap : credit ≤ purchased d b.weight b.net := by
        by_cases noSupply : q.supply = 0
        · simp [credit, mintQuote, noSupply]
        · exact (existing_mint d b.weight b.net q.units q.supply
            (Nat.pos_of_ne_zero noSupply)).1
      have cash := (mint_backing b.cash b.escrow b.carry d b.weight credit
        valid.2.2.2.2.1 (Nat.pos_of_ne_zero zero) cap).2.2.2.1
      simpa [replace, afterMint, Book.account, Account.net, Book.net, credit, carry,
        Nat.add_right_comm] using cash
  | redeem left right q shares selected valid positive owned =>
    have qvalid := valid.2.1 q (by simp [selected])
    have unitCap := selected_units valid selected
    let burned := redeemed q.units q.supply shares
    have cap : burned ≤ q.units := by
      rw [show burned = shares * q.units / q.supply from redeemed_eq _ _ _ qvalid.2]
      exact floor_le _ _ _ (by have := qvalid.1; omega)
    by_cases last : burned = b.weight
    · simp [afterBurn, replace, Book.account, ← show burned = redeemed q.units q.supply shares from rfl,
        last, Nat.add_comm]
    · have cash := (funded_release b.cash b.escrow b.carry burned b.weight
        valid.2.2.2.2.1 (by omega)).2.2.2.1
      simpa [afterBurn, replace, Book.account, Account.net, last, burned, carry] using cash

private theorem reserve_accounting (s : State) (left right : List Question) (q : Question)
    (id : Nat) (view : Maturity.State) (clock : Maturity.Clock)
    (valid : s.Valid) (selected : s.active.questions = left ++ q :: right)
    (account : view.account = s.active.account q) (positive : q.units ≠ 0) :
    let result := Maturity.reserve (Maturity.advance view clock)
    let z := reserve s left right q id result
    z.cash = s.cash ∧ s.excluded ≤ z.excluded ∧
    z.active.questions = left ++ right ∧ (⟨id, q.id, result⟩ : Tranche).Valid := by
  let v := Maturity.advance view clock
  have vAccount : v.account = s.active.account q := account
  obtain ⟨frozen, unitsOut, supply, held, _⟩ := Frozen.reservation_outputs v
  have selectedValid := valid.1.2.1 q (by simp [selected])
  have frozenValid : (⟨id, q.id, Maturity.reserve v⟩ : Tranche).Valid := by
    constructor
    · simp [Tranche.cash, frozen]
    · rw [Maturity.State.WellFormed, frozen, unitsOut, supply, held]
      simpa [vAccount, Book.account, Inv07.Current.reservation, positive,
        Question.WellFormed] using selectedValid
  have questions : (reserve s left right q id (Maturity.reserve v)).active.questions =
      left ++ right := by
    simp [reserve, Reservation.applyCheckpoint, frozen]
  refine ⟨?_, ?_, questions, frozenValid⟩
  · have fits := selected_units valid.1 selected
    by_cases last : q.units = s.active.weight
    · simp [State.cash, reserve, Reservation.applyCheckpoint, Tranche.cash,
        Maturity.reserve, Maturity.advance, account, Book.account, last, Nat.add_assoc,
        Nat.add_left_comm, Nat.add_comm]
    · have cash := (funded_release s.active.cash s.active.escrow s.active.carry q.units
        s.active.weight valid.1.2.2.2.2.1 (by omega)).2.2.2.1
      simp only [State.cash, reserve, Reservation.applyCheckpoint, Tranche.cash,
        Maturity.reserve, Maturity.advance, account, Book.account, Account.net, if_neg last,
        Option.getD_some, List.map_cons, List.sum_cons, carry] at ⊢
      omega
  · by_cases last : q.units = s.active.weight <;>
      simp only [State.excluded, reserve, Reservation.applyCheckpoint, Maturity.reserve,
        Maturity.advance, account, Book.account, last, if_true, if_false, List.map_cons,
        List.sum_cons] <;> omega

private theorem frozen_quote_le (cash units claim : Nat) (fits : claim ≤ units) :
    Maturity.frozenQuote cash units claim ≤ cash := by
  by_cases zero : claim = 0
  · simp [Maturity.frozenQuote, zero]
  by_cases full : claim = units
  · simp [Maturity.frozenQuote, if_neg zero, if_pos full]
  have scaled := floor_le (cash * scale) units claim fits
  have raw := Nat.div_le_div_right (c := scale) scaled
  simpa [Maturity.frozenQuote, zero, full, scaled_eq,
    Nat.mul_div_cancel _ (show 0 < scale by decide)] using raw

private theorem tranche_quote (t : Tranche) (valid : t.Valid) :
    t.snapshot.quote + t.idleCash ≤ t.cash := by
  have wf := valid.2
  rw [Maturity.State.WellFormed, valid.1] at wf
  by_cases empty : t.snapshot.account.held = 0
  · simp [Maturity.State.quote, Maturity.checkpoint, Maturity.advance, valid.1,
      Account.claim, Maturity.frozenQuote, Tranche.idleCash, empty]
  · simpa [Maturity.State.quote, Maturity.checkpoint, Maturity.advance, valid.1,
      Tranche.idleCash, empty] using
        frozen_quote_le t.cash t.snapshot.account.question t.snapshot.account.claim
          (floor_le _ _ _ wf.1)

private theorem burn_accounting (t : Tranche) (valid : t.Valid) (shares : Nat)
    (positive : 0 < shares) (owned : shares ≤ t.snapshot.account.held) :
    let (paid, next) := Maturity.burn t.snapshot shares
    let out := {t with snapshot := next}
    out.Valid ∧ out.cash + paid = t.cash ∧ t.idleCash ≤ out.idleCash := by
  obtain ⟨wf, ⟨cash, frozen⟩, _, _⟩ :=
    Frozen.burn_bound t.snapshot t.cash shares valid.1 valid.2 owned
  have inputs := valid.2
  rw [Maturity.State.WellFormed, valid.1] at inputs
  have fits : redeemed t.snapshot.account.question t.snapshot.account.supply shares ≤
      t.snapshot.account.question := by
    rw [redeemed_eq _ _ _ inputs.2.1]
    exact floor_le _ _ _ (by have := inputs.1; omega)
  have cap := frozen_quote_le t.cash _ _ fits
  refine ⟨⟨by simp [Tranche.cash, frozen], wf⟩, ?_, ?_⟩
  · have nextCash : (Maturity.burn t.snapshot shares).2.frozenCash =
        some (t.cash - (Maturity.burn t.snapshot shares).1) := by
      simp only [Maturity.burn, valid.1]
    have paid : (Maturity.burn t.snapshot shares).1 ≤ t.cash := by
      simp only [Maturity.burn, valid.1]
      exact cap
    change ((Maturity.burn t.snapshot shares).2.frozenCash).getD 0 + _ = _
    rw [nextCash, Option.getD_some]
    exact Nat.sub_add_cancel paid
  · simp [Tranche.idleCash, show t.snapshot.account.held ≠ 0 by omega]

private theorem ordinary_ids (step : Portfolio.Step b d p z) :
    z.questions.map Question.id = b.questions.map Question.id := by
  cases step <;> simp_all [replace]

theorem Step.accounting (step : Step s d p z) (valid : s.Valid)
    (active : z.active.WellFormed) :
    z.Valid ∧ z.cash + p = s.cash + d ∧ s.excluded ≤ z.excluded := by
  cases step with
  | ordinary step =>
    have cash := active_cash_identity step
    have escrow := (Deposits.step_cash (Reservation.Step.ordinary
      ⟨s.active, []⟩ _ _ _ step)).2
    refine ⟨⟨active, ?_, valid.2.2⟩, ?_, ?_⟩
    · simpa [State.questionIds, ordinary_ids step] using valid.2.1
    · simp only [State.cash]
      omega
    · simpa [Deposits.frozenCash, State.excluded] using
        Nat.add_le_add_right escrow (s.tranches.map Tranche.idleCash).sum
  | reservation left right q id view clock selected fresh account validClock live mature positive =>
    have unitsNe : view.account.question ≠ 0 := by
      simpa [account, Book.account] using positive
    rw [Reservation.zeroBurn_reserves view clock live mature unitsNe] at active ⊢
    obtain ⟨cash, excluded, questions, tranche⟩ :=
      reserve_accounting s left right q id view clock valid selected account positive
    refine ⟨⟨active, ?_, ?_, ?_⟩, by simpa using cash, excluded⟩
    · have perm : (left.map Question.id ++ q.id :: (right.map Question.id ++
          s.tranches.map Tranche.questionId)).Perm
          ((left.map Question.id ++ right.map Question.id) ++
            q.id :: s.tranches.map Tranche.questionId) :=
        List.perm_middle.trans (by
          rw [← List.append_assoc]
          exact List.perm_middle.symm)
      unfold State.questionIds
      rw [questions]
      simpa [reserve] using
        perm.nodup (by simpa [State.questionIds, selected] using valid.2.1)
    · simpa [reserve, fresh] using valid.2.2.1
    · simpa [reserve] using And.intro tranche valid.2.2.2
  | burn left right t shares selected positive owned =>
    have tranche := valid.2.2.2 t (by simp [selected])
    obtain ⟨out, cash, excluded⟩ := burn_accounting t tranche shares positive owned
    refine ⟨⟨active, ?_, ?_, ?_⟩, ?_, ?_⟩
    · simpa [State.questionIds, selected] using valid.2.1
    · simpa [selected] using valid.2.2.1
    · intro entry member
      simp only [List.mem_append, List.mem_cons] at member
      rcases member with inLeft | rfl | inRight
      · exact valid.2.2.2 entry (by simp [selected, inLeft])
      · exact out
      · exact valid.2.2.2 entry (by simp [selected, inRight])
    · change {t with snapshot := (Maturity.burn t.snapshot shares).2}.cash +
        (Maturity.burn t.snapshot shares).1 = t.cash at cash
      simp [State.cash, selected, List.sum_append_nat]
      omega
    · change t.idleCash ≤ {t with snapshot := (Maturity.burn t.snapshot shares).2}.idleCash at excluded
      simp [State.excluded, selected, List.sum_append_nat]
      omega

theorem Run.accounting (run : Run a d p z) :
    z.Valid ∧ z.cash + p = a.cash + d ∧ a.excluded ≤ z.excluded := by
  induction run with
  | nil valid => exact ⟨valid, by simp⟩
  | snoc _ step active ih =>
    obtain ⟨valid, cash, excluded⟩ := step.accounting ih.1 active
    exact ⟨valid, by have := ih.2.1; omega, Nat.le_trans ih.2.2 excluded⟩

private theorem active_quote (b : Book) (valid : b.WellFormed) :
    b.aggregateQuote ≤ b.cash := by
  let s : Reservation.State := ⟨b, []⟩
  have wf : s.WellFormed := by
    simpa [s, Reservation.State.WellFormed] using And.intro valid valid.1
  have cap := Deposits.run_redemption_cash (Reservation.Run.nil (opening := s) wf)
  simp [s, Reservation.State.quote, Deposits.frozenCash, Deposits.bookCash] at cap
  omega

theorem State.quote_backed (s : State) (valid : s.Valid) :
    s.quote + s.excluded ≤ s.cash := by
  have active := active_quote s.active valid.1
  have frozen : ∀ ts : List Tranche, (∀ t ∈ ts, t.Valid) →
      (ts.map (fun t => t.snapshot.quote)).sum + (ts.map Tranche.idleCash).sum ≤
        (ts.map Tranche.cash).sum := by
    intro ts
    induction ts with
    | nil => simp
    | cons t ts ih =>
      intro valid
      have head := tranche_quote t (valid t (by simp))
      have tail := ih (fun x hx => valid x (by simp [hx]))
      simp only [List.map_cons, List.sum_cons]
      omega
  have cap := frozen s.tranches valid.2.2.2
  unfold State.quote State.excluded State.cash
  omega

theorem deposits_of_zero_opening_cash (run : Run a d p z)
    (emptyCash : a.active.cash = 0)
    (emptyFrozen : ∀ t ∈ a.tranches, t.snapshot.account.held = 0) :
    p + z.quote ≤ d := by
  have same : a.tranches.map Tranche.idleCash = a.tranches.map Tranche.cash :=
    List.map_congr_left (fun t member => by simp [Tranche.idleCash, emptyFrozen t member])
  have opening : a.cash = a.excluded := by simp [State.cash, State.excluded, emptyCash, same]
  obtain ⟨valid, cash, excluded⟩ := run.accounting
  have backing := z.quote_backed valid
  omega

#print axioms Step.accounting
#print axioms Run.accounting
#print axioms State.quote_backed
#print axioms deposits_of_zero_opening_cash

end Inv67.Combined
