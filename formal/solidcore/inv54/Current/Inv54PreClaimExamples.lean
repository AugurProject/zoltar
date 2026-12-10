import Inv54CursorStart

set_option autoImplicit false

namespace Inv54.Current.PreClaimExamples
open Inv51 Inv54.Eligibility

private def terms : Terms := ⟨3, 6, 12, by decide⟩
private def first : Bid := ⟨9, 4, 5⟩
private def second : Bid := ⟨11, 4, 2⟩
private def better : Bid := ⟨13, 2, 1⟩
private def one := empty.admit first
private def two := one.admit second
private def refunded := two.refund 2
private def closed := refunded.admit better
private def claimed : Nat → Bool := mark (fun _ => false) 2

private theorem admissions : BeforeFinalization terms two (fun _ => false) := by
  have oneRun : BeforeFinalization terms one (fun _ => false) := by
    simpa [one] using BeforeFinalization.submit (.start (terms := terms)) first
      (.submit empty first (by decide) (by decide) (by decide) (by decide) (by decide))
  simpa [two] using BeforeFinalization.submit oneRun second
    (.submit one second (by decide) (by decide) (by decide) (by decide) (by decide))

private theorem earlyClaim : BeforeFinalization terms refunded claimed := by
  have refundedRun := BeforeFinalization.refund admissions 2 second (by rfl) (by decide)
    (by rfl) 6 (by rfl) (by decide)
  exact .claim refundedRun 2 (by rfl) (by rfl)

/-- The excluded bid is refunded and claimed while open. A subsequent better bid
    changes the tree and prefix, yet the claimed bid stays empty at all smaller caps
    and every floor, including floors higher than every admitted price. -/
theorem claim_then_more_bidding (cap floor : Nat) (within : cap ≤ 6) :
    allocation terms closed (second.entry 2) cap floor = 0 := by
  exact preclaimed_zero earlyClaim
    (.next .refl (.submit refunded better (by decide) (by decide)
      (by decide) (by decide) (by decide))) (by rfl) (by rfl) cap floor within

/-- A bid that still has positive fill gets a zero early-refund quote. The guarded
    refund constructor therefore cannot supply a refund witness for this call. -/
theorem live_bid_cannot_refund : quote terms two 1 = some 0 := rfl

/-- A refund without a claim keeps the claim flag clear. The flags are independent. -/
theorem refund_does_not_claim :
    BeforeFinalization terms refunded (fun _ => false) :=
  .refund admissions 2 second (by rfl) (by decide) (by rfl) 6 (by rfl) (by decide)

end Inv54.Current.PreClaimExamples

#print axioms Inv54.Current.PreClaimExamples.claim_then_more_bidding
#print axioms Inv54.Current.PreClaimExamples.live_bid_cannot_refund
#print axioms Inv54.Current.PreClaimExamples.refund_does_not_claim
