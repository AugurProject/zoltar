import Inv08MainRepresentation
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

structure PairRep (state : Source.State) (p : Current.Pair) : Prop where
  purchase : Rep state 1 p.purchase
  resolution : Rep state 5 p.resolution

theorem PairRep.sumFits (h : PairRep state p) (trace : Current.PairReachable p hp pp hr pr)
    (forward : p.through≤tm) (fit : tm<2^48) :
    MainPreview.payout state 1 tm+MainPreview.payout state 5 tm<R := by
  obtain ⟨purchase,resolution,clock⟩ := Current.pair_components trace
  have rf : p.resolution.through≤tm := by rw [clock];exact forward
  have left := h.purchase.payoutFits purchase forward fit
  have right := h.resolution.payoutFits resolution rf fit
  have total := Nat.add_lt_add left right
  rw [show (2^224)+(2^224)=2^225 by decide] at total
  exact lt_trans total (by decide : 2^225<R)

theorem PairRep.previewReady (h : PairRep state p) (trace : Current.PairReachable p hp pp hr pr)
    (forward : p.through≤tm) (fit : tm<2^48) : MainPublicPreview.Ready state tm := by
  obtain ⟨purchase,resolution,clock⟩ := Current.pair_components trace
  have rf : p.resolution.through≤tm := by rw [clock];exact forward
  exact ⟨h.purchase.previewReady purchase forward fit,h.resolution.previewReady resolution rf fit,
    h.sumFits trace forward fit⟩

theorem PairRep.releaseReady (h : PairRep state p) (trace : Current.PairReachable p hp pp hr pr)
    (forward : p.through≤tm) (fit : tm<2^48) (apart : MainPublicRelease.PurchaseRecordsApart state) :
    MainPublicRelease.ExecutionReady state tm := by
  obtain ⟨purchase,resolution,clock⟩ := Current.pair_components trace
  have rf : p.resolution.through≤tm := by rw [clock];exact forward
  exact MainPublicRelease.prepare state tm (h.resolution.releaseReady resolution rf fit)
    (h.purchase.releaseReady purchase forward fit) (MainPublicRelease.purchaseView state tm apart)
    (h.sumFits trace forward fit)

theorem PairRep.checkpointReady (h : PairRep state p) (trace : Current.PairReachable p hp pp hr pr)
    (fit : tm<2^48) (apart : MainPublicRelease.PurchaseRecordsApart state) : MainCheckpoint.Ready state tm := by
  intro advance
  have forward : p.through≤tm := by
    change p.purchase.through≤tm
    rw [h.purchase.through] at advance
    exact Nat.le_of_lt advance
  exact h.releaseReady trace forward fit apart

end Inv08.MainHistory
