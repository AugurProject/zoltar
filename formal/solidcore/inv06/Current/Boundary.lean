import Inv06Proved

open SolidCore.Solidity

namespace Inv06.Current

/-- Conversion-only composition at a fixed fee remainder and book composition. -/
theorem roundTrip (s : Source.State) (cash units carry deposit added : Nat)
    (cashCap : cash + deposit < 2^128) (unitCap : units + added < 2^128)
    (book : (cash = 0 ∧ units = 0 ∧ carry = 0) ∨ (0 < units ∧ carry < cash * 10^9))
    (mint : Inv05.mint s deposit units (cash * 10^9 - carry) = some added) :
    ∃ paid, Inv06.redeem s (cash + deposit) (units + added) carry added = some paid ∧
      (paid = deposit ∨ paid + 1 = deposit) := by
  obtain ⟨paid, returned, bound⟩ :=
    Inv06.immediateRedemption s cash units carry deposit added cashCap unitCap book mint
  exact ⟨paid, returned, by omega⟩

theorem empty (s : Source.State) (deposit : Nat)
    (cashCap : deposit < 2^128) (unitCap : deposit * 10^9 < 2^128) :
    Inv05.mint s deposit 0 0 = some (deposit * 10^9) ∧
      Inv06.redeem s deposit (deposit * 10^9) 0 (deposit * 10^9) = some deposit :=
  Inv06.firstRedemption s deposit cashCap unitCap

end Inv06.Current

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound, ``Lean.ofReduceBool, ``Lean.trustCompiler]
  for theoremName in #[``Inv06.Current.roundTrip, ``Inv06.Current.empty,
      ``Inv06.fundedRedemption, ``Inv06.publicRedeem] do
    for dep in ← collectAxioms theoremName do
      unless allowed.contains dep do
        throwError "Unexpected axiom {dep} in {theoremName}"
