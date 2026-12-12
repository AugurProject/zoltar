import Inv08MainSeparation
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

theorem Fields.ofView (h : Fields before base p) (view : MainPublicRelease.SameView before after base) :
    Fields after base p := by
  refine ⟨view.duration.trans h.duration,view.latest.trans h.latest,view.settled.trans h.settled,
    view.cursor.trans h.cursor,view.outstanding.trans h.outstanding,?_,?_,?_⟩
  · intro id hi
    have bound : id≤latestAt before base := by rw [h.latest];exact hi
    exact (view.ends id bound).trans (h.ends id hi)
  · intro id hi
    have bound : id≤latestAt before base := by rw [h.latest];exact hi
    exact (view.rates id bound).trans (h.rates id hi)
  · intro id hi
    have bound : id≤latestAt before base := by rw [h.latest];exact hi
    exact (view.weights id bound).trans (h.weights id hi)

def RecordsApart (base changed last : Nat) :=
  ∀ id,id≤last → ∀ field,field<3 → ∀ offset,offset<3 →
    Shared.norm (memberSlot (recordSlot base id) field)≠Shared.norm (memberSlot changed offset)

theorem Rep.releaseFields (h : Rep state base p) (trace : Current.Reachable p history paid)
    (forward : p.through≤tm) (fit : tm<2^48) (apart : RecordsApart base base p.last) :
    Fields (MainRelease.releaseState state base (MainPreview.payout state base tm) (q state base tm)) base (Current.release p tm) := by
  have math := Current.reachable_represents trace
  have ready := h.releaseReady trace forward fit
  have scalar := MainRelease.accounting state base tm ready
  have same (id : Nat) (hi : id≤p.last) (field : Nat) (small : field<3) :
      (MainRelease.releaseState state base (MainPreview.payout state base tm) (q state base tm)).loadSlot
        (memberSlot (recordSlot base id) field)=state.loadSlot (memberSlot (recordSlot base id) field) := by
    apply MainPublicRelease.releaseOutside
    · exact Ne.symm (apart id hi field small 2 (by decide))
    · exact Ne.symm (apart id hi field small 1 (by decide))
    · exact Ne.symm (apart id hi field small 0 (by decide))
  refine ⟨?_,?_,?_,?_,?_,?_,?_,?_⟩
  · rw [scalar.2.2.1,h.duration];rfl
  · rw [scalar.2.2.2.1,h.latest];rfl
  · rw [scalar.2.2.2.2]
    exact h.selected math forward
  · rw [scalar.1,h.cursor,h.payout math forward,h.duration];rfl
  · rw [scalar.2.1,h.outstanding,h.payout math forward];rfl
  · intro id hi
    change wordBitRange 0 48 (_)=Current.ends p id
    rw [same id hi 0 (by decide)]
    exact h.ends id hi
  · intro id hi
    change wordBitRange 0 256 (_)= (p.records id).rate
    rw [same id hi 1 (by decide)]
    exact h.rates id hi
  · intro id hi
    change wordBitRange 0 256 (_)= (p.records id).weight
    rw [same id hi 2 (by decide)]
    exact h.weights id hi

theorem Fields.releaseOther (h : Fields state base p) (different : base=1 ∧ changed=5 ∨ base=5 ∧ changed=1)
    (apart : RecordsApart base changed p.last) (amount id : Nat) :
    Fields (MainRelease.releaseState state changed amount id) base p := by
  have fixed (offset : Nat) (bound : offset<3) :
      (MainRelease.releaseState state changed amount id).loadSlot (memberSlot base offset)=
        state.loadSlot (memberSlot base offset) := by
    apply MainPublicRelease.releaseOutside
    all_goals
      rcases different with ⟨rfl,rfl⟩|⟨rfl,rfl⟩ <;>
        have cases : offset=0 ∨ offset=1 ∨ offset=2 := by omega
      all_goals rcases cases with rfl|rfl|rfl <;> decide
  have records (i : Nat) (bound : i≤p.last) (field : Nat) (small : field<3) :
      (MainRelease.releaseState state changed amount id).loadSlot (memberSlot (recordSlot base i) field)=
        state.loadSlot (memberSlot (recordSlot base i) field) := by
    apply MainPublicRelease.releaseOutside
    · exact Ne.symm (apart i bound field small 2 (by decide))
    · exact Ne.symm (apart i bound field small 1 (by decide))
    · exact Ne.symm (apart i bound field small 0 (by decide))
  refine ⟨?_,?_,?_,?_,?_,?_,?_,?_⟩
  · unfold durationAt;rw [fixed 0 (by decide)];exact h.duration
  · unfold latestAt;rw [fixed 0 (by decide)];exact h.latest
  · unfold settledAt;rw [fixed 0 (by decide)];exact h.settled
  · unfold cursorAt;rw [fixed 2 (by decide)];exact h.cursor
  · unfold MainRelease.outstandingAt;rw [fixed 1 (by decide)];exact h.outstanding
  · intro i bound;unfold endAt;rw [records i bound 0 (by decide)];exact h.ends i bound
  · intro i bound;unfold recordRate;rw [records i bound 1 (by decide)];exact h.rates i bound
  · intro i bound;unfold recordWeight;rw [records i bound 2 (by decide)];exact h.weights i bound

end Inv08.MainHistory
