import Inv08MainFundingFootprint
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

def expectedRecord (p : Current.State) : MainFunding.Record :=
  ⟨Current.ends p p.last,(p.records p.last).rate,(p.records p.last).weight⟩

theorem priorAfterOutstanding (state : State) (base id amount : Nat)
    (apart : ∀ field,field<3 → Shared.norm (memberSlot (recordSlot base id) field)≠
      Shared.norm (memberSlot base 1)) :
    MainFunding.priorRecord (MainFunding.outstandingState state base amount) base id=
      MainFunding.priorRecord state base id := by
  unfold MainFunding.priorRecord
  congr 1
  · unfold endAt
    rw [MainFunding.outstandingOutside _ base amount _ (Ne.symm (apart 0 (by decide)))]
  · unfold recordRate
    rw [MainFunding.outstandingOutside _ base amount _ (Ne.symm (apart 1 (by decide)))]
  · unfold recordWeight
    rw [MainFunding.outstandingOutside _ base amount _ (Ne.symm (apart 2 (by decide)))]

theorem Rep.previousRecord (h : Rep state base p) (amount : Nat)
    (apart : RecordsApart base base p.last) :
    MainFunding.priorRecord (MainFunding.outstandingState state base amount) base
      (latestAt (MainFunding.outstandingState state base amount) base)=expectedRecord p := by
  rw [MainFunding.latestAfterOutstanding,h.latest,
    priorAfterOutstanding state base p.last amount (fun field small => apart _ le_rfl field small 1 (by decide))]
  unfold MainFunding.priorRecord expectedRecord
  rw [h.ends _ le_rfl,h.rates _ le_rfl,h.weights _ le_rfl]

theorem Rep.endTime (h : Rep state (MainFunding.base kind) p) :
    MainFunding.endTime state kind=p.through+p.duration := by
  unfold MainFunding.endTime
  rw [h.through,h.duration]

theorem Rep.nextFit (h : Rep state (MainFunding.base kind) p) (amount : Nat)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128) :
    (expectedRecord p).ending≠MainFunding.endTime state kind →
      latestAt (MainFunding.outstandingState state (MainFunding.base kind) amount) (MainFunding.base kind)+1<2^48 := by
  intro different
  rw [MainFunding.latestAfterOutstanding,h.latest]
  rw [h.endTime] at different
  have next : Current.nextId p=p.last+1 := by
    unfold Current.nextId
    exact ite_eq_right different
  rw [←next]
  exact (fundingBounds trace endFit positive cap).1

theorem Rep.countedLatest (h : Rep state (MainFunding.base kind) p) (amount : Nat)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128) :
    latestAt (MainFunding.countedState state kind amount (expectedRecord p)) (MainFunding.base kind)=Current.nextId p := by
  have header := afterCountHeader (MainFunding.outstandingState state (MainFunding.base kind) amount)
    (MainFunding.base kind) (MainFunding.endTime state kind) (expectedRecord p)
    (h.nextFit amount trace endFit positive cap)
  change latestAt (MainFunding.afterCount _ _ _ _) _=_
  rw [header.2.1]
  unfold nextCounter Current.nextId
  rw [h.endTime,MainFunding.latestAfterOutstanding,h.latest]
  rfl

/-- Finite separation for the prefix after this single successful funding call. -/
def ScalarApart (base last : Nat) := ∀ id,id≤last → ∀ field,field<3 → ∀ slot,slot<9 →
  Shared.norm (memberSlot (recordSlot base id) field)≠Shared.norm slot

theorem scalarBound (kind offset : Nat) (valid : kind<2) (small : offset<3) :
    memberSlot (MainFunding.base kind) offset<9 := by
  have kinds : kind=0 ∨ kind=1 := by omega
  have fields : offset=0 ∨ offset=1 ∨ offset=2 := by omega
  rcases kinds with rfl|rfl <;> rcases fields with rfl|rfl|rfl <;> decide

theorem outstandingCursor (state : State) (base amount : Nat) :
    cursorAt (MainFunding.outstandingState state base amount) base=cursorAt state base := by
  unfold cursorAt
  rw [MainFunding.outstandingOutside state base amount _
    (MainRelease.slotsDistinct base 1 2 (by decide) (by decide) (by decide))]

theorem Rep.countedCursor (h : Rep state (MainFunding.base kind) p) (amount : Nat) :
    cursorAt (MainFunding.countedState state kind amount (expectedRecord p)) (MainFunding.base kind)=p.cursor := by
  exact ((afterCountCursor _ _ _ _).trans (outstandingCursor state _ amount)).trans h.cursor

theorem Rep.countedThrough (h : Rep state (MainFunding.base kind) p) (amount : Nat) (valid : kind<2) :
    throughAt (MainFunding.countedState state kind amount (expectedRecord p))=p.through := by
  have kinds : kind=0 ∨ kind=1 := by omega
  have apart : Shared.norm (memberSlot (MainFunding.base kind) 0)≠Shared.norm 0 := by
    rcases kinds with rfl|rfl <;> decide
  have same := afterCountOutside (MainFunding.outstandingState state (MainFunding.base kind) amount)
    (MainFunding.base kind) (MainFunding.endTime state kind) (expectedRecord p) 0 apart
  exact (congrArg (wordBitRange 0 48) same).trans
    ((MainFunding.throughAfterOutstanding state kind amount valid).trans h.through)

theorem Rep.writtenScalar (h : Rep state (MainFunding.base kind) p) (amount : Nat)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128)
    (apart : ScalarApart (MainFunding.base kind) (Current.nextId p)) (slot : Nat) (small : slot<9) :
    (MainFunding.writtenState state kind amount (expectedRecord p)).loadSlot slot=
      (MainFunding.countedState state kind amount (expectedRecord p)).loadSlot slot := by
  unfold MainFunding.writtenState
  rw [h.countedLatest amount trace endFit positive cap]
  exact installOutside _ _ _ slot (fun field bound => apart _ le_rfl field bound slot small)

theorem Rep.writtenCursor (h : Rep state (MainFunding.base kind) p) (amount : Nat) (valid : kind<2)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128)
    (apart : ScalarApart (MainFunding.base kind) (Current.nextId p)) :
    cursorAt (MainFunding.writtenState state kind amount (expectedRecord p)) (MainFunding.base kind)=p.cursor := by
  have same := h.writtenScalar amount trace endFit positive cap apart
    (memberSlot (MainFunding.base kind) 2) (scalarBound kind 2 valid (by decide))
  exact (congrArg (wordBitRange 0 256) same).trans (h.countedCursor amount)

theorem throughSlot (before after : State) (same : after.loadSlot 0=before.loadSlot 0) :
    throughAt after=throughAt before := congrArg (wordBitRange 0 48) same

theorem Rep.writtenThrough (h : Rep state (MainFunding.base kind) p) (amount : Nat) (valid : kind<2)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128)
    (apart : ScalarApart (MainFunding.base kind) (Current.nextId p)) :
    throughAt (MainFunding.writtenState state kind amount (expectedRecord p))=p.through := by
  have same := h.writtenScalar amount trace endFit positive cap apart 0 (by decide)
  exact (throughSlot _ _ same).trans (h.countedThrough amount valid)

end Inv08.MainHistory
