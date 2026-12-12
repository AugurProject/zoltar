import Inv08MainPublicReleaseTransport
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPublicRelease
open MainExpiry MainPreview MainRelease

theorem slotsStorage (before after : State) (same : after.storage=before.storage) (slot : Nat) :
    after.loadSlot slot=before.loadSlot slot := by
  unfold State.loadSlot
  rw [same]

theorem viewStorage (before after : State) (same : after.storage=before.storage) (base : Nat) :
    SameView before after base := by
  refine ⟨?_,?_,?_,?_,?_,?_,?_,?_,?_⟩
  · change wordBitRange 0 48 (after.loadSlot 0)=wordBitRange 0 48 (before.loadSlot 0)
    rw [slotsStorage before after same]
  · unfold durationAt;rw [slotsStorage before after same]
  · unfold latestAt;rw [slotsStorage before after same]
  · unfold settledAt;rw [slotsStorage before after same]
  · unfold cursorAt;rw [slotsStorage before after same]
  · unfold outstandingAt;rw [slotsStorage before after same]
  · intro id _;unfold endAt;rw [slotsStorage before after same]
  · intro id _;unfold recordRate;rw [slotsStorage before after same]
  · intro id _;unfold recordWeight;rw [slotsStorage before after same]

theorem qStorage (before after : State) (same : after.storage=before.storage) (base tm : Nat) :
    q after base tm=q before base tm := by
  have ends : endAt after base=endAt before base := by
    funext id;unfold endAt;rw [slotsStorage before after same]
  have view := viewStorage before after same base
  unfold q MainExpiry.fromState
  rw [ends,view.settled,view.latest]

theorem payoutStorage (before after : State) (same : after.storage=before.storage) (base tm : Nat) :
    payout after base tm=payout before base tm := by
  have rate (id : Nat) : recordRate after base id=recordRate before base id := by
    unfold recordRate;rw [slotsStorage before after same]
  have weight (id : Nat) : recordWeight after base id=recordWeight before base id := by
    unfold recordWeight;rw [slotsStorage before after same]
  have view := viewStorage before after same base
  unfold payout MainPreview.value MainIntegral.numerator
  rw [qStorage before after same,view.latest,rate,rate,weight,view.cursor,view.duration]

theorem releaseStorage (before after : State) (same : after.storage=before.storage) (base amount id : Nat) :
    (releaseState after base amount id).storage=(releaseState before base amount id).storage := by
  simp only [releaseState,settledState,debitState,creditState,State.storeSlot,
    cursorAt,durationAt,outstandingAt,State.loadSlot]
  rw [same]

theorem afterResolutionStorage (before after : State) (same : after.storage=before.storage) (tm : Nat) :
    (afterResolution after tm).storage=(afterResolution before tm).storage := by
  unfold afterResolution
  rw [payoutStorage before after same 5 tm,qStorage before after same 5 tm]
  exact releaseStorage before after same 5 _ _

end Inv08.MainPublicRelease
