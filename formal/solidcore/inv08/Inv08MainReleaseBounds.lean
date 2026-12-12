import Inv08MainReleaseStorage
import Inv08MainPreviewFrames
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainRelease
open MainExpiry MainPreview

theorem slotsDistinct (base i j : Nat) (I : i<R) (J : j<R) (different : i≠j) :
    Shared.norm (memberSlot base i)≠Shared.norm (memberSlot base j) := by
  intro same
  have congr : Nat.ModEq R (Shared.norm base+i) (Shared.norm base+j) := by
    change (Shared.norm base+i)%R=(Shared.norm base+j)%R
    simpa only [memberSlot,normWord,Shared.norm,Shared.wordModulus,EvmYul.UInt256.size,R,Nat.reducePow,Nat.mod_mod] using same
  have cancelled := Nat.ModEq.add_left_cancel' (Shared.norm base) congr
  apply different
  change i%R=j%R at cancelled
  simpa only [Nat.mod_eq_of_lt I,Nat.mod_eq_of_lt J] using cancelled

theorem outstandingAfterCredit (s : State) (base amount : Nat) :
    outstandingAt (creditState s base amount) base=outstandingAt s base := by
  unfold outstandingAt creditState
  rw [slotAfter,ite_eq_right (slotsDistinct base 2 1 (by decide) (by decide) (by decide))]

theorem durationAfterCredit (s : State) (base amount : Nat) :
    durationAt (creditState s base amount) base=durationAt s base := by
  unfold durationAt creditState
  rw [slotAfter,ite_eq_right (slotsDistinct base 2 0 (by decide) (by decide) (by decide))]

structure Ready (s : State) (base tm : Nat) : Prop where
  preview : MainPreview.Ready s base tm
  funded : payout s base tm≤outstandingAt s base

theorem payoutWord (h : Ready s base tm) : payout s base tm<R :=
  lt_of_le_of_lt (le_trans (Nat.div_le_self _ _) (Nat.sub_le _ _)) h.preview.fits

theorem creditFits (h : Ready s base tm) : cursorAt s base+payout s base tm*durationAt s base<R := by
  have product := Nat.div_mul_le_self (value s base tm-cursorAt s base) (durationAt s base)
  have sum : cursorAt s base+payout s base tm*durationAt s base≤value s base tm := by
    change cursorAt s base+((value s base tm-cursorAt s base)/durationAt s base)*durationAt s base≤_
    exact (Nat.add_le_add_left product _).trans_eq (Nat.add_sub_of_le h.preview.cursor)
  exact lt_of_le_of_lt sum h.preview.fits

end Inv08.MainRelease
