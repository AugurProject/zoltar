import Caps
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

end Inv03.OperandCaps

#print axioms Inv03.OperandCaps.quote
