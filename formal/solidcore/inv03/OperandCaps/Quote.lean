import StreamBudget
import Current

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division

namespace Inv03.OperandCaps

theorem quote (state : State) (q supply rate cash carry total : Nat) (live : List Nat)
    (question : QuestionHistory q) (book : BookHistory total live)
    (supplyWord : supply < R) (rateBound : rate ≤ 10^18) (cashBound : cash < 2^128)
    (netPositive : carry < cash * 10^9) (totalPositive : 0 < total) :
    let net := cash * 10^9 - carry
    let floorCash := ceilQuot (supply * rate) (10^18)
    ∃ b, feeBudget state q supply rate net total = some b ∧
      (floorCash ≤ rawValue q net total →
        b ≤ q ∧ floorCash ≤ rawValue (q - b) net total ∧
        (b < q → rawValue (q - (b + 1)) net total < floorCash) ∧
        ∀ removed, removed ≤ q →
          (floorCash ≤ rawValue (q - removed) net total ↔ removed ≤ b)) ∧
      (rawValue q net total < floorCash → b = 0) := by
  obtain ⟨qBound, totalBound⟩ := operand_caps question book
  exact Current.quote state q supply rate cash carry total supplyWord rateBound
    cashBound qBound totalBound netPositive totalPositive

theorem snapshot_quote (state : State) (stored supply rate cash carry total principal : Nat)
    (streamRate start finish clock : Nat) (seconds : Nat → Nat)
    (row : Row stored principal streamRate start finish) (book : Total total)
    (modes : Modes seconds) (ordered : start ≤ clock)
    (supplyWord : supply < R) (rateBound : rate ≤ 10^18) (cashBound : cash < 2^128)
    (netPositive : carry < cash * 10^9) (totalPositive : 0 < total) :
    let debit := debitAt streamRate start finish clock seconds
    let q := stored - debit
    let net := cash * 10^9 - carry
    let floorCash := ceilQuot (supply * rate) (10^18)
    debit ≤ stored ∧ ∃ b, feeBudget state q supply rate net total = some b ∧
      (floorCash ≤ rawValue q net total →
        b ≤ q ∧ floorCash ≤ rawValue (q - b) net total ∧
        (b < q → rawValue (q - (b + 1)) net total < floorCash) ∧
        ∀ removed, removed ≤ q →
          (floorCash ≤ rawValue (q - removed) net total ↔ removed ≤ b)) ∧
      (rawValue q net total < floorCash → b = 0) := by
  have opening := row.sound
  have fit := (read_cover modes opening.2 ordered).1
  have question := Snapshot.fee opening.1 _ fit
  refine ⟨fit, ?_⟩
  exact Current.quote state _ supply rate cash carry total supplyWord rateBound cashBound
    (Nat.lt_of_le_of_lt question.bounds.1 question.bounds.2) book.bound netPositive totalPositive

end Inv03.OperandCaps

#print axioms Inv03.OperandCaps.quote
#print axioms Inv03.OperandCaps.snapshot_quote
