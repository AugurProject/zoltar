import Inv08MainReleaseRepresentation
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

theorem Separated.apart (sep : Separated p) (kind : Nat) (valid : kind<2) (changed : Nat)
    (validChanged : changed=1 ∨ changed=5) :
    RecordsApart (MainFunding.base kind) changed (lastOf p kind) := by
  intro id bound field small offset off
  have changedBound : Shared.norm (memberSlot changed offset)<9 := by
    rcases validChanged with rfl|rfl <;>
      have cases : offset=0 ∨ offset=1 ∨ offset=2 := by omega
    all_goals rcases cases with rfl|rfl|rfl <;> decide
  have result := sep.scalar kind valid id bound field small
    (Shared.norm (memberSlot changed offset)) changedBound
  simpa only [address,Shared.norm,Nat.mod_mod] using result

theorem PairRep.purchaseAfterResolution (h : PairRep state p) (sep : Separated p) (tm : Nat) :
    Rep (MainPublicRelease.afterResolution state tm) 1 p.purchase := by
  have view := MainPublicRelease.purchaseView state tm (sep.purchaseApart h)
  exact ⟨h.purchase.toFields.ofView view,view.through.trans h.purchase.through⟩

theorem PairRep.releaseFields (h : PairRep state p) (sep : Separated p)
    (trace : Current.PairReachable p hp pp hr pr) (forward : p.through≤tm) (fit : tm<2^48) :
    Fields (MainPublicRelease.afterPurchase state tm) 1 (Current.release p.purchase tm) ∧
    Fields (MainPublicRelease.afterPurchase state tm) 5 (Current.release p.resolution tm) := by
  obtain ⟨purchase,resolution,clock⟩ := Current.pair_components trace
  have rf : p.resolution.through≤tm := by rw [clock];exact forward
  have purchaseRep := h.purchaseAfterResolution sep tm
  have purchaseFields := purchaseRep.releaseFields purchase forward fit
    (sep.apart 0 (by decide) 1 (Or.inl rfl))
  have resolutionFields := h.resolution.releaseFields resolution rf fit
    (sep.apart 1 (by decide) 5 (Or.inr rfl))
  refine ⟨purchaseFields,?_⟩
  exact resolutionFields.releaseOther (Or.inr ⟨rfl,rfl⟩)
    (sep.apart 1 (by decide) 1 (Or.inl rfl)) _ _

theorem Fields.clock (h : Fields state base p) (baseValid : base=1 ∨ base=5)
    (apart : ∀ id,id≤p.last → ∀ field,field<3 →
      Shared.norm (memberSlot (recordSlot base id) field)≠Shared.norm 0) (tm : Nat) :
    Fields (state.storeFieldWord throughField tm) base p := by
  have fixed (offset : Nat) (bound : offset<3) :
      (state.storeFieldWord throughField tm).loadSlot (memberSlot base offset)=
        state.loadSlot (memberSlot base offset) := by
    apply MainInitialize.clockOutside
    rcases baseValid with rfl|rfl <;>
      have cases : offset=0 ∨ offset=1 ∨ offset=2 := by omega
    all_goals rcases cases with rfl|rfl|rfl <;> decide
  have records (id : Nat) (bound : id≤p.last) (field : Nat) (small : field<3) :
      (state.storeFieldWord throughField tm).loadSlot (memberSlot (recordSlot base id) field)=
        state.loadSlot (memberSlot (recordSlot base id) field) :=
    MainInitialize.clockOutside state tm _ (Ne.symm (apart id bound field small))
  refine ⟨?_,?_,?_,?_,?_,?_,?_,?_⟩
  · unfold durationAt;rw [fixed 0 (by decide)];exact h.duration
  · unfold latestAt;rw [fixed 0 (by decide)];exact h.latest
  · unfold settledAt;rw [fixed 0 (by decide)];exact h.settled
  · unfold cursorAt;rw [fixed 2 (by decide)];exact h.cursor
  · unfold MainRelease.outstandingAt;rw [fixed 1 (by decide)];exact h.outstanding
  · intro i bound;unfold endAt;rw [records i bound 0 (by decide)];exact h.ends i bound
  · intro i bound;unfold recordRate;rw [records i bound 1 (by decide)];exact h.rates i bound
  · intro i bound;unfold recordWeight;rw [records i bound 2 (by decide)];exact h.weights i bound

theorem clockThrough (state : State) (tm : Nat) (fit : tm<2^48) :
    throughAt (state.storeFieldWord throughField tm)=tm := by
  change durationAt (MainInitialize.durationState state 0 tm) 0=tm
  exact (MainInitialize.durationHeader state 0 tm fit).1

theorem PairRep.release (h : PairRep state p) (sep : Separated p)
    (trace : Current.PairReachable p hp pp hr pr) (forward : p.through≤tm) (fit : tm<2^48) :
    PairRep (MainPublicRelease.finalState state tm) (Current.Pair.release p tm) := by
  obtain ⟨purchase,resolution⟩ := h.releaseFields sep trace forward fit
  have pf : Fields (MainPublicRelease.finalState state tm) 1 (Current.release p.purchase tm) :=
    purchase.clock (Or.inl rfl)
      (fun id bound field small => sep.scalar 0 (by decide) id bound field small 0 (by decide)) tm
  have rf : Fields (MainPublicRelease.finalState state tm) 5 (Current.release p.resolution tm) :=
    resolution.clock (Or.inr rfl)
      (fun id bound field small => sep.scalar 1 (by decide) id bound field small 0 (by decide)) tm
  have clock := clockThrough (MainPublicRelease.afterPurchase state tm) tm fit
  exact ⟨⟨pf,clock⟩,⟨rf,clock⟩⟩

end Inv08.MainHistory
