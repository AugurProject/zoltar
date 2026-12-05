import QuoteWrapperPublic

set_option maxHeartbeats 6000000

namespace Inv54.QuoteWrapper

open SolidCore.Solidity.Source Inv51.Storage Inv54.BidPrefix Inv54.QuoteRead
open Inv54.CommittedHistory Inv18.PublicView
open Inv18.PublicHistory (readBid)

/-- Exercise the ABI equality at QuoteCut's actual admitted read, and carry
    both of its smaller-cap conclusions through the same quote amount. -/
theorem abi_return_at_cut {ctx : QuoteCut.Context} {openingMemory : Memory}
    {atQuote later : QuoteCut.Cut} {state : State} {key : Inv51.Storage.Word}
    (base : ctx.base = mappingBase) (storage : atQuote.memory = stateMemory state)
    (opening : QuoteCut.Opening ctx.receipts ctx.auction ctx.base ctx.args openingMemory key)
    (prior : QuoteCut.Segment ctx key (QuoteCut.genesisCut openingMemory) atQuote)
    (read : ctx.receipts.readQuote ctx.auction atQuote.occurrence atQuote.memory key)
    (suffix : QuoteCut.Segment ctx key atQuote later)
    (existing : QuoteCut.fullOwner ctx.base atQuote.memory key ≠ 0)
    (unsettled : readField Inv18.PublicHistory.settledField
      (atQuote.memory (ctx.base key (BitVec.ofNat 256 bidsSlot))) = 0)
    (fuel : Nat) (enough : 131 ≤ fuel) :
    ∃ id amount preview lots ahead,
      key = QuoteCut.fullId id ∧ QuoteCut.ReturnedBefore ctx atQuote.occurrence key ∧
      observed (fuel + 23) state key.toNat = some (ABI.encodeWord amount) ∧
      previewFinalization ctx.base atQuote.memory (readScalars atQuote.memory).targetLots 0 138 =
        some preview ∧ fillAt ctx.base atQuote.memory id preview = some lots ∧
      (0 < amount ↔ lots = 0) ∧
      run ctx.base later.memory id 137 (rootId later.memory) 0 = some ahead ∧
      (∀ cap floor : Nat, cap ≤ ctx.terms.cap → lots = 0 →
        min (ahead + bidWeight ctx.base later.memory id)
          (closeCount later.book.root cap ctx.terms.inventory floor) -
        min ahead (closeCount later.book.root cap ctx.terms.inventory floor) = 0) ∧
      (∀ cap floor : Inv51.Storage.Word, cap.toNat ≤ ctx.terms.cap → floor.toNat % ctx.terms.grid = 0 → lots = 0 →
        ∃ result, previewFinalization ctx.base later.memory cap floor 138 = some result ∧
          fillAt ctx.base later.memory id result = some 0) := by
  obtain ⟨trace, recover⟩ := prior.origin opening
  obtain ⟨admittedId, admittedKey, _, origin⟩ := recover existing
  obtain ⟨id, amount, preview, lots, ahead, _, full, before, _, quote, previewRead, fill, eligible,
    rankRead, capBound, cappedPreview⟩ := QuoteCut.catalogue opening prior read suffix existing unsettled
  have sameId : admittedId = id := by
    have same := congrArg (fun k : Inv51.Storage.Word => k.truncate 96) (admittedKey.symm.trans full)
    simpa [QuoteCut.fullId] using same
  subst admittedId
  have member : ((readBid ctx.base atQuote.memory id).target id).entry ∈ atQuote.book.root.erase.entries := by
    cases origin with
    | admitted beforeTrace snapshot guards submission through =>
      obtain ⟨added, _, _⟩ := admitted_bid beforeTrace snapshot submission
      obtain ⟨_, _, retained, unchanged⟩ := through.track
        (.submit beforeTrace snapshot guards submission) id added
      rwa [unchanged]
  obtain ⟨snapshot, history, _, _⟩ := trace.history
  have represented := snapshot.tree
  rw [base, storage] at represented quote
  have abi := (abi_return_of_represents (Inv18.Book.StorageRows.admission_facts history.admissions).1
    represented _ member id rfl fuel enough).1
  rw [quote] at abi
  exact ⟨id, amount, preview, lots, ahead, full, before, full ▸ abi, previewRead,
    fill, eligible, rankRead, capBound, cappedPreview⟩

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.abi_return_at_cut
