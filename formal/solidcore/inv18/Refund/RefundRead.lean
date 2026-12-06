import PublicView
import Inv54Composition

namespace Inv18.RefundRead

open Inv51 Inv51.Storage Inv54 Inv54.Lifecycle Inv18.PublicView Inv18.Book.StorageRows
open Inv54.BidPrefix (Represents rootId rawLots)

private theorem fullHistory {s u : Auction} (a : Extension genesis s) (b : Extension s u) :
    Extension genesis u := by
  induction b with
  | refl => exact a
  | submit _ p h ih => exact .submit ih p h

theorem computed_funding {s : Auction} {base : MappingBase} {memory : Memory}
    (history : Extension genesis s) (represented : Represents base memory (rootId memory) s.root.erase)
    (cap inventory floor : Nat) :
    fundedRun base memory cap inventory floor 138 (rootId memory) 0 =
      some (funded cap inventory floor s.root 0) := by
  obtain ⟨reachable, positive⟩ := admission_facts history
  obtain ⟨_, t, root, _⟩ := reachable_invariant reachable
  have encoded : encode s.root.erase = s.root := by rw [root, (encoded_metadata t).1]
  have height : s.root.erase.height = s.root.height := by
    rw [root, (encoded_metadata t).1, (encoded_metadata t).2.1]
  have h := (Inv51.catalogue reachable).2.2
  have cacheBound (tree : Tree) (id : Id) (rep : Represents base memory id tree) :
      tree.weight < 2^256 := by
    have eqn : rawLots base memory id = tree.weight := by
      cases tree with
      | empty => exact rep.2
      | node => exact rep.2.2.2.2.1
    rw [← eqn]
    exact Nat.lt_trans (BitVec.isLt _) (by decide : 2^128 < 2^256)
  simpa only [encoded] using fundedRun_eq represented (fun b mem => (positive b mem).1)
    cap inventory floor 138 0 (by omega) (by simpa using cacheBound _ _ represented)

theorem refund_position (terms : Terms) (target : Target)
    (base : MappingBase) (opening closing : Memory) (bidId : Id)
    (key : bidId.toNat = target.entry.1) (s : OpenState) (later : Auction)
    (history : Extension genesis s.book) (extension : Extension s.book later)
    (member : target.entry ∈ s.book.root.erase.entries)
    (openingRep : Represents base opening (rootId opening) s.book.root.erase)
    (closingRep : Represents base closing (rootId closing) later.root.erase)
    (existsBid : target.owner ≠ 0) (unsettled : s.settled = false) (lotPos : 0 < terms.lotValue) :
    ∃ ahead after, BidPrefix.run base opening bidId 137 (rootId opening) 0 = some ahead ∧
      BidPrefix.run base closing bidId 137 (rootId closing) 0 = some after ∧
      ∀ paid closed bidder recipient amount closer now eligible quoteFloor,
        let cap := closeCap terms eligible
        let floor := closeFloor eligible quoteFloor
        refund terms target s bidder recipient ahead = some (amount, paid) →
        (do
          let count ← if cap = 0 then some 0 else
            fundedRun base closing cap terms.inventory floor 138 (rootId closing) 0
          finalize terms (paid.withBook later) closer now eligible quoteFloor count) = some closed →
        bidPosition target closed after = some (bidder, 0) := by
  obtain ⟨ahead, after, beforeRead, afterRead, _, _, lifecycle⟩ :=
    Composition.quote_refund_then_position terms target base opening closing bidId key s later
      history extension member openingRep closingRep existsBid unsettled lotPos
  refine ⟨ahead, after, beforeRead, afterRead, ?_⟩
  intro paid closed bidder recipient amount closer now eligible quoteFloor cap floor refundOk closedOk
  by_cases zero : cap = 0
  · simp only [ite_eq_left zero] at closedOk
    exact (lifecycle paid closed bidder recipient amount closer now eligible quoteFloor 0
      (fun nonzero => False.elim (nonzero zero)) refundOk closedOk).2.2.2.2
  simp only [ite_eq_right zero, computed_funding (fullHistory history extension) closingRep] at closedOk
  exact (lifecycle paid closed bidder recipient amount closer now eligible quoteFloor _
    (fun _ => rfl) refundOk closedOk).2.2.2.2

end Inv18.RefundRead
#print axioms Inv18.RefundRead.refund_position
