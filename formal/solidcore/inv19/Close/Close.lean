import CloseSource

namespace Inv19.Close

open Inv62 (limit)

private theorem previewAccounting {cap funded lot floor marginal : Nat}
    {stored : AccountingClearing}
    (fundedFits : funded < limit) (lotFits : lot < limit)
    (run : preview cap funded lot floor marginal = some stored) :
    stored.filled < limit ∧ engineGross stored.filled lot = some stored.gross := by
  by_cases noCap : cap = 0
  · simp [preview, noCap] at run
    subst stored
    exact ⟨by decide, (Inv19.empty lot 0 lotFits (by decide)).1⟩
  by_cases noFill : funded = 0
  · simp [preview, noCap, noFill] at run
    subst stored
    exact ⟨by decide, (Inv19.empty lot 0 lotFits (by decide)).1⟩
  · unfold preview at run
    simp only [ite_eq_right noCap, ite_eq_right noFill] at run
    change (engineGross funded lot >>= _) = some stored at run
    cases h : engineGross funded lot with
    | none => simp [h] at run
    | some gross =>
      rw [h] at run
      cases soldEq : (SolidCore.Solidity.Source.checkedMul true funded (max marginal floor)).toOption with
      | none => simp [soldEq] at run
      | some sold =>
        simp [soldEq] at run
        subst stored
        exact ⟨fundedFits, h⟩

def positiveOperand (amount : Nat) : Option Nat :=
  if amount = 0 then none else some amount

private theorem engineOperand {gross withdrawn after : Nat} {receipt : Option Nat}
    (run : enginePayment gross withdrawn = some (after, receipt)) :
    tokenOperand receipt = positiveOperand gross := by
  by_cases zero : gross = 0
  · simp [enginePayment, zero] at run
    simp [← run.2, tokenOperand, positiveOperand, zero]
  · unfold enginePayment at run
    simp only [ite_eq_right zero] at run
    cases h : (SolidCore.Solidity.Source.checkedAdd true withdrawn gross).toOption with
    | none => simp [h] at run
    | some value =>
      simp [h] at run
      simp [← run.2, tokenOperand, positiveOperand, zero]

private theorem adapterOperands {gross shortfall net : Nat} {burn fork : Option Nat}
    (grossFits : gross < limit) (shortfallFits : shortfall < limit)
    (run : adapterPayment gross shortfall = some (net, burn, fork)) :
    adapterSplit gross shortfall = some (net, gross - shortfall) ∧
    tokenOperand burn = positiveOperand (gross - shortfall) ∧
    tokenOperand fork = positiveOperand net := by
  rw [split_exact grossFits shortfallFits]
  by_cases excess : shortfall < gross
  · simp [adapterPayment, excess, Inv62.sub_checked _ _ grossFits shortfallFits,
      Inv62.sub, Nat.le_of_lt excess] at run
    obtain ⟨rfl, rfl, rfl⟩ := run
    simp [Nat.min_eq_right (Nat.le_of_lt excess), tokenOperand, positiveOperand]
  · have le := Nat.le_of_not_gt excess
    simp [adapterPayment, excess] at run
    obtain ⟨rfl, rfl, rfl⟩ := run
    simp [Nat.min_eq_left le, Nat.sub_eq_zero_of_le le, tokenOperand, positiveOperand]

/-- Accounting results from the source projection, before introducing balance readings. -/
theorem operands {opened eligible : Bool} {target funded lot shortfall withdrawn floor marginal : Nat}
    {previous : AccountingClearing} {trace : Trace}
    (fresh : opened = false → previous = {})
    (fundedFits : funded < limit) (lotFits : lot < limit) (shortfallFits : shortfall < limit)
    (success : close opened eligible target funded lot shortfall withdrawn previous floor marginal = some trace) :
    trace.stored.filled < limit ∧
    engineGross trace.stored.filled lot = some trace.stored.gross ∧
    adapterSplit trace.stored.gross shortfall =
      some (trace.returned, trace.stored.gross - shortfall) ∧
    tokenOperand trace.receipt = positiveOperand trace.stored.gross ∧
    tokenOperand trace.burn = positiveOperand (trace.stored.gross - shortfall) ∧
    tokenOperand trace.fork = positiveOperand trace.returned := by
  cases opened with
  | false =>
    rw [fresh rfl] at success
    simp [close] at success
    subst trace
    obtain ⟨gross, split⟩ := Inv19.empty lot shortfall lotFits shortfallFits
    exact ⟨by change 0 < limit; decide, gross, by simpa using! split, rfl,
      by simp [tokenOperand, positiveOperand], rfl⟩
  | true =>
    simp only [close, ite_true] at success
    cases hp : preview (if eligible then target else 0) funded lot (if eligible then floor else 0) marginal with
    | none => simp [hp] at success
    | some stored =>
      obtain ⟨filledFits, gross⟩ := previewAccounting fundedFits lotFits hp
      have grossFits := (gross_on_success filledFits lotFits gross).2
      cases he : enginePayment stored.gross withdrawn with
      | none => simp [hp, he] at success
      | some payment =>
        obtain ⟨after, receipt⟩ := payment
        cases ha : adapterPayment stored.gross shortfall with
        | none => simp [hp, he, ha] at success
        | some transfers =>
          obtain ⟨net, burn, fork⟩ := transfers
          simp [hp, he, ha] at success
          subst trace
          obtain ⟨split, hb, hf⟩ := adapterOperands grossFits shortfallFits ha
          exact ⟨filledFits, gross, split, engineOperand he, hb, hf⟩

/-- External facts on a token call that reached the two balance equations. -/
structure Observation where
  readings : Movement
  hasCode : Prop
  callSucceeded : Prop
  emptyReturn : Prop
  decodedTrue : Prop

/-- A skipped leg has no token observations. Its identity movement is a
    bookkeeping boundary used when chaining the three legs. -/
def Observed (operand : Option Nat) (observation : Option Observation) (m : Movement) : Prop :=
  m.fits ∧
    match operand, observation with
    | none, none => m.accepted 0
    | some amount, some obs =>
        obs.readings = m ∧ obs.hasCode ∧ obs.callSucceeded ∧
        (obs.emptyReturn ∨ obs.decodedTrue) ∧ reportedDeltas m amount
    | _, _ => False

private theorem accepted {amount : Nat} {observation : Option Observation} {m : Movement}
    (checked : Observed (positiveOperand amount) observation m) :
    m.fits ∧ m.accepted amount := by
  by_cases zero : amount = 0
  · subst amount
    cases observation with
    | none => exact checked
    | some obs => exact False.elim checked.2
  · cases observation with
    | none =>
      simp [Observed, positiveOperand, zero] at checked
    | some obs =>
      simp only [Observed, positiveOperand, ite_eq_right zero] at checked
      obtain ⟨fits, _, _, _, _, deltas⟩ := checked
      refine ⟨fits, ?_⟩
      simpa only [Movement.accepted, exactTransfer, ite_eq_right zero, reportedDeltas] using deltas

private theorem reachedAccounting {opened : Bool} {quote : QuoteInputs}
    {target funded lot shortfall withdrawn floor marginal : Nat}
    {previous : AccountingClearing} {trace : Trace}
    (success : sourceClose opened quote target funded lot shortfall withdrawn
      previous floor marginal = some trace) :
    ∃ eligible, close opened eligible target funded lot shortfall withdrawn
      previous floor marginal = some trace := by
  unfold sourceClose at success
  split at success
  next =>
    cases h : eligibility quote.forkTime quote.deadline quote.settled quote.funded with
    | none => simp [h] at success
    | some eligible => exact ⟨eligible, by simpa [h] using success⟩
  next => exact ⟨false, success⟩

/-- Fork credit is measured at its incoming send, before further settlement.
    The two seam equalities are local adapter-balance frame premises. -/
theorem reconcile {opened : Bool} {quote : QuoteInputs} {target funded lot shortfall withdrawn floor marginal : Nat}
    {previous : AccountingClearing} {trace : Trace} {receipt fork burn : Movement}
    {receiptObs burnObs forkObs : Option Observation}
    (fresh : opened = false → previous = {})
    (fundedFits : funded < limit) (lotFits : lot < limit) (shortfallFits : shortfall < limit)
    (success : sourceClose opened quote target funded lot shortfall withdrawn previous floor marginal = some trace)
    (received : Observed (tokenOperand trace.receipt) receiptObs receipt)
    (burned : Observed (tokenOperand trace.burn) burnObs burn)
    (forwarded : Observed (tokenOperand trace.fork) forkObs fork)
    (afterReceipt : receipt.recipientAfter = burn.senderBefore)
    (afterBurn : burn.senderAfter = fork.senderBefore) :
    trace.stored.gross = trace.stored.filled * lot ∧
    receipt.credit = trace.stored.gross ∧ receipt.debit = receipt.credit ∧
    fork.credit = trace.returned ∧ fork.credit = min receipt.credit shortfall ∧
    burn.credit = receipt.credit - shortfall ∧
    fork.credit + burn.credit = receipt.credit ∧
    fork.debit + burn.debit = receipt.credit ∧
    fork.senderAfter = receipt.recipientBefore := by
  obtain ⟨_, accounting⟩ := reachedAccounting success
  obtain ⟨filledFits, gross, split, hr, hb, hf⟩ :=
    operands fresh fundedFits lotFits shortfallFits accounting
  rw [hr] at received
  rw [hb] at burned
  rw [hf] at forwarded
  obtain ⟨receiptFits, receiptAccepted⟩ := accepted received
  obtain ⟨burnFits, burnAccepted⟩ := accepted burned
  obtain ⟨forkFits, forkAccepted⟩ := accepted forwarded
  have ⟨grossEq, grossFits⟩ := gross_on_success filledFits lotFits gross
  have facts := proceeds filledFits lotFits shortfallFits gross split
    receiptFits forkFits burnFits receiptAccepted forkAccepted burnAccepted afterReceipt afterBurn
  have netEq : trace.returned = min trace.stored.gross shortfall := by
    rw [split_exact grossFits shortfallFits] at split
    exact congrArg Prod.fst (Option.some.inj split).symm
  obtain ⟨hc, hd, hn, hs, hsum, hdebit, hframe⟩ := facts
  rw [← grossEq] at hc
  exact ⟨grossEq, hc, hd, by rw [hn, hc, netEq], hn, hs, hsum, hdebit, hframe⟩

theorem one_unit {opened : Bool} {quote : QuoteInputs} {target funded lot withdrawn floor marginal : Nat}
    {previous : AccountingClearing} {trace : Trace}
    (fresh : opened = false → previous = {})
    (fundedFits : funded < limit) (lotFits : lot < limit)
    (success : sourceClose opened quote target funded lot 1 withdrawn previous floor marginal = some trace)
    (positive : 0 < trace.stored.gross) :
    trace.returned = 1 ∧ tokenOperand trace.fork = some 1 ∧
    tokenOperand trace.burn = positiveOperand (trace.stored.gross - 1) := by
  obtain ⟨_, accounting⟩ := reachedAccounting success
  obtain ⟨filledFits, gross, split, _, hb, hf⟩ :=
    operands fresh fundedFits lotFits (by decide) accounting
  rw [Inv19.one_unit positive (gross_on_success filledFits lotFits gross).2] at split
  have net : trace.returned = 1 := congrArg Prod.fst (Option.some.inj split).symm
  exact ⟨net, by simpa [net, positiveOperand] using hf, hb⟩

-- Exercise the generated control flow, including calls skipped inside send.
private def amounts (trace : Trace) :=
  (trace.stored.filled, trace.stored.gross, trace.returned,
    trace.receipt, trace.burn, trace.fork, tokenOperand trace.fork)

private def currentQuote : QuoteInputs := ⟨0, 100000, 100000, true⟩
private def staleQuote : QuoteInputs := {currentQuote with settled := 1}

example : (sourceClose false currentQuote 2 2 3 1 4 {} 8 9).map amounts =
    some (0, 0, 0, none, none, none, none) := rfl

example : (sourceClose true staleQuote 2 2 3 1 4 {} 8 9).map amounts =
    some (0, 0, 0, none, none, some 0, none) := rfl

example : (sourceClose true currentQuote 2 0 3 1 4 {} 8 9).map amounts =
    some (0, 0, 0, none, none, some 0, none) := rfl

example : (sourceClose true currentQuote 2 1 1 1 4 {} 8 9).map amounts =
    some (1, 1, 1, some 1, none, some 1, some 1) := rfl

example : (sourceClose true currentQuote 2 1 3 1 4 {} 8 9).map amounts =
    some (1, 3, 1, some 3, some 2, some 1, some 1) := rfl

example : (sourceClose true currentQuote 2 1 3 4 4 {} 8 9).map amounts =
    some (1, 3, 3, some 3, none, some 3, some 3) := rfl

example : (sourceClose true currentQuote 2 1 3 0 4 {} 8 9).map amounts =
    some (1, 3, 0, some 3, some 3, some 0, none) := rfl

example :
    (sourceClose true currentQuote 2 1 3 1 4 {} 8 9).map
      (fun trace => (trace.stored, trace.result, trace.withdrawnAfter)) =
    some (⟨1, 3, 9, 9, false⟩, ⟨1, 1, 9, 9, false⟩, 7) := rfl

example : (sourceClose true currentQuote 2 1 3 1 (limit - 1) {} 8 9).isNone =
    true := by decide

example : (sourceClose true {currentQuote with settled := 100001} 2 1 3 1 4 {} 8 9).isNone =
    true := by decide

end Inv19.Close

#print axioms Inv19.Close.reconcile
#print axioms Inv19.Close.one_unit
