import Inv08MainFundingCorrespondence
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

theorem nextMonotone (p : Current.State) : p.last≤Current.nextId p := by
  unfold Current.nextId
  split <;> omega

theorem ScalarApart.oldRecords (apart : ScalarApart (MainFunding.base kind) (Current.nextId p))
    (valid : kind<2) : RecordsApart (MainFunding.base kind) (MainFunding.base kind) p.last := by
  intro id bound field small offset off
  exact apart id (bound.trans (nextMonotone p)) field small (memberSlot (MainFunding.base kind) offset)
    (scalarBound kind offset valid off)

theorem Rep.fundingReady (h : Rep state (MainFunding.base kind) p) (amount : Nat) (valid : kind<2)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128)
    (apart : ScalarApart (MainFunding.base kind) (Current.nextId p)) :
    MainFunding.Ready state kind amount (expectedRecord p) := by
  have bounds := fundingBounds trace endFit positive cap
  refine ⟨?_,positive,?_,h.previousRecord amount (apart.oldRecords valid),
    h.nextFit amount trace endFit positive cap,bounds.2.1,?_,?_⟩
  · rw [h.endTime];exact endFit
  · rw [h.outstanding];exact cap
  · rw [h.endTime];exact bounds.2.2.1
  · rw [h.writtenCursor amount valid trace endFit positive cap apart,
      h.writtenThrough amount valid trace endFit positive cap apart]
    exact bounds.2.2.2

theorem Rep.fundingCall (h : Rep state (MainFunding.base kind) p) (n : Nat) (c : Context)
    (amount : Nat) (valid : kind<2) (trace : Current.Reachable p history paid)
    (endFit : p.through+p.duration<2^48) (positive : 0<amount) (cap : p.outstanding+amount<2^128)
    (apart : ScalarApart (MainFunding.base kind) (Current.nextId p))
    (fields : c.storageFields=Inv08.model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=state,locals:=[]}) (clock : MainFunding.clockWord c=p.through) :
    Inv08.model.callTargetWithContextTree (n+65) (.selector 2102794451) c state [.word kind,.word amount]=
      some (pure (.returned (MainFunding.returnedState c state kind amount (expectedRecord p)) [])) :=
  MainFunding.selectorCallWithContext n c state kind amount (expectedRecord p) fields zeroValue clone valid
    (clock.trans h.through.symm) (h.fundingReady amount valid trace endFit positive cap apart)

end Inv08.MainHistory
