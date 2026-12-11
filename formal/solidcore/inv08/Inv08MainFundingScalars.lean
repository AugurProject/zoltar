import Inv08MainFundingReady
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

structure ScalarView (before after : State) (base : Nat) : Prop where
  through : throughAt after=throughAt before
  duration : durationAt after base=durationAt before base
  latest : latestAt after base=latestAt before base
  settled : settledAt after base=settledAt before base
  cursor : cursorAt after base=cursorAt before base
  outstanding : MainRelease.outstandingAt after base=MainRelease.outstandingAt before base

theorem scalarView (before after : State) (kind : Nat) (valid : kind<2)
    (same : ∀ slot,slot<9 → after.loadSlot slot=before.loadSlot slot) :
    ScalarView before after (MainFunding.base kind) := by
  refine ⟨throughSlot before after (same 0 (by decide)),?_,?_,?_,?_,?_⟩
  · exact congrArg (wordBitRange 0 48) (same _ (scalarBound kind 0 valid (by decide)))
  · exact congrArg (wordBitRange 48 48) (same _ (scalarBound kind 0 valid (by decide)))
  · exact congrArg (wordBitRange 96 48) (same _ (scalarBound kind 0 valid (by decide)))
  · exact congrArg (wordBitRange 0 256) (same _ (scalarBound kind 2 valid (by decide)))
  · exact congrArg (wordBitRange 0 256) (same _ (scalarBound kind 1 valid (by decide)))

theorem Rep.countedHeader (h : Rep state (MainFunding.base kind) p) (amount : Nat)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128) :
    durationAt (MainFunding.countedState state kind amount (expectedRecord p)) (MainFunding.base kind)=p.duration ∧
    latestAt (MainFunding.countedState state kind amount (expectedRecord p)) (MainFunding.base kind)=Current.nextId p ∧
    settledAt (MainFunding.countedState state kind amount (expectedRecord p)) (MainFunding.base kind)=p.settled ∧
    MainRelease.outstandingAt (MainFunding.countedState state kind amount (expectedRecord p)) (MainFunding.base kind)=p.outstanding+amount := by
  have header := afterCountHeader (MainFunding.outstandingState state (MainFunding.base kind) amount)
    (MainFunding.base kind) (MainFunding.endTime state kind) (expectedRecord p)
    (h.nextFit amount trace endFit positive cap)
  have outstandingFit : MainRelease.outstandingAt state (MainFunding.base kind)+amount<R := by
    rw [h.outstanding]
    exact lt_trans cap (by decide)
  refine ⟨?_,h.countedLatest amount trace endFit positive cap,?_,?_⟩
  · exact header.1.trans ((MainFunding.durationAfterOutstanding state _ amount).trans h.duration)
  · have same := MainFunding.headerAfterOutstanding state (MainFunding.base kind) amount
    exact header.2.2.trans ((congrArg (wordBitRange 96 48) same).trans h.settled)
  · exact (afterCountOutstanding _ _ _ _).trans
      ((MainFunding.outstandingAfterOutstanding state _ amount outstandingFit).trans
        (congrArg (fun x => x+amount) h.outstanding))

theorem cursorHeader (state : State) (kind amount : Nat) (valid : kind<2) :
    throughAt (MainFunding.cursorState state (MainFunding.base kind) amount)=throughAt state ∧
    durationAt (MainFunding.cursorState state (MainFunding.base kind) amount) (MainFunding.base kind)=durationAt state (MainFunding.base kind) ∧
    latestAt (MainFunding.cursorState state (MainFunding.base kind) amount) (MainFunding.base kind)=latestAt state (MainFunding.base kind) ∧
    settledAt (MainFunding.cursorState state (MainFunding.base kind) amount) (MainFunding.base kind)=settledAt state (MainFunding.base kind) ∧
    MainRelease.outstandingAt (MainFunding.cursorState state (MainFunding.base kind) amount) (MainFunding.base kind)=MainRelease.outstandingAt state (MainFunding.base kind) := by
  have kinds : kind=0 ∨ kind=1 := by omega
  have clockApart : Shared.norm (memberSlot (MainFunding.base kind) 2)≠Shared.norm 0 := by
    rcases kinds with rfl|rfl <;> decide
  have header := cursorOutside state (MainFunding.base kind) amount (memberSlot (MainFunding.base kind) 0)
    (MainRelease.slotsDistinct _ 2 0 (by decide) (by decide) (by decide))
  have outstanding := cursorOutside state (MainFunding.base kind) amount (memberSlot (MainFunding.base kind) 1)
    (MainRelease.slotsDistinct _ 2 1 (by decide) (by decide) (by decide))
  exact ⟨throughSlot _ _ (cursorOutside state _ amount 0 clockApart),congrArg (wordBitRange 0 48) header,
    congrArg (wordBitRange 48 48) header,congrArg (wordBitRange 96 48) header,
    congrArg (wordBitRange 0 256) outstanding⟩

theorem Rep.fundingScalars (h : Rep state (MainFunding.base kind) p) (amount : Nat) (valid : kind<2)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128)
    (apart : ScalarApart (MainFunding.base kind) (Current.nextId p)) :
    let final := MainFunding.finalState state kind amount (expectedRecord p)
    throughAt final=p.through ∧ durationAt final (MainFunding.base kind)=p.duration ∧
    latestAt final (MainFunding.base kind)=Current.nextId p ∧ settledAt final (MainFunding.base kind)=p.settled ∧
    cursorAt final (MainFunding.base kind)=p.cursor+amount*p.through ∧
    MainRelease.outstandingAt final (MainFunding.base kind)=p.outstanding+amount := by
  have ready := h.fundingReady amount valid trace endFit positive cap apart
  have counted := h.countedHeader amount trace endFit positive cap
  have view := scalarView _ _ kind valid (h.writtenScalar amount trace endFit positive cap apart)
  have last := cursorHeader (MainFunding.writtenState state kind amount (expectedRecord p)) kind amount valid
  refine ⟨last.1.trans (h.writtenThrough amount valid trace endFit positive cap apart),
    last.2.1.trans (view.duration.trans counted.1),
    last.2.2.1.trans (view.latest.trans counted.2.1),
    last.2.2.2.1.trans (view.settled.trans counted.2.2.1),?_,
    last.2.2.2.2.trans (view.outstanding.trans counted.2.2.2)⟩
  have cursor := cursorReadback (MainFunding.writtenState state kind amount (expectedRecord p))
    (MainFunding.base kind) amount ready.cursorFit
  rw [h.writtenCursor amount valid trace endFit positive cap apart,
    h.writtenThrough amount valid trace endFit positive cap apart] at cursor
  exact cursor

end Inv08.MainHistory
