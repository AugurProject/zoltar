/-! INV-22 on main `4e35331bcc`: the per-lot fee accumulator of `claimBid` in
`SecurityPoolCapitalRepairAuctionDelegate.sol` (fee statements at lines 70-97), bound statement by
statement by `check.py`. Fees accrue to the cohort only when a bid with filled lots is
claimed (`commitmentIndex.claim`), and are divided over the lots still unclaimed at that
moment. The division remainder is carried into the next accrual. -/

namespace Inv22Current

/-- `REPAIR_AUCTION_FEES_PER_LOT_SCALE`. -/
def scale : Nat := 10 ^ 18

/-- The `RepairAuctionCohort` fields this clause reads. -/
structure Cohort where
  remainingLots : Nat
  feesPerLot : Nat
  remainder : Nat
  unallocated : Nat
  deriving DecidableEq, Repr

/-- `installRepairAuctionCohort`: every lot unclaimed and a zero accumulator. -/
def install (lots : Nat) : Cohort := ⟨lots, 0, 0, 0⟩

/-- One `claimBid` for a bid with `lots > 0` filled lots, with `added` fees accrued since
    the previous claim. Returns the cohort after the claim and the fee paid to the bid. -/
def claim (c : Cohort) (lots added : Nat) : Cohort × Nat :=
  let accrued :=
    if added ≠ 0 then
      let scaled := added * scale + c.remainder
      { c with feesPerLot := c.feesPerLot + scaled / c.remainingLots,
               remainder := scaled % c.remainingLots, unallocated := c.unallocated + added }
    else c
  let fee := lots * accrued.feesPerLot / scale
  ({ accrued with unallocated := accrued.unallocated - fee,
                  remainingLots := accrued.remainingLots - lots }, fee)

/-- Accumulator reading (INV-61's "lots times the per-lot accumulator, rounded down"):
    the fee is exactly that, by the claim statement itself. -/
theorem fee_is_lots_times_accumulator (c : Cohort) (lots added : Nat) :
    (claim c lots added).2 =
      lots * (if added ≠ 0 then c.feesPerLot + (added * scale + c.remainder) / c.remainingLots
              else c.feesPerLot) / scale := by
  unfold claim
  split <;> rfl

/-! Witness for the exact-share reading. Two bids, `10^9` lots and `1` lot. The large bid
is claimed first, when the cohort has earned `10^9` attoETH. The small bid is claimed
next, after one more attoETH. -/

def first : Cohort × Nat := claim (install (10 ^ 9 + 1)) (10 ^ 9) (10 ^ 9)
def second : Cohort × Nat := claim first.1 1 1

/-- The fee paid to the one-lot bid. -/
example : second.2 = 2 := by decide

/-- Its exact per-lot share of what the cohort earned while it was unclaimed is
    `10^9 / (10^9 + 1) + 1 / 1 = (2·10^9 + 1) / (10^9 + 1)`, whose floor is 1. -/
example : (10 ^ 9 * 1 + 1 * (10 ^ 9 + 1)) / (10 ^ 9 + 1) = 1 := by decide

/-- So under the exact-share reading the bid receives more than its rounded-down share. -/
example : second.2 > (10 ^ 9 * 1 + 1 * (10 ^ 9 + 1)) / (10 ^ 9 + 1) := by decide

/-- No value is created: the two fees equal everything earned, and nothing is unallocated. -/
example : first.2 + second.2 = 10 ^ 9 + 1 ∧ second.1.unallocated = 0 ∧ second.1.remainingLots = 0 := by
  decide

#print axioms fee_is_lots_times_accumulator

end Inv22Current
