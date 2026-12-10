import Inv08MainReleaseBounds
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainRelease
open MainExpiry MainPreview

theorem settledHeader (s : State) (base id : Nat) (fit : id<2^48) :
    durationAt (settledState s base id) base=durationAt s base ∧
    latestAt (settledState s base id) base=latestAt s base ∧
    settledAt (settledState s base id) base=id := by
  let raw := s.loadSlot (memberSlot base 0)
  obtain ⟨digits,seen⟩ := Packed.represent raw
  let bounded : Fin Packed.B := ⟨id,fit⟩
  let updated := {digits with c:=bounded}
  have write := Packed.setSettled raw digits seen bounded
  have stored : (settledState s base id).loadSlot (memberSlot base 0)=updated.pack := by
    change (s.storeSlot (memberSlot base 0) (wordReplaceBitRange 96 48 raw id)).loadSlot (memberSlot base 0)=_
    rw [slotAfter,ite_eq_left rfl]
    exact write
  have before (offset : Nat) : wordBitRange offset 48 raw=wordBitRange offset 48 digits.pack := by
    simp only [wordBitRange,seen,show Shared.norm digits.pack=digits.pack from Nat.mod_eq_of_lt (Packed.fits _)]
  have old := Packed.readDigits digits
  have after := Packed.readDigits updated
  refine ⟨?_,?_,?_⟩
  · change wordBitRange 0 48 ((settledState s base id).loadSlot (memberSlot base 0))=wordBitRange 0 48 raw
    rw [stored,before 0]
    exact after.1.trans old.1.symm
  · change wordBitRange 48 48 ((settledState s base id).loadSlot (memberSlot base 0))=wordBitRange 48 48 raw
    rw [stored,before 48]
    exact after.2.1.trans old.2.1.symm
  · change wordBitRange 96 48 ((settledState s base id).loadSlot (memberSlot base 0))=id
    rw [stored]
    exact after.2.2.1

theorem fullRead (value : Nat) (fit : value<R) : wordBitRange 0 256 value=value := by
  norm_num [wordBitRange,Shared.norm,Shared.wordModulus,EvmYul.UInt256.size,R] at fit ⊢
  omega

theorem cursorAfterCredit (s : State) (base amount : Nat)
    (fit : cursorAt s base+amount*durationAt s base<R) :
    cursorAt (creditState s base amount) base=cursorAt s base+amount*durationAt s base := by
  unfold cursorAt creditState
  rw [slotAfter,ite_eq_left rfl,show Shared.norm (cursorAt s base+amount*durationAt s base)=
    cursorAt s base+amount*durationAt s base from Nat.mod_eq_of_lt fit]
  exact fullRead _ fit

theorem outstandingAfterDebit (s : State) (base amount : Nat) :
    outstandingAt (debitState s base amount) base=outstandingAt s base-amount := by
  have fit : outstandingAt s base-amount<R := lt_of_le_of_lt (Nat.sub_le _ _) (by exact Nat.mod_lt _ (by decide))
  unfold outstandingAt debitState
  rw [slotAfter,ite_eq_left rfl,show Shared.norm (outstandingAt s base-amount)=outstandingAt s base-amount from Nat.mod_eq_of_lt fit]
  exact fullRead _ fit

theorem headerBeforeSettled (s : State) (base amount : Nat) :
    (debitState (creditState s base amount) base amount).loadSlot (memberSlot base 0)=s.loadSlot (memberSlot base 0) := by
  unfold debitState creditState
  rw [slotAfter,ite_eq_right (slotsDistinct base 1 0 (by decide) (by decide) (by decide)),
    slotAfter,ite_eq_right (slotsDistinct base 2 0 (by decide) (by decide) (by decide))]

theorem releaseFields (s : State) (base amount id : Nat)
    (bound : cursorAt s base+amount*durationAt s base<R) (idf : id<2^48) :
    let post := releaseState s base amount id
    cursorAt post base=cursorAt s base+amount*durationAt s base ∧
    outstandingAt post base=outstandingAt s base-amount ∧
    durationAt post base=durationAt s base ∧ latestAt post base=latestAt s base ∧ settledAt post base=id := by
  let intermediate := debitState (creditState s base amount) base amount
  have header := settledHeader intermediate base id idf
  refine ⟨?_,?_,?_,?_,header.2.2⟩
  · change wordBitRange 0 256 ((settledState intermediate base id).loadSlot (memberSlot base 2))=_
    unfold settledState
    rw [slotAfter,ite_eq_right (slotsDistinct base 0 2 (by decide) (by decide) (by decide))]
    dsimp only [intermediate,debitState]
    rw [slotAfter,ite_eq_right (slotsDistinct base 1 2 (by decide) (by decide) (by decide))]
    exact cursorAfterCredit s base amount bound
  · change wordBitRange 0 256 ((settledState intermediate base id).loadSlot (memberSlot base 1))=_
    unfold settledState
    rw [slotAfter,ite_eq_right (slotsDistinct base 0 1 (by decide) (by decide) (by decide))]
    change outstandingAt (debitState (creditState s base amount) base amount) base=_
    rw [outstandingAfterDebit,outstandingAfterCredit]
  · apply header.1.trans
    exact congrArg (wordBitRange 0 48) (headerBeforeSettled s base amount)
  · apply header.2.1.trans
    exact congrArg (wordBitRange 48 48) (headerBeforeSettled s base amount)

theorem accounting (s : State) (base tm : Nat) (h : Ready s base tm) :
    let post := releaseState s base (payout s base tm) (q s base tm)
    cursorAt post base=cursorAt s base+payout s base tm*durationAt s base ∧
    outstandingAt post base=outstandingAt s base-payout s base tm ∧
    durationAt post base=durationAt s base ∧ latestAt post base=latestAt s base ∧ settledAt post base=q s base tm :=
  releaseFields s base _ _ (creditFits h) h.preview.qFit

#print axioms settledHeader
#print axioms accounting
end Inv08.MainRelease
