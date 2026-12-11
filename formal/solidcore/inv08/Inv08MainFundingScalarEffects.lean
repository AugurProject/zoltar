import Inv08MainFundingCompounds
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview

def base (kind : Nat) := memberSlot 1 (kind*4)

theorem outstandingOutside (state : State) (base amount slot : Nat)
    (apart : Shared.norm (memberSlot base 1)≠Shared.norm slot) :
    (outstandingState state base amount).loadSlot slot=state.loadSlot slot := by
  unfold outstandingState
  rw [slotAfter,ite_eq_right apart]

theorem headerAfterOutstanding (state : State) (base amount : Nat) :
    (outstandingState state base amount).loadSlot (memberSlot base 0)=state.loadSlot (memberSlot base 0) :=
  outstandingOutside state base amount _ (MainRelease.slotsDistinct base 1 0 (by decide) (by decide) (by decide))

theorem durationAfterOutstanding (state : State) (base amount : Nat) :
    durationAt (outstandingState state base amount) base=durationAt state base :=
  congrArg (wordBitRange 0 48) (headerAfterOutstanding state base amount)

theorem latestAfterOutstanding (state : State) (base amount : Nat) :
    latestAt (outstandingState state base amount) base=latestAt state base :=
  congrArg (wordBitRange 48 48) (headerAfterOutstanding state base amount)

theorem throughAfterOutstanding (state : State) (kind amount : Nat) (inside : kind<2) :
    throughAt (outstandingState state (base kind) amount)=throughAt state := by
  have cases : kind=0 ∨ kind=1 := by omega
  have apart : Shared.norm (memberSlot (base kind) 1)≠Shared.norm 0 := by
    rcases cases with rfl|rfl <;> decide
  exact congrArg (wordBitRange 0 48) (outstandingOutside state (base kind) amount 0 apart)

theorem outstandingAfterOutstanding (state : State) (base amount : Nat)
    (fit : MainRelease.outstandingAt state base+amount<R) :
    MainRelease.outstandingAt (outstandingState state base amount) base=
      MainRelease.outstandingAt state base+amount := by
  unfold MainRelease.outstandingAt outstandingState
  rw [slotAfter,ite_eq_left rfl]
  rw [show Shared.norm (MainRelease.outstandingAt state base+amount)=MainRelease.outstandingAt state base+amount
    from Nat.mod_eq_of_lt fit]
  exact MainRelease.fullRead _ fit

theorem Snapshot.withState (h : Snapshot r e) (state : State) : Snapshot {r with state:=state} e := by
  obtain ⟨id,found,load⟩ := h.pointer
  exact ⟨id,found,load⟩

end Inv08.MainFunding
