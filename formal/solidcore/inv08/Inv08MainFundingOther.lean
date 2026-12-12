import Inv08MainFundingRepresentation
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

theorem fundingOutside (state : State) (kind amount : Nat) (previous : MainFunding.Record) (id query : Nat)
    (target : latestAt (MainFunding.countedState state kind amount previous) (MainFunding.base kind)=id)
    (scalars : ∀ offset,offset<3 → Shared.norm (memberSlot (MainFunding.base kind) offset)≠Shared.norm query)
    (record : ∀ field,field<3 → Shared.norm (memberSlot (recordSlot (MainFunding.base kind) id) field)≠Shared.norm query) :
    (MainFunding.finalState state kind amount previous).loadSlot query=state.loadSlot query := by
  unfold MainFunding.finalState
  rw [cursorOutside _ _ amount query (scalars 2 (by decide))]
  unfold MainFunding.writtenState
  rw [target,installOutside _ _ _ query record]
  unfold MainFunding.countedState
  rw [afterCountOutside _ _ _ _ query (scalars 0 (by decide)),
    MainFunding.outstandingOutside _ _ amount query (scalars 1 (by decide))]

def CrossRecordApart (base id other last : Nat) := ∀ j,j≤last → ∀ field,field<3 → ∀ offset,offset<3 →
  Shared.norm (memberSlot (recordSlot base id) offset)≠Shared.norm (memberSlot (recordSlot other j) field)

theorem otherView (state : State) (kind other amount id last : Nat) (previous : MainFunding.Record)
    (valid : kind<2) (otherValid : other<2) (different : kind≠other)
    (target : latestAt (MainFunding.countedState state kind amount previous) (MainFunding.base kind)=id)
    (latest : latestAt state (MainFunding.base other)=last)
    (apart : ScalarApart (MainFunding.base kind) id)
    (otherApart : ScalarApart (MainFunding.base other) last)
    (records : CrossRecordApart (MainFunding.base kind) id (MainFunding.base other) last) :
    MainPublicRelease.SameView state (MainFunding.finalState state kind amount previous) (MainFunding.base other) := by
  have kinds : kind=0 ∧ other=1 ∨ kind=1 ∧ other=0 := by omega
  have fixed (offset : Nat) (small : offset<3) :
      (MainFunding.finalState state kind amount previous).loadSlot (memberSlot (MainFunding.base other) offset)=
        state.loadSlot (memberSlot (MainFunding.base other) offset) := by
    apply fundingOutside state kind amount previous id _ target
    · intro change bound
      have offsets : offset=0 ∨ offset=1 ∨ offset=2 := by omega
      have changes : change=0 ∨ change=1 ∨ change=2 := by omega
      rcases kinds with ⟨rfl,rfl⟩|⟨rfl,rfl⟩ <;>
        rcases offsets with rfl|rfl|rfl <;> rcases changes with rfl|rfl|rfl <;> decide
    · intro field smallField
      exact apart id le_rfl field smallField _ (scalarBound other offset otherValid small)
  have clock : (MainFunding.finalState state kind amount previous).loadSlot 0=state.loadSlot 0 := by
    apply fundingOutside state kind amount previous id 0 target
    · intro offset small
      have offsets : offset=0 ∨ offset=1 ∨ offset=2 := by omega
      rcases kinds with ⟨rfl,rfl⟩|⟨rfl,rfl⟩ <;> rcases offsets with rfl|rfl|rfl <;> decide
    · intro field small
      exact apart id le_rfl field small 0 (by decide)
  have unchanged (j : Nat) (bound : j≤latestAt state (MainFunding.base other)) (field : Nat) (small : field<3) :
      (MainFunding.finalState state kind amount previous).loadSlot (memberSlot (recordSlot (MainFunding.base other) j) field)=
        state.loadSlot (memberSlot (recordSlot (MainFunding.base other) j) field) := by
    rw [latest] at bound
    apply fundingOutside state kind amount previous id _ target
    · intro offset off
      exact Ne.symm (otherApart j bound field small _ (scalarBound kind offset valid off))
    · intro offset off
      exact records j bound field small offset off
  refine ⟨throughSlot _ _ clock,?_,?_,?_,?_,?_,?_,?_,?_⟩
  · unfold durationAt;rw [fixed 0 (by decide)]
  · unfold latestAt;rw [fixed 0 (by decide)]
  · unfold settledAt;rw [fixed 0 (by decide)]
  · unfold cursorAt;rw [fixed 2 (by decide)]
  · unfold MainRelease.outstandingAt;rw [fixed 1 (by decide)]
  · intro j bound;unfold endAt;rw [unchanged j bound 0 (by decide)]
  · intro j bound;unfold recordRate;rw [unchanged j bound 1 (by decide)]
  · intro j bound;unfold recordWeight;rw [unchanged j bound 2 (by decide)]

end Inv08.MainHistory
