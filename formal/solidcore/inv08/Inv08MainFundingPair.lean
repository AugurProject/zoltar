import Inv08MainFundingOther
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory

theorem Separated.scalarOf (sep : Separated p) (kind : Nat) (valid : kind<2) :
    ScalarApart (MainFunding.base kind) (lastOf p kind) := sep.scalar kind valid

theorem Separated.recordOf (sep : Separated p) (kind : Nat) (valid : kind<2) :
    RecordApart (MainFunding.base kind) (lastOf p kind) := by
  intro i hi j hj different a ha b hb
  exact sep.records kind valid i hi a ha kind valid j hj b hb (Or.inr (Or.inl different))

theorem Separated.crossOf (sep : Separated p) (kind other : Nat) (valid : kind<2) (otherValid : other<2)
    (different : kind≠other) :
    CrossRecordApart (MainFunding.base kind) (lastOf p kind) (MainFunding.base other) (lastOf p other) := by
  intro j hj field small offset off
  exact sep.records kind valid _ le_rfl offset off other otherValid j hj field small (Or.inl different)

theorem PairRep.fundPurchase (h : PairRep state p) (amount : Nat)
    (trace : Current.PairReachable p hp pp hr pr) (endFit : p.through+p.purchase.duration<2^48)
    (positive : 0<amount) (cap : p.purchase.outstanding+amount<2^128)
    (sep : Separated ⟨Current.addStream p.purchase amount,p.resolution⟩) :
    PairRep (MainFunding.finalState state 0 amount (expectedRecord p.purchase))
      ⟨Current.addStream p.purchase amount,p.resolution⟩ := by
  have purchase := (Current.pair_components trace).1
  have own := h.purchase.funding (kind:=0) amount (by decide) purchase endFit positive cap
    (sep.scalarOf 0 (by decide)) (sep.recordOf 0 (by decide))
  have view := otherView state 0 1 amount (Current.nextId p.purchase) p.resolution.last (expectedRecord p.purchase)
    (by decide) (by decide) (by decide)
    (h.purchase.countedLatest (kind:=0) amount purchase endFit positive cap) h.resolution.latest
    (sep.scalarOf 0 (by decide)) (sep.scalarOf 1 (by decide)) (sep.crossOf 0 1 (by decide) (by decide) (by decide))
  exact ⟨own,⟨h.resolution.toFields.ofView view,view.through.trans h.resolution.through⟩⟩

theorem PairRep.fundResolution (h : PairRep state p) (amount : Nat)
    (trace : Current.PairReachable p hp pp hr pr) (endFit : p.through+p.resolution.duration<2^48)
    (positive : 0<amount) (cap : p.resolution.outstanding+amount<2^128)
    (sep : Separated ⟨p.purchase,Current.addStream p.resolution amount⟩) :
    PairRep (MainFunding.finalState state 1 amount (expectedRecord p.resolution))
      ⟨p.purchase,Current.addStream p.resolution amount⟩ := by
  obtain ⟨_,resolution,clock⟩ := Current.pair_components trace
  have endFit' : p.resolution.through+p.resolution.duration<2^48 := by rw [clock];exact endFit
  have own := h.resolution.funding (kind:=1) amount (by decide) resolution endFit' positive cap
    (sep.scalarOf 1 (by decide)) (sep.recordOf 1 (by decide))
  have view := otherView state 1 0 amount (Current.nextId p.resolution) p.purchase.last (expectedRecord p.resolution)
    (by decide) (by decide) (by decide)
    (h.resolution.countedLatest (kind:=1) amount resolution endFit' positive cap) h.purchase.latest
    (sep.scalarOf 1 (by decide)) (sep.scalarOf 0 (by decide)) (sep.crossOf 1 0 (by decide) (by decide) (by decide))
  exact ⟨⟨h.purchase.toFields.ofView view,view.through.trans h.purchase.through⟩,own⟩

end Inv08.MainHistory
