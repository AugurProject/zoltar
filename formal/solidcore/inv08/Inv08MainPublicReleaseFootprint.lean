import Inv08MainPublicReleaseTransport
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPublicRelease
open MainExpiry MainPreview MainRelease

/-- Separation only for the funded purchase records observed by a ready call,
    including record zero; this does not assert global mapping-hash injectivity. -/
def PurchaseRecordsApart (before : State) :=
  ∀ id, id≤latestAt before 1 → ∀ offset,offset<3 → ∀ changed,changed<3 →
    Shared.norm (memberSlot (recordSlot 1 id) offset)≠Shared.norm (memberSlot 5 changed)

theorem purchaseView (before : State) (tm : Nat) (apart : PurchaseRecordsApart before) :
    SameView before (afterResolution before tm) 1 := by
  have fixed (offset : Nat) (bound : offset<3) :
      (afterResolution before tm).loadSlot (memberSlot 1 offset)=before.loadSlot (memberSlot 1 offset) := by
    rw [afterResolution,releaseOutside]
    all_goals
      have cases : offset=0 ∨ offset=1 ∨ offset=2 := by omega
      rcases cases with rfl|rfl|rfl <;> decide
  have records (id : Nat) (bound : id≤latestAt before 1) (offset : Nat) (small : offset<3) :
      (afterResolution before tm).loadSlot (memberSlot (recordSlot 1 id) offset)=
        before.loadSlot (memberSlot (recordSlot 1 id) offset) := by
    apply releaseOutside
    · exact Ne.symm (apart id bound offset small 2 (by decide))
    · exact Ne.symm (apart id bound offset small 1 (by decide))
    · exact Ne.symm (apart id bound offset small 0 (by decide))
  refine ⟨throughAfterResolution before tm,?_,?_,?_,?_,?_,?_,?_,?_⟩
  · unfold durationAt;rw [fixed 0 (by decide)]
  · unfold latestAt;rw [fixed 0 (by decide)]
  · unfold settledAt;rw [fixed 0 (by decide)]
  · unfold cursorAt;rw [fixed 2 (by decide)]
  · unfold outstandingAt;rw [fixed 1 (by decide)]
  · intro id bound;unfold endAt;rw [records id bound 0 (by decide)]
  · intro id bound;unfold recordRate;rw [records id bound 1 (by decide)]
  · intro id bound;unfold recordWeight;rw [records id bound 2 (by decide)]

end Inv08.MainPublicRelease
