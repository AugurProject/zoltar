import Inv08MainFundingScalars
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

/-- Separation only between distinct IDs in this schedule's finite funded prefix. -/
def RecordApart (base last : Nat) := ∀ i,i≤last → ∀ j,j≤last → i≠j → ∀ a,a<3 → ∀ b,b<3 →
  Shared.norm (memberSlot (recordSlot base i) a)≠Shared.norm (memberSlot (recordSlot base j) b)

theorem Rep.writtenInstall (h : Rep state (MainFunding.base kind) p) (amount : Nat)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128) :
    MainFunding.writtenState state kind amount (expectedRecord p)=
      MainFunding.install (MainFunding.countedState state kind amount (expectedRecord p))
        (recordSlot (MainFunding.base kind) (Current.nextId p))
        (MainFunding.addedRecord (expectedRecord p) amount (MainFunding.endTime state kind)) := by
  unfold MainFunding.writtenState
  rw [h.countedLatest amount trace endFit positive cap]

theorem Rep.countedRecordSlot (_h : Rep state (MainFunding.base kind) p) (amount : Nat) (valid : kind<2)
    (apart : ScalarApart (MainFunding.base kind) (Current.nextId p))
    (id field : Nat) (bound : id≤Current.nextId p) (small : field<3) :
    (MainFunding.countedState state kind amount (expectedRecord p)).loadSlot
      (memberSlot (recordSlot (MainFunding.base kind) id) field)=
        state.loadSlot (memberSlot (recordSlot (MainFunding.base kind) id) field) := by
  unfold MainFunding.countedState
  rw [afterCountOutside _ _ _ _ _ (Ne.symm (apart id bound field small _ (scalarBound kind 0 valid (by decide)))),
    MainFunding.outstandingOutside _ _ amount _ (Ne.symm (apart id bound field small _ (scalarBound kind 1 valid (by decide))))]

theorem Rep.cursorRecordSlot (_h : Rep state (MainFunding.base kind) p) (amount : Nat) (valid : kind<2)
    (apart : ScalarApart (MainFunding.base kind) (Current.nextId p))
    (id field : Nat) (bound : id≤Current.nextId p) (small : field<3) :
    (MainFunding.finalState state kind amount (expectedRecord p)).loadSlot
      (memberSlot (recordSlot (MainFunding.base kind) id) field)=
        (MainFunding.writtenState state kind amount (expectedRecord p)).loadSlot
          (memberSlot (recordSlot (MainFunding.base kind) id) field) := by
  exact cursorOutside _ _ amount _
    (Ne.symm (apart id bound field small _ (scalarBound kind 2 valid (by decide))))

theorem Rep.oldFundingSlot (h : Rep state (MainFunding.base kind) p) (amount : Nat) (valid : kind<2)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128)
    (apart : ScalarApart (MainFunding.base kind) (Current.nextId p))
    (records : RecordApart (MainFunding.base kind) (Current.nextId p))
    (id field : Nat) (bound : id≤Current.nextId p) (small : field<3) (different : id≠Current.nextId p) :
    (MainFunding.finalState state kind amount (expectedRecord p)).loadSlot
      (memberSlot (recordSlot (MainFunding.base kind) id) field)=
        state.loadSlot (memberSlot (recordSlot (MainFunding.base kind) id) field) := by
  rw [h.cursorRecordSlot amount valid apart id field bound small,
    h.writtenInstall amount trace endFit positive cap,
    installOutside _ _ _ _ (fun offset off => records _ le_rfl id bound different.symm offset off field small)]
  exact h.countedRecordSlot amount valid apart id field bound small

theorem Rep.newFundingMembers (h : Rep state (MainFunding.base kind) p) (amount : Nat) (valid : kind<2)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128)
    (apart : ScalarApart (MainFunding.base kind) (Current.nextId p)) :
    let final := MainFunding.finalState state kind amount (expectedRecord p)
    let slot := recordSlot (MainFunding.base kind) (Current.nextId p)
    memberAt final slot 0=p.through+p.duration ∧
    memberAt final slot 1=(p.records p.last).rate+amount ∧
    memberAt final slot 2=(p.records p.last).weight+amount*(p.through+p.duration) := by
  have ready := h.fundingReady amount valid trace endFit positive cap apart
  have stored := installReadback (MainFunding.countedState state kind amount (expectedRecord p))
    (recordSlot (MainFunding.base kind) (Current.nextId p))
    (MainFunding.addedRecord (expectedRecord p) amount (MainFunding.endTime state kind))
    ready.endFit ready.rateFit ready.weightFit
  rw [←h.writtenInstall amount trace endFit positive cap] at stored
  have same (field : Nat) (small : field<3) :
      memberAt (MainFunding.finalState state kind amount (expectedRecord p))
        (recordSlot (MainFunding.base kind) (Current.nextId p)) field=
      memberAt (MainFunding.writtenState state kind amount (expectedRecord p))
        (recordSlot (MainFunding.base kind) (Current.nextId p)) field :=
    congrArg (wordBitRange 0 (if field=0 then 48 else 256))
      (h.cursorRecordSlot amount valid apart _ field le_rfl small)
  refine ⟨(same 0 (by decide)).trans ?_,(same 1 (by decide)).trans stored.2.1,
    (same 2 (by decide)).trans ?_⟩
  · exact stored.1.trans h.endTime
  · rw [stored.2.2,h.endTime]
    rfl

end Inv08.MainHistory
