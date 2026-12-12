import PurchaseAccounting

/-! The catalogue clause "Above the minimum, the amount it has released at any second is less
than one raw unit above the exact holding-rate accrual on that principal" has two readings:

* per fee: the fee's own vesting `F · min(e, P) / P`, exact or floored (`releaseBound`);
* aggregate: the whole units the purchase-fee schedule releases after the fee is funded.

This file replays the purchase schedule with the INV-08 single-schedule transitions that
`Inv08Current` binds to `SecurityPoolCapitalFeeStreams` and gives a configuration where the
aggregate reading fails while the per-fee reading holds. It states no claim about which
reading the catalogue intends. -/

namespace Inv50.Current.Witness

open Inv08 Inv08.Current

/-- Purchase-fee period one day, annual rate 100% (10,000 bps), no minimum fee. -/
abbrev period : Nat := 86400
abbrev bps : Nat := 10000
abbrev funded : Nat := 1000000

/-- An older purchase on principal 365 is charged exactly one unit. -/
abbrev olderFee : Nat := purchaseFee 365 365 bps period 0
/-- The purchase under test, on principal 432,000, is charged above the minimum. -/
abbrev fee : Nat := purchaseFee 432000 432000 bps period 0

/-- Older fee funded at `funded`; capital checkpoints 86,368 s later; the purchase under
test checkpoints and funds at that time; the schedule is quoted 73 s after it. -/
def beforeFee : State := release (addStream (genesis period funded) olderFee) (funded + 86368)
def afterFee : State := addStream beforeFee fee

theorem aggregateWitness :
    olderFee = 1 ∧ fee = 1184 ∧
    -- the purchase under test is above the minimum fee
    0 < periodCharge (purchaseBase 432000 432000) bps period ∧
    -- exact holding-rate accrual on its principal after 73 s is exactly one unit
    432000 * bps * 73 = 1 * denominator ∧
    -- the schedule releases two whole units in those 73 s: not less than accrual + 1
    preview afterFee (funded + 86368 + 73) = 2 ∧
    -- the fee's own vesting in those 73 s floors to one unit, below accrual + 1
    fee * min 73 period / period = 1 := by
  decide

end Inv50.Current.Witness

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv50.Current.Witness.aggregateWitness] do
    let axioms ← Lean.collectAxioms name
    unless axioms.all allowed.contains do
      throwError "{name} uses unexpected axioms: {axioms}"
