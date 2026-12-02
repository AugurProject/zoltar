import Inv66
import Inv05OpeningSource

namespace Inv05.Current
open Inv66

-- The projected balances at a fresh mapping key have Solidity's uint defaults.
-- The checked createBook writes leave these fields untouched.
private structure OpeningBalances where
  cash : Nat := 0
  units : Nat := 0
  remainder : Nat := 0

private def opening : OpeningBalances := {}

def requiredCash (units numerator denominator remainder : Nat) : Nat :=
  ceilDiv (ceilDiv (units * numerator) denominator + remainder) scale

theorem first_issuance (deposit : Nat) :
    let cash := opening.cash
    let units := opening.units
    let remainder := opening.remainder
    let required := requiredCash units openingNumerator openingDenominator remainder
    let net := netCash cash remainder
    let bought := purchased deposit units net
    let residual := deposit * scale * units - bought * net
    (openingNumerator, openingDenominator) = (1, 1) ∧
    required = 0 ∧ required ≤ cash ∧ net = 0 ∧
    bought = deposit * scale ∧ residual = 0 ∧ ¬ residual < net := by
  simp [opening, openingNumerator, openingDenominator, requiredCash, ceilDiv, netCash, purchased]

end Inv05.Current

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for dep in ← collectAxioms ``Inv05.Current.first_issuance do
    unless allowed.contains dep do throwError "Unexpected first issuance axiom {dep}"
