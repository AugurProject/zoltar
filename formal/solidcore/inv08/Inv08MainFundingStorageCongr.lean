import Inv08MainFundingMetadata
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview

theorem priorStorage (before after : State) (same : after.storage=before.storage) (base id : Nat) :
    priorRecord after base id=priorRecord before base id := by
  simp only [priorRecord,endAt,recordRate,recordWeight,MainPublicRelease.slotsStorage before after same]

theorem outstandingStorage (before after : State) (same : after.storage=before.storage) (base amount : Nat) :
    (outstandingState after base amount).storage=(outstandingState before base amount).storage := by
  simp only [outstandingState,State.storeSlot,MainRelease.outstandingAt,State.loadSlot]
  rw [same]

theorem endTimeStorage (before after : State) (same : after.storage=before.storage) (kind : Nat) :
    endTime after kind=endTime before kind := by
  have view := MainPublicRelease.viewStorage before after same (base kind)
  unfold endTime
  rw [view.through,view.duration]

theorem countStorage (before after : State) (same : after.storage=before.storage) (base tm : Nat) (previous : Record) :
    (afterCount after base tm previous).storage=(afterCount before base tm previous).storage := by
  unfold afterCount
  split
  · exact same
  · simp only [countState,State.storeSlot,latestAt,State.loadSlot]
    rw [same]

theorem countedStorage (before after : State) (same : after.storage=before.storage) (kind amount : Nat) (previous : Record) :
    (countedState after kind amount previous).storage=(countedState before kind amount previous).storage := by
  unfold countedState
  rw [endTimeStorage before after same]
  exact countStorage _ _ (outstandingStorage before after same (base kind) amount) _ _ _

theorem installStorage (before after : State) (same : after.storage=before.storage) (slot : Nat) (record : Record) :
    (install after slot record).storage=(install before slot record).storage := by
  simp only [install,storeMember,State.storeSlot,State.loadSlot]
  rw [same]

theorem writtenStorage (before after : State) (same : after.storage=before.storage) (kind amount : Nat) (previous : Record) :
    (writtenState after kind amount previous).storage=(writtenState before kind amount previous).storage := by
  have counted := countedStorage before after same kind amount previous
  have view := MainPublicRelease.viewStorage (countedState before kind amount previous) _ counted (base kind)
  unfold writtenState
  rw [view.latest,endTimeStorage before after same]
  exact installStorage _ _ counted _ _

theorem readyStorage (before after : State) (same : after.storage=before.storage) (kind amount : Nat) (previous : Record)
    (h : Ready before kind amount previous) : Ready after kind amount previous := by
  have view := MainPublicRelease.viewStorage before after same (base kind)
  have funded := outstandingStorage before after same (base kind) amount
  have fundedView := MainPublicRelease.viewStorage (outstandingState before (base kind) amount) _ funded (base kind)
  have time := endTimeStorage before after same kind
  have written := writtenStorage before after same kind amount previous
  have writtenView := MainPublicRelease.viewStorage (writtenState before kind amount previous) _ written (base kind)
  refine ⟨?_,h.nonzero,?_,?_,?_,h.rateFit,?_,?_⟩
  · rw [time];exact h.endFit
  · rw [view.outstanding];exact h.cap
  · rw [fundedView.latest,priorStorage _ _ funded];exact h.seen
  · rw [time,fundedView.latest];exact h.nextFit
  · rw [time];exact h.weightFit
  · rw [writtenView.cursor,writtenView.through];exact h.cursorFit

end Inv08.MainFunding
