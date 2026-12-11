import Inv08MainFundingReadback
import Inv08MainFundingBounds
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

theorem countOutside (state : State) (base id slot : Nat)
    (apart : Shared.norm (memberSlot base 0)≠Shared.norm slot) :
    (MainFunding.countState state base id).loadSlot slot=state.loadSlot slot := by
  unfold MainFunding.countState
  rw [slotAfter,ite_eq_right apart]

theorem cursorOutside (state : State) (base amount slot : Nat)
    (apart : Shared.norm (memberSlot base 2)≠Shared.norm slot) :
    (MainFunding.cursorState state base amount).loadSlot slot=state.loadSlot slot := by
  unfold MainFunding.cursorState
  rw [slotAfter,ite_eq_right apart]

theorem afterCountOutside (state : State) (base tm : Nat) (previous : MainFunding.Record) (slot : Nat)
    (apart : Shared.norm (memberSlot base 0)≠Shared.norm slot) :
    (MainFunding.afterCount state base tm previous).loadSlot slot=state.loadSlot slot := by
  unfold MainFunding.afterCount
  split
  · rfl
  · exact countOutside state base _ slot apart

def nextCounter (state : State) (base tm : Nat) (previous : MainFunding.Record) :=
  if previous.ending=tm then latestAt state base else latestAt state base+1

theorem afterCountHeader (state : State) (base tm : Nat) (previous : MainFunding.Record)
    (fit : previous.ending≠tm → latestAt state base+1<2^48) :
    durationAt (MainFunding.afterCount state base tm previous) base=durationAt state base ∧
    latestAt (MainFunding.afterCount state base tm previous) base=nextCounter state base tm previous ∧
    settledAt (MainFunding.afterCount state base tm previous) base=settledAt state base := by
  unfold MainFunding.afterCount nextCounter
  split
  · exact ⟨rfl,rfl,rfl⟩
  · exact MainFunding.countFields state base _ (fit (by assumption))

theorem afterCountCursor (state : State) (base tm : Nat) (previous : MainFunding.Record) :
    cursorAt (MainFunding.afterCount state base tm previous) base=cursorAt state base := by
  unfold cursorAt
  rw [afterCountOutside state base tm previous _
    (MainRelease.slotsDistinct base 0 2 (by decide) (by decide) (by decide))]

theorem afterCountOutstanding (state : State) (base tm : Nat) (previous : MainFunding.Record) :
    MainRelease.outstandingAt (MainFunding.afterCount state base tm previous) base=
      MainRelease.outstandingAt state base := by
  unfold MainRelease.outstandingAt
  rw [afterCountOutside state base tm previous _
    (MainRelease.slotsDistinct base 0 1 (by decide) (by decide) (by decide))]

theorem cursorReadback (state : State) (base amount : Nat)
    (fit : cursorAt state base+amount*throughAt state<R) :
    cursorAt (MainFunding.cursorState state base amount) base=cursorAt state base+amount*throughAt state := by
  unfold cursorAt MainFunding.cursorState
  rw [slotAfter,ite_eq_left rfl]
  rw [show Shared.norm (cursorAt state base+amount*throughAt state)=cursorAt state base+amount*throughAt state
    from Nat.mod_eq_of_lt fit]
  exact MainRelease.fullRead _ fit

end Inv08.MainHistory
