import Portfolio.Proof

namespace Inv67.PublicRun

open Inv66

-- The three distinct outcome keys of one question's ShareToken and universe.
structure Balances where
  first : Nat
  second : Nat
  third : Nat

def Balances.held (b : Balances) : Nat := min b.first (min b.second b.third)

def Balances.split (b : Balances) (n : Nat) : Balances :=
  ⟨b.first + n, b.second + n, b.third + n⟩

def Balances.merge (b : Balances) (n : Nat) : Balances :=
  ⟨b.first - n, b.second - n, b.third - n⟩

def Balances.CanBurn (b : Balances) (n : Nat) : Prop :=
  n ≤ b.first ∧ n ≤ b.second ∧ n ≤ b.third

theorem Balances.split_held (b : Balances) (n : Nat) :
    (b.split n).held = b.held + n := by
  simp only [Balances.held, Balances.split]
  omega

theorem Balances.merge_held (b : Balances) (n : Nat) (success : b.CanBurn n) :
    n ≤ b.held ∧ (b.merge n).held = b.held - n := by
  rcases success with ⟨first, second, third⟩
  simp only [Balances.held, Balances.merge]
  omega

structure QuestionRow where
  id : Nat
  units : Nat
  supply : Nat
  balances : Balances

def QuestionRow.project (q : QuestionRow) : Portfolio.Question :=
  ⟨q.id, q.units, q.supply, q.balances.held⟩

structure Snapshot where
  clock : Nat
  cash : Nat
  roundingEscrow : Nat
  carry : Nat
  weight : Nat
  targetNum : Nat
  targetDen : Nat
  questions : List QuestionRow

def Snapshot.project (s : Snapshot) : Portfolio.Book :=
  ⟨s.cash, s.roundingEscrow, s.carry, s.weight, s.targetNum, s.targetDen,
    s.questions.map QuestionRow.project⟩

-- The arithmetic helper supplies settlement writes. The token writes supply
-- the actor's three balances independently of Account.held.
def Snapshot.write (s : Snapshot) (left : List QuestionRow) (q : QuestionRow)
    (right : List QuestionRow) (a : Account) (balances : Balances) : Snapshot :=
  ⟨s.clock, a.cash, a.escrow, a.carry, a.weight,
    if a.weight = 0 then 1 else s.targetNum,
    if a.weight = 0 then 1 else s.targetDen,
    left ++ ⟨q.id, a.question, a.supply, balances⟩ :: right⟩

private theorem project_write {s : Snapshot} {left right : List QuestionRow}
    {q : QuestionRow} {balances : Balances} (heldEq : balances.held = a.held) :
    (s.write left q right a balances).project =
      Portfolio.replace s.project (left.map QuestionRow.project) q.project
        (right.map QuestionRow.project) a := by
  simp [Snapshot.write, Snapshot.project, Portfolio.replace, QuestionRow.project, heldEq]

-- Amounts come from successful calls for the same payer, recipient and
-- complete-set holder. A zero payout is the operand of the skipped send.
inductive Call where
  | mint (deposit minted : Nat)
  | redeem (burned payout : Nat)

def Call.deposit : Call → Nat
  | .mint amount _ => amount
  | .redeem .. => 0

def Call.payout : Call → Nat
  | .mint .. => 0
  | .redeem _ amount => amount

def deposits (calls : List Call) : Nat := (calls.map Call.deposit).sum

def payouts (calls : List Call) : Nat := (calls.map Call.payout).sum

-- Endpoints are materialized at public boundaries. The write equality is
-- the remaining storage projection, including the frame for other rows.
inductive Step (s : Snapshot) : Call → Snapshot → Prop where
  | mint (left right : List QuestionRow) (q : QuestionRow) (deposit minted : Nat)
      (selected : s.questions = left ++ q :: right)
      (positive : 0 < deposit) (shares : 0 < minted)
      (returned : minted = (mintQuote deposit s.weight s.project.net q.units q.supply).1)
      (emptyTarget : s.weight = 0 → s.targetNum ≤ s.targetDen)
      (writes : z = s.write left q right (afterMint (s.project.account q.project) deposit)
        (q.balances.split minted)) :
      Step s (.mint deposit minted) z
  | redeem (left right : List QuestionRow) (q : QuestionRow) (burned payout : Nat)
      (selected : s.questions = left ++ q :: right)
      (positive : 0 < burned) (success : q.balances.CanBurn burned)
      (sent : payout = (afterBurn (s.project.account q.project) burned).1)
      (writes : z = s.write left q right (afterBurn (s.project.account q.project) burned).2
        (q.balances.merge burned)) :
      Step s (.redeem burned payout) z

theorem Step.keeps_clock (step : Step s call z) : z.clock = s.clock := by
  cases step <;> rename_i writes <;> simp only [writes, Snapshot.write]

theorem Step.toPortfolio (step : Step s call z) (valid : s.project.WellFormed) :
    Portfolio.Step s.project call.deposit call.payout z.project := by
  cases step with
  | mint left right q deposit minted selected positive shares returned emptyTarget writes =>
    rw [writes, project_write (heldEq := (q.balances.split_held minted).trans
      (congrArg (q.balances.held + ·) returned))]
    exact Portfolio.Step.mint _ _ _ _ _ (by simp [Snapshot.project, selected])
      valid positive (returned ▸ shares) emptyTarget
  | redeem left right q burned payout selected positive success sent writes =>
    obtain ⟨owned, held⟩ := q.balances.merge_held burned success
    have heldEq : (q.balances.merge burned).held =
        (afterBurn (s.project.account q.project) burned).2.held := held
    rw [writes, project_write heldEq]
    simp only [Call.deposit, Call.payout, sent]
    exact Portfolio.Step.redeem s.project (left.map QuestionRow.project)
      (right.map QuestionRow.project) q.project burned (by simp [Snapshot.project, selected])
      valid positive owned

inductive History (opening : Snapshot) : List Call → Snapshot → Prop where
  | nil : opening.project.WellFormed → History opening [] opening
  | snoc : History opening calls s → Step s call z → z.project.WellFormed →
      History opening (calls ++ [call]) z

theorem History.toPortfolio (history : History opening calls z) :
    z.project.WellFormed ∧ Portfolio.Run opening.project (deposits calls) (payouts calls) z.project := by
  induction history with
  | nil valid => exact ⟨valid, Portfolio.Run.nil valid⟩
  | snoc _ step valid ih =>
    refine ⟨valid, ?_⟩
    simpa [deposits, payouts, List.sum_append_nat] using
      Portfolio.Run.snoc ih.2 (step.toPortfolio ih.1) valid

theorem History.common_clock (history : History opening calls z) : z.clock = opening.clock := by
  induction history with
  | nil => rfl
  | snoc _ step _ ih => exact step.keeps_clock.trans ih

-- Ordinary public quote at the common endpoint clock, requested for the
-- complete sets available across all three actual balances.
def Snapshot.quote (s : Snapshot) (q : QuestionRow) : Nat :=
  if q.balances.held = 0 then 0 else
    let burned := redeemed q.units q.supply q.balances.held
    if burned = 0 then 0 else if burned = s.weight then s.cash
    else burned * s.project.net / (s.weight * scale)

def Snapshot.quoteSum (s : Snapshot) : Nat :=
  (s.questions.map s.quote).sum

theorem Snapshot.quoteSum_eq {s : Snapshot} (valid : s.project.WellFormed) :
    s.quoteSum = s.project.aggregateQuote := by
  unfold Snapshot.quoteSum Portfolio.Book.aggregateQuote
  simp only [Snapshot.project, List.map_map, Function.comp_def]
  apply congrArg List.sum
  apply List.map_congr_left
  intro q member
  exact (Portfolio.question_quote_source s.project q.project valid
    (List.mem_map_of_mem member)).symm

/-- A history measured from a suffix boundary includes the value held at that boundary. -/
theorem suffix_allowance (history : History opening calls z) :
    payouts calls + z.quoteSum ≤ deposits calls + opening.project.openingAllowance := by
  obtain ⟨valid, run⟩ := history.toPortfolio
  rw [Snapshot.quoteSum_eq valid]
  exact Portfolio.finite_redemption_bound run

theorem deposits_only (history : History opening calls z)
    (empty : ∀ q ∈ opening.questions, q.balances.held = 0) :
    payouts calls + z.quoteSum ≤ deposits calls := by
  obtain ⟨valid, run⟩ := history.toPortfolio
  rw [Snapshot.quoteSum_eq valid]
  apply Portfolio.no_profit_zero_holdings run
  intro q member
  obtain ⟨row, inRows, rfl⟩ := List.mem_map.mp member
  exact empty row inRows

#print axioms Balances.split_held
#print axioms Balances.merge_held
#print axioms Step.keeps_clock
#print axioms Step.toPortfolio
#print axioms History.toPortfolio
#print axioms History.common_clock
#print axioms Snapshot.quoteSum_eq
#print axioms suffix_allowance
#print axioms deposits_only

end Inv67.PublicRun
