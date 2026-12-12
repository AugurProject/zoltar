import Inv08MainFundingProved
import Inv08Current
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

/-- Finite readback for one current physical schedule; no assertion about unfunded IDs. -/
structure Fields (state : Source.State) (base : Nat) (p : Current.State) : Prop where
  duration : durationAt state base=p.duration
  latest : latestAt state base=p.last
  settled : settledAt state base=p.settled
  cursor : cursorAt state base=p.cursor
  outstanding : MainRelease.outstandingAt state base=p.outstanding
  ends : ∀ i,i≤p.last → endAt state base i=Current.ends p i
  rates : ∀ i,i≤p.last → recordRate state base i=(p.records i).rate
  weights : ∀ i,i≤p.last → recordWeight state base i=(p.records i).weight

structure Rep (state : Source.State) (base : Nat) (p : Current.State) extends Fields state base p where
  through : throughAt state=p.through

theorem Rep.searchFacts (h : Rep state base p) (math : Current.Represents p history paid)
    (forward : p.through≤tm) :
    settledAt state base≤latestAt state base ∧
    (settledAt state base=0 ∨ endAt state base (settledAt state base)≤tm) ∧
    (∀ i j,0<i → i≤j → j≤latestAt state base → endAt state base i≤endAt state base j) := by
  refine ⟨?_,?_,?_⟩
  · rw [h.settled,h.latest];exact math.settledBound
  · rw [h.settled]
    rcases math.settledEnd with zero|before
    · exact Or.inl zero
    · right;rw [h.ends _ math.settledBound];exact before.trans forward
  · intro i j positive le hi
    rw [h.latest] at hi
    rw [h.ends i (le_trans le hi),h.ends j hi]
    exact math.sorted i j positive le hi

theorem Rep.selected (h : Rep state base p) (math : Current.Represents p history paid)
    (forward : p.through≤tm) : MainExpiry.fromState state base tm=Current.expiryId p tm := by
  let source := MainExpiry.fromState state base tm
  let pureId := Current.expiryId p tm
  obtain ⟨ordered,paidBefore,sorted⟩ := h.searchFacts math forward
  have actual := Expiry.selectedBoundary (endAt state base) tm (settledAt state base) (latestAt state base)
    ordered paidBefore (MainExpiry.fieldFits state base).1 sorted
  change settledAt state base≤source ∧ source≤latestAt state base ∧
    (∀ i,0<i → i≤latestAt state base → (endAt state base i≤tm ↔ i≤source)) at actual
  have intended := Current.expiryBoundary math forward
  change p.settled≤pureId ∧ pureId≤p.last ∧
    (∀ i,0<i → i≤p.last → (Current.ends p i≤tm ↔ i≤pureId)) at intended
  have sourceHigh := actual.2.1
  rw [h.latest] at sourceHigh
  apply Nat.le_antisymm
  · by_cases zero : source=0
    · omega
    · have positive : 0<source := Nat.pos_of_ne_zero zero
      have reached := (actual.2.2 source positive actual.2.1).mpr le_rfl
      rw [h.ends source sourceHigh] at reached
      exact (intended.2.2 source positive sourceHigh).mp reached
  · by_cases zero : pureId=0
    · omega
    · have positive : 0<pureId := Nat.pos_of_ne_zero zero
      have reached := (intended.2.2 pureId positive intended.2.1).mpr le_rfl
      have actualHigh : pureId≤latestAt state base := by rw [h.latest];exact intended.2.1
      rw [←h.ends pureId intended.2.1] at reached
      exact (actual.2.2 pureId positive actualHigh).mp reached

theorem Rep.integral (h : Rep state base p) (math : Current.Represents p history paid)
    (forward : p.through≤tm) :
    MainPreview.value state base tm=Current.numerator p tm (Current.expiryId p tm) := by
  have bound := (Current.expiryBoundary math forward).2.1
  unfold MainPreview.value MainPreview.q
  rw [h.selected math forward]
  unfold MainIntegral.numerator Current.numerator
  rw [h.latest,h.rates p.last le_rfl,h.rates _ bound,h.weights _ bound]

theorem Rep.payout (h : Rep state base p) (math : Current.Represents p history paid)
    (forward : p.through≤tm) : MainPreview.payout state base tm=Current.preview p tm := by
  unfold MainPreview.payout Current.preview
  rw [h.integral math forward,h.cursor,h.duration]

theorem Rep.previewReady (h : Rep state base p) (trace : Current.Reachable p history paid)
    (forward : p.through≤tm) (fit : tm<2^48) : MainPreview.Ready state base tm := by
  have math := Current.reachable_represents trace
  have bounds := Current.checkedReleaseBounds trace forward fit
  have facts := h.searchFacts math forward
  have idBound := (Current.expiryBoundary math forward).2.1
  refine ⟨fit,?_,facts.1,facts.2.1,facts.2.2,?_,?_,?_,?_⟩
  · rw [h.through];exact forward
  · unfold MainPreview.q
    rw [h.selected math forward,h.latest,h.rates _ idBound,h.rates p.last le_rfl]
    exact bounds.1
  · rw [h.integral math forward]
    exact lt_trans bounds.2.2.2.2 (by decide : 2^224<R)
  · rw [h.cursor,h.integral math forward];exact bounds.2.1
  · rw [h.duration];exact math.positive

theorem Rep.releaseReady (h : Rep state base p) (trace : Current.Reachable p history paid)
    (forward : p.through≤tm) (fit : tm<2^48) : MainRelease.Ready state base tm := by
  refine ⟨h.previewReady trace forward fit,?_⟩
  rw [h.payout (Current.reachable_represents trace) forward,h.outstanding]
  exact (Current.checkedReleaseBounds trace forward fit).2.2.1

theorem Rep.payoutFits (h : Rep state base p) (trace : Current.Reachable p history paid)
    (forward : p.through≤tm) (fit : tm<2^48) : MainPreview.payout state base tm<2^224 := by
  have less : MainPreview.payout state base tm≤MainPreview.value state base tm :=
    (Nat.div_le_self _ _).trans (Nat.sub_le _ _)
  have bound : MainPreview.value state base tm<2^224 := by
    rw [h.integral (Current.reachable_represents trace) forward]
    exact (Current.checkedReleaseBounds trace forward fit).2.2.2.2
  exact lt_of_le_of_lt less bound

end Inv08.MainHistory
