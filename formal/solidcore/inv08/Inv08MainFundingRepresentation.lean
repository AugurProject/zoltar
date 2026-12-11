import Inv08MainFundingRecords
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainHistory
open MainExpiry MainPreview

theorem addedAt (p : Current.State) (amount id : Nat) :
    (Current.addStream p amount).records id=
      if id=Current.nextId p then
        ⟨p.through+p.duration,(p.records p.last).rate+amount,
          (p.records p.last).weight+amount*(p.through+p.duration)⟩ else p.records id := rfl

theorem oldBound (p : Current.State) (id : Nat) (bound : id≤Current.nextId p) (different : id≠Current.nextId p) :
    id≤p.last := by
  have upper : Current.nextId p≤p.last+1 := by unfold Current.nextId;split <;> omega
  omega

theorem Rep.fundingRecord (h : Rep state (MainFunding.base kind) p) (amount : Nat) (valid : kind<2)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128)
    (apart : ScalarApart (MainFunding.base kind) (Current.nextId p))
    (records : RecordApart (MainFunding.base kind) (Current.nextId p)) (id : Nat) (bound : id≤Current.nextId p) :
    let final := MainFunding.finalState state kind amount (expectedRecord p)
    endAt final (MainFunding.base kind) id=Current.ends (Current.addStream p amount) id ∧
    recordRate final (MainFunding.base kind) id=((Current.addStream p amount).records id).rate ∧
    recordWeight final (MainFunding.base kind) id=((Current.addStream p amount).records id).weight := by
  change endAt _ _ _=((Current.addStream p amount).records id).endAt ∧ _
  rw [addedAt]
  by_cases same : id=Current.nextId p
  · subst id
    rw [ite_eq_left rfl]
    exact h.newFundingMembers amount valid trace endFit positive cap apart
  · rw [ite_eq_right same]
    have old := oldBound p id bound same
    have slots (field : Nat) (small : field<3) :=
      h.oldFundingSlot amount valid trace endFit positive cap apart records id field bound small same
    exact ⟨(congrArg (wordBitRange 0 48) (slots 0 (by decide))).trans (h.ends id old),
      (congrArg (wordBitRange 0 256) (slots 1 (by decide))).trans (h.rates id old),
      (congrArg (wordBitRange 0 256) (slots 2 (by decide))).trans (h.weights id old)⟩

theorem Rep.funding (h : Rep state (MainFunding.base kind) p) (amount : Nat) (valid : kind<2)
    (trace : Current.Reachable p history paid) (endFit : p.through+p.duration<2^48)
    (positive : 0<amount) (cap : p.outstanding+amount<2^128)
    (apart : ScalarApart (MainFunding.base kind) (Current.nextId p))
    (records : RecordApart (MainFunding.base kind) (Current.nextId p)) :
    Rep (MainFunding.finalState state kind amount (expectedRecord p)) (MainFunding.base kind) (Current.addStream p amount) := by
  have scalars := h.fundingScalars amount valid trace endFit positive cap apart
  refine ⟨⟨scalars.2.1,scalars.2.2.1,scalars.2.2.2.1,scalars.2.2.2.2.1,scalars.2.2.2.2.2,?_,?_,?_⟩,scalars.1⟩
  · intro id bound
    exact (h.fundingRecord amount valid trace endFit positive cap apart records id bound).1
  · intro id bound
    exact (h.fundingRecord amount valid trace endFit positive cap apart records id bound).2.1
  · intro id bound
    exact (h.fundingRecord amount valid trace endFit positive cap apart records id bound).2.2

end Inv08.MainHistory
