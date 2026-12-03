import RealizedPrincipal.Realized

namespace Inv67.TerminalRemainders
open Inv66 Portfolio
open Reservation (State)
open RealizedPrincipal (History)

def residues (b : Book) (qs : List Question) :=
  (qs.map fun q => (q.claim*b.net) % (scale*b.weight)).sum

def outsideUnits (b : Book) := b.weight - claims b.questions

private theorem scale_pos : 0 < scale := by decide

private theorem bounded_claims (b : Book) (wf : b.WellFormed) : claims b.questions ≤ b.weight := by
  apply Nat.le_trans _ wf.2.2.1
  suffices h : ∀ qs : List Question, (∀ q ∈ qs, q.WellFormed) → claims qs ≤ units qs from h _ wf.2.1
  intro qs
  induction qs with
  | nil => simp [claims,units]
  | cons q qs ih =>
    intro h
    exact Nat.add_le_add (floor_le _ _ _ (h q (by simp)).1) (ih (fun x hx => h _ (by simp [hx])))

private theorem ordinary_quote (s : State) (wf : s.WellFormed) : s.quote = s.active.aggregateQuote := by
  have zero := List.map_congr_left (l := s.frozen) (g := fun _ => 0)
    (f := fun entry => Maturity.frozenQuote entry.2 entry.1.units entry.1.claim)
    (fun entry he => by simp [Question.claim,wf.2.1 entry he,Maturity.frozenQuote])
  simp [State.quote,zero,List.map_const']

private theorem sum_floors (b : Book) (qs : List Question)
    (part : ∀ q ∈ qs, q.claim < b.weight) :
    (qs.map fun q => (b.account q).quote).sum*(scale*b.weight) + residues b qs =
      claims qs*b.net := by
  induction qs with
  | nil => simp [claims,residues]
  | cons q qs ih =>
    have below := part q (by simp)
    have h : (b.account q).quote = q.claim*b.net/(scale*b.weight) := by
      change (if q.claim = 0 then 0 else if q.claim = b.weight then b.cash else
        q.claim*b.net/b.weight/scale) = _
      rw [if_neg (Nat.ne_of_lt below)]
      by_cases zero : q.claim = 0
      · simp [zero]
      rw [if_neg zero,Nat.div_div_eq_div_mul,Nat.mul_comm b.weight]
    have div := Nat.div_add_mod (q.claim*b.net) (scale*b.weight)
    rw [Nat.mul_comm (scale*b.weight),← h] at div
    have tail := ih (fun x hx => part _ (by simp [hx]))
    change ((b.account q).quote + (qs.map fun x => (b.account x).quote).sum)*(scale*b.weight) +
      (q.claim*b.net%(scale*b.weight) + residues b qs) = (q.claim+claims qs)*b.net
    rw [Nat.add_mul,Nat.add_mul]
    omega

private theorem raw_backing (s : State) (wf : s.WellFormed) : s.quote ≤ s.active.cash := by
  have q := Deposits.run_redemption_cash (Reservation.Run.nil wf)
  simp [Deposits.bookCash] at q
  omega

/-- Cash left after simultaneous partial quotes, retaining each row's
    actual denominator remainder and the carry once for the whole book. -/
theorem book_unquoted_cash (b : Book) (wf : b.WellFormed)
    (part : ∀ q ∈ b.questions, q.claim < b.weight) :
    (b.cash - b.aggregateQuote)*(scale*b.weight) =
      b.carry*b.weight + outsideUnits b*b.net + residues b b.questions := by
  have net : b.net+b.carry = b.cash*scale := Nat.sub_add_cancel wf.2.2.2.2.1
  have weight := Nat.sub_add_cancel (bounded_claims b wf)
  have joined := congrArg (· * b.net) weight
  change (outsideUnits b + claims b.questions)*b.net = b.weight*b.net at joined
  rw [Nat.add_mul,Nat.mul_comm b.weight b.net] at joined
  have amounts := congrArg (· * b.weight) net
  change (b.net+b.carry)*b.weight = b.cash*scale*b.weight at amounts
  rw [Nat.add_mul,Nat.mul_assoc b.cash] at amounts
  have split := sum_floors b b.questions part
  change b.aggregateQuote*(scale*b.weight) + residues b b.questions = claims b.questions*b.net at split
  rw [Nat.sub_mul]
  omega

theorem unquoted_cash (s : State) (wf : s.WellFormed)
    (part : ∀ q ∈ s.active.questions, q.claim < s.active.weight) :
    (s.active.cash - s.quote)*(scale*s.active.weight) =
      s.active.carry*s.active.weight + outsideUnits s.active*s.active.net + residues s.active s.active.questions := by
  rw [ordinary_quote _ wf]
  exact book_unquoted_cash _ wf.1 part

private theorem combine (C E carryO netO c e carry gap spent deposited R D L W S outside residue : Nat)
    (raw : c+e+spent = C+E+deposited)
    (backed : netO+carryO = C*S)
    (flow : e*S+carry+L = E*S+carryO+R+D)
    (gaps : gap*(S*W) = carry*W+outside+residue)
    (quote : Q+gap = c) :
    (spent+Q)*(S*W) + ((R+D)*W + outside + residue) = deposited*(S*W)+(netO+L)*W := by
  have cash := congrArg (· * (S*W)) raw
  have credit := congrArg (· * W) flow
  have opening := congrArg (· * W) backed
  have closing := congrArg (· * (S*W)) quote
  simp only [Nat.add_mul] at cash credit opening closing ⊢
  rw [Nat.mul_assoc e,Nat.mul_assoc E] at credit
  rw [Nat.mul_assoc C] at opening
  omega

/-- The selected portfolio can have different actor holdings from the receipt
    history. Only closing cash and carry are used from that history. -/
theorem actual_book_balance (h : History o d p r z releases dust paidCarry) (b : Book)
    (wf : b.WellFormed) (cashEq : b.cash = z.active.cash) (carryEq : b.carry = z.active.carry)
    (part : ∀ q ∈ b.questions, q.claim < b.weight) :
    (p+b.aggregateQuote)*(scale*b.weight) + ((releases+dust)*b.weight +
      outsideUnits b*b.net + residues b b.questions) =
    d*(scale*b.weight) + (o.active.net+paidCarry)*b.weight := by
  obtain ⟨first,_,flow,raw⟩ := h.accounting
  have raw' : b.cash + RealizedPrincipal.cash z + p =
      o.active.cash + RealizedPrincipal.cash o + d := by
    simpa [cashEq,Deposits.bookCash,RealizedPrincipal.cash,Nat.add_assoc] using raw
  unfold RealizedPrincipal.withCarry at flow
  rw [← carryEq] at flow
  have backed : o.active.net+o.active.carry = o.active.cash*scale := Nat.sub_add_cancel first.1.2.2.2.2.1
  let view : State := ⟨b,[]⟩
  have valid : view.WellFormed := by
    simpa [view,Reservation.State.WellFormed] using And.intro wf wf.1
  have aligned := ordinary_quote view valid
  have cap := raw_backing view valid
  rw [aligned] at cap
  exact combine _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ raw' backed flow (book_unquoted_cash b wf part)
    (Nat.add_sub_of_le cap)

theorem actual_book_iff (h : History o d p r z releases dust paidCarry) (b : Book)
    (wf : b.WellFormed) (cashEq : b.cash = z.active.cash) (carryEq : b.carry = z.active.carry)
    (positive : 0 < b.weight) (part : ∀ q ∈ b.questions, q.claim < b.weight) :
    p + b.aggregateQuote ≤ d ↔
      (o.active.net+paidCarry)*b.weight ≤ (releases+dust)*b.weight +
        outsideUnits b*b.net + residues b b.questions := by
  have balance := actual_book_balance h b wf cashEq carryEq part
  constructor
  · intro noProfit
    have bound := Nat.mul_le_mul_right (scale*b.weight) noProfit
    omega
  · intro covered
    apply Nat.le_of_mul_le_mul_right (c := scale*b.weight) _ (Nat.mul_pos scale_pos positive)
    omega

theorem terminal_balance (h : History o d p r z releases dust paidCarry)
    (part : ∀ q ∈ z.active.questions, q.claim < z.active.weight) :
    (p+z.quote)*(scale*z.active.weight) + ((releases+dust)*z.active.weight +
      outsideUnits z.active*z.active.net + residues z.active z.active.questions) =
    d*(scale*z.active.weight) + (o.active.net+paidCarry)*z.active.weight := by
  have wf := h.accounting.2.1
  rw [ordinary_quote _ wf]
  exact actual_book_balance h _ wf.1 rfl rfl part

theorem partial_iff (h : History o d p r z releases dust paidCarry) (positive : 0 < z.active.weight)
    (part : ∀ q ∈ z.active.questions, q.claim < z.active.weight) :
    p + z.quote ≤ d ↔
      (o.active.net+paidCarry)*z.active.weight ≤ (releases+dust)*z.active.weight +
        outsideUnits z.active*z.active.net + residues z.active z.active.questions := by
  have wf := h.accounting.2.1
  rw [ordinary_quote _ wf]
  exact actual_book_iff h _ wf.1 rfl rfl positive part

theorem run_partial_iff (run : Reservation.Run o d p r z) (positive : 0 < z.active.weight)
    (part : ∀ q ∈ z.active.questions, q.claim < z.active.weight) :
    ∃ releases dust paidCarry, History o d p r z releases dust paidCarry ∧
      (p + z.quote ≤ d ↔
        (o.active.net+paidCarry)*z.active.weight ≤ (releases+dust)*z.active.weight +
          outsideUnits z.active*z.active.net + residues z.active z.active.questions) := by
  obtain ⟨releases,dust,paidCarry,h⟩ := RealizedPrincipal.annotate run
  exact ⟨releases,dust,paidCarry,h,partial_iff h positive part⟩

#print axioms book_unquoted_cash
#print axioms actual_book_balance
#print axioms actual_book_iff
#print axioms unquoted_cash
#print axioms terminal_balance
#print axioms partial_iff
#print axioms run_partial_iff
end Inv67.TerminalRemainders
