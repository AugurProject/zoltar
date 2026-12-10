import Inv08MainPublicReleaseStorage
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPublicRelease
open MainExpiry MainPreview

/-- The finite physical observations needed by one ready schedule.
    No injectivity of mapping-slot hashes is assumed. -/
structure SameView (before after : State) (base : Nat) : Prop where
  through : throughAt after=throughAt before
  duration : durationAt after base=durationAt before base
  latest : latestAt after base=latestAt before base
  settled : settledAt after base=settledAt before base
  cursor : cursorAt after base=cursorAt before base
  outstanding : MainRelease.outstandingAt after base=MainRelease.outstandingAt before base
  ends : ∀ id, id≤latestAt before base → endAt after base id=endAt before base id
  rates : ∀ id, id≤latestAt before base → recordRate after base id=recordRate before base id
  weights : ∀ id, id≤latestAt before base → recordWeight after base id=recordWeight before base id

theorem SameView.searchBounds (view : SameView before after base) (tm : Nat)
    (h : MainPreview.Ready before base tm) :
    settledAt after base≤q after base tm ∧ q after base tm≤latestAt after base ∧
      ∀ id,0<id → id≤latestAt after base → (endAt after base id≤tm ↔ id≤q after base tm) := by
  have ordered : settledAt after base≤latestAt after base := by rw [view.settled,view.latest];exact h.ordered
  have paid : settledAt after base=0 ∨ endAt after base (settledAt after base)≤tm := by
    rw [view.settled]
    rcases h.paid with zero|paid
    · exact Or.inl zero
    · right;rw [view.ends _ h.ordered];exact paid
  have sorted : ∀ i j,0<i → i≤j → j≤latestAt after base → endAt after base i≤endAt after base j := by
    intro i j positive le bound
    rw [view.latest] at bound
    rw [view.ends i (le_trans le bound),view.ends j bound]
    exact h.sorted i j positive le bound
  exact Expiry.selectedBoundary _ _ _ _ ordered paid (fieldFits _ _).1 sorted

theorem SameView.selected (view : SameView before after base) (tm : Nat)
    (h : MainPreview.Ready before base tm) : q after base tm=q before base tm := by
  have old := Expiry.selectedBoundary _ _ _ _ h.ordered h.paid (fieldFits before base).1 h.sorted
  have next := view.searchBounds tm h
  have bound : q after base tm≤latestAt before base := by simpa only [view.latest] using next.2.1
  apply Nat.le_antisymm
  · by_cases zero : q after base tm=0
    · rw [zero];exact Nat.zero_le _
    · have positive : 0<q after base tm := by omega
      have reached := (next.2.2 _ positive next.2.1).mpr (Nat.le_refl _)
      rw [view.ends _ bound] at reached
      exact (old.2.2 _ positive bound).mp reached
  · by_cases zero : q before base tm=0
    · rw [zero];exact Nat.zero_le _
    · have positive : 0<q before base tm := by omega
      have reached := (old.2.2 _ positive old.2.1).mpr (Nat.le_refl _)
      have bound' : q before base tm≤latestAt after base := by rw [view.latest];exact old.2.1
      apply (next.2.2 _ positive bound').mp
      rw [view.ends (q before base tm) old.2.1]
      exact reached

theorem SameView.integral (view : SameView before after base) (tm : Nat)
    (h : MainPreview.Ready before base tm) : MainPreview.value after base tm=MainPreview.value before base tm := by
  have old := Expiry.selectedBoundary _ _ _ _ h.ordered h.paid (fieldFits before base).1 h.sorted
  unfold MainPreview.value MainIntegral.numerator
  rw [view.selected tm h,view.latest,view.rates (latestAt before base) (Nat.le_refl _),view.rates (q before base tm) old.2.1,view.weights (q before base tm) old.2.1]

theorem SameView.payout (view : SameView before after base) (tm : Nat)
    (h : MainPreview.Ready before base tm) : MainPreview.payout after base tm=MainPreview.payout before base tm := by
  unfold MainPreview.payout
  rw [view.integral tm h,view.cursor,view.duration]

theorem SameView.previewReady (view : SameView before after base) (tm : Nat)
    (h : MainPreview.Ready before base tm) : MainPreview.Ready after base tm := by
  have old := Expiry.selectedBoundary _ _ _ _ h.ordered h.paid (fieldFits before base).1 h.sorted
  refine ⟨h.time,?_,?_,?_,?_,?_,?_,?_,?_⟩
  · rw [view.through];exact h.forward
  · rw [view.settled,view.latest];exact h.ordered
  · rw [view.settled]
    rcases h.paid with zero|paid
    · exact Or.inl zero
    · right;rw [view.ends _ h.ordered];exact paid
  · intro i j positive le bound
    rw [view.latest] at bound
    rw [view.ends i (le_trans le bound),view.ends j bound]
    exact h.sorted i j positive le bound
  · rw [view.selected tm h,view.latest,view.rates (q before base tm) old.2.1,view.rates (latestAt before base) (Nat.le_refl _)]
    exact h.rateOrder
  · rw [view.integral tm h];exact h.fits
  · rw [view.cursor,view.integral tm h];exact h.cursor
  · rw [view.duration];exact h.duration

theorem SameView.releaseReady (view : SameView before after base) (tm : Nat)
    (h : MainRelease.Ready before base tm) : MainRelease.Ready after base tm := by
  refine ⟨view.previewReady tm h.preview,?_⟩
  rw [view.payout tm h.preview,view.outstanding]
  exact h.funded

/-- The current two-schedule execution premises follow from pre-call readiness
    and preservation of the purchase schedule's finite observation footprint. -/
theorem prepare (before : State) (tm : Nat)
    (resolution : MainRelease.Ready before 5 tm) (purchase : MainRelease.Ready before 1 tm)
    (view : SameView before (afterResolution before tm) 1)
    (sum : MainPreview.payout before 1 tm+MainPreview.payout before 5 tm<R) :
    ExecutionReady before tm := by
  refine ⟨resolution,view.releaseReady tm purchase,?_⟩
  unfold value
  rw [view.payout tm purchase.preview]
  exact sum

end Inv08.MainPublicRelease
