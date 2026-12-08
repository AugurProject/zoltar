import EngineHistory

set_option autoImplicit false
set_option maxHeartbeats 6000000

namespace Inv54.EngineHistory.Examples

open Inv51.Storage Inv51.Insertion Inv18.PublicHistory Inv18.PublicView
open Inv54.OpeningWrites (Store startWrites)
open Inv54.QuoteCut
open Inv54.QuoteRead (mappingBase stateMemory observed)
open SolidCore.Solidity.Source (State)
open SolidCore.Solidity.Source.ABI (encodeWord)

private def install (state : State) (stores : List Store) : State :=
  stores.foldl (fun s entry => s.storeSlot entry.1.toNat entry.2.toNat) state

private def opened : State :=
  install { storage := {}, events := [] } (startWrites ⟨100000, 100, 1, 100, 21⟩)

private def row (id : Id) (owner price : Word) : List Store :=
  [(bidCell mappingBase id 0, owner), (bidCell mappingBase id 1, 1),
    (bidCell mappingBase id 2, price)]

private def node (id left right : Id) (height lots : Word) : List Store :=
  [(nodeCell mappingBase id 0, left.zeroExtend 256 ||| (right.zeroExtend 256 <<< 96) ||| (height <<< 192)),
    (nodeCell mappingBase id 1, lots)]

private def first : State :=
  install opened ([(6, 100), (8, 1), (18, 1)] ++ row 1 9 84 ++ node 1 0 0 1 1)

private def displaced : State :=
  install first ([(6, 200), (8, 2)] ++ row 2 11 63 ++ node 2 0 0 1 1 ++ node 1 2 0 2 2)

private def paid : State :=
  install displaced [(mappingBase 1 15, 9 + (1 <<< 160)), (7, 100)]

-- The third bid goes to the left of bid 2 and rotates that bid to the root.
private def rotated : State :=
  install paid ([(6, 300), (8, 3), (18, 2)] ++ row 3 12 21 ++
    node 3 0 0 1 1 ++ node 1 0 0 1 1 ++ node 2 3 1 2 3)

theorem refund_then_rotate :
    observed 154 displaced 1 = some (encodeWord 100) ∧
    (openRefund (stateMemory displaced) 1 9 10).map (fun r => (r.amount, r.withdrawn)) =
      some (100, 100) ∧
    settle (stateMemory displaced) 1 100 (mappingBase 1 15) =
      stateMemory paid (mappingBase 1 15) ∧
    settle (stateMemory displaced) 1 100 7 = stateMemory paid 7 ∧
    observed 154 paid 1 = some (encodeWord 0) ∧
    observed 154 rotated 1 = some (encodeWord 0) ∧
    (previewFinalization mappingBase (stateMemory rotated) 1 63 138 >>= fun result =>
      Inv54.CommittedHistory.fillAt mappingBase (stateMemory rotated) 1 result) = some 0 := by
  native_decide

theorem full_key_and_grid :
    observed 154 displaced (2^96 + 1) = some (encodeWord 0) ∧
    (previewFinalization mappingBase (stateMemory rotated) 0 21 138).map Clearing.filledLots = some 0 ∧
    (previewFinalization mappingBase (stateMemory rotated) 0 1 138).isNone = true ∧
    commitMemory false (stateMemory displaced) (stateMemory paid) 7 = 0 := by
  native_decide

private def transferBalances : SendBalances := ⟨7, 200, 107, 100⟩

private def refund : RefundObservation where
  binding := ⟨20, 21, 22, 23, 21⟩
  occurrence := 2
  before := stateMemory displaced
  after := settle (stateMemory displaced) 1 100
  key := 1
  caller := 9
  recipient := 10
  engineSender := 20
  engineReceiver := 21
  amount := 100
  engineReturn := encodeWord 100
  publicReturn := encodeWord 100
  collateralToken := 30
  balances := transferBalances
  transferSucceeded := true
  enclosingSucceeded := true

private def refundContext : Context :=
  ⟨⟨fun _ _ _ _ => False, fun _ _ _ _ _ _ _ _ _ _ => False,
      fun auction index before after key caller recipient amount =>
        auction = refund.binding ∧ index = 2 ∧ before = refund.before ∧ after = refund.after ∧
        key = 1 ∧ caller = 9 ∧ recipient = 10 ∧ amount = 100,
      fun _ _ _ _ => False⟩,
    refund.binding, mappingBase, ⟨100000, 100, 1, 100, 21⟩, fun _ _ _ => 0,
    observedRefunds (fun _ => True)⟩

theorem send_balances :
    observedRefunds (fun _ => True) refund.binding ⟨2, 1, 10, 100⟩ ∧
    transferBalances.recipientAfter.toNat - transferBalances.recipientBefore.toNat = 100 ∧
    transferBalances.engineBefore.toNat - transferBalances.engineAfter.toNat = 100 ∧
    ¬ RefundRoute refundContext (fun _ => True)
      { refund with balances := { transferBalances with recipientAfter := 106 } } ∧
    ¬ RefundRoute refundContext (fun _ => True)
      { refund with balances := { transferBalances with engineAfter := 101 } } ∧
    ¬ RefundRoute refundContext (fun _ => True) { refund with enclosingSucceeded := false } ∧
    sendGuard ⟨BitVec.ofNat 256 (2^256 - 1), 200, 99, 100⟩ 100 = false ∧
    sendGuard ⟨7, 99, 107, BitVec.ofNat 256 (2^256 - 1)⟩ 100 = false := by
  have source := refund_then_rotate.2.1
  have route : RefundRoute refundContext (fun _ => True) refund := by
    refine ⟨True.intro, rfl, ⟨rfl, rfl⟩, ?_, ⟨rfl, rfl⟩,
      ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩, rfl, by native_decide, rfl⟩
    change ∃ writes, openRefund (stateMemory displaced) 1 9 10 = some writes ∧
      100 = writes.amount ∧ refund.after = settle (stateMemory displaced) 1 writes.withdrawn
    cases checked : openRefund (stateMemory displaced) 1 9 10 with
    | none => rw [checked] at source; contradiction
    | some writes =>
      rw [checked] at source
      have fields : (writes.amount, writes.withdrawn) = (100, 100) := Option.some.inj source
      have withdrawn : writes.withdrawn = 100 := congrArg Prod.snd fields
      exact ⟨writes, rfl, (congrArg Prod.fst fields).symm, by rw [withdrawn]; rfl⟩
  obtain ⟨credit, debit⟩ := route.balance_deltas
  refine ⟨route.payout (id := 1) rfl, credit, debit, ?_, ?_, ?_, by native_decide⟩
  · intro mismatched
    have rejected : sendGuard { transferBalances with recipientAfter := 106 } 100 = false := by
      native_decide
    have guard : sendGuard { transferBalances with recipientAfter := 106 } 100 = true := mismatched.guard
    rw [rejected] at guard
    contradiction
  · intro mismatched
    have rejected : sendGuard { transferBalances with engineAfter := 101 } 100 = false := by
      native_decide
    have guard : sendGuard { transferBalances with engineAfter := 101 } 100 = true := mismatched.guard
    rw [rejected] at guard
    contradiction
  · intro reverted
    have success : false = true := reverted.committed
    contradiction

open Inv54.AdmissionWrites (Observation SeparationAt)
open Inv18.CommittedClose (EngineCall runObserved)
open Inv54.Finalization (position)

deriving instance DecidableEq for Clearing

private def sale : EngineCall := ⟨1, 63, 100000⟩
private def cancel : EngineCall := ⟨0, 0, 100000⟩
private def saleClearing : Clearing :=
  { attoRepPerLot := 63, filledLots := 1, raisedAttoEth := 100, soldAttoRep := 63,
    raiseLimitReached := true }

/-- Exercise the exported caller theorem on concrete packed reads and engine
operands, conditional on the projected histories and physical separation.
The receipt relation in this fixture records successful projected calls. -/
theorem caller_position {openAuth : OpenAuth} {start : Inv54.OpeningWrites.Observation}
    {submitAuth : Observation → Prop} {refundAuth : RefundObservation → Prop}
    {keys : Word → Prop}
    (opening : Inv54.OpeningWrites.Represented openAuth start)
    (receipts : Receipts) (forkTime : ForkTimeReads) (tracked : keys 1)
    (addresses : ∀ k, keys k → SeparationAt mappingBase k)
    (controller : start.auction.controller = 20)
    (prior : Run (Inv54.OpeningWrites.context receipts openAuth start forkTime (observedRefunds refundAuth))
      keys submitAuth refundAuth 0 start.after 2 (stateMemory displaced))
    (suffix : Run (Inv54.OpeningWrites.context receipts openAuth start forkTime (observedRefunds refundAuth))
      keys submitAuth refundAuth 2 (stateMemory displaced) 4 (stateMemory rotated))
    (read : receipts.readQuote start.auction 2 (stateMemory displaced) 1) :
    ∃ saleStored cancelStored,
      Inv54.BidPrefix.run mappingBase (stateMemory rotated) 1 137
        (Inv54.BidPrefix.rootId (stateMemory rotated)) 0 = some 2 ∧
      (min (2 + bidWeight mappingBase (stateMemory rotated) 1) saleClearing.filledLots -
        min 2 saleClearing.filledLots = 0) ∧
      (readScalars saleStored).clearing = saleClearing ∧ position mappingBase saleStored 1 = some (9, 0) ∧
      (readScalars cancelStored).clearing = {} ∧ position mappingBase cancelStored 1 = some (9, 0) := by
  obtain ⟨_, _, id, amount, _, lots, ahead, _, _, _, _, key, _, _, value, _, _, excludes,
    rank, _, _, checkPreview, terminal⟩ :=
    catalogue opening receipts forkTime tracked addresses prior suffix read rfl
      (by native_decide) (by native_decide) 131 (by decide)
  have idEq : id = 1 := by
    simpa [fullId] using congrArg (fun w : Word => w.truncate 96) key.symm
  subst id
  have amountEq : amount = 100 := Option.some.inj (value.symm.trans (by native_decide))
  have positive : 0 < amount := by rw [amountEq]; decide
  have rankEq : ahead = 2 := Option.some.inj (rank.symm.trans (by native_decide))
  subst ahead
  have salePreview : previewFinalization mappingBase (stateMemory rotated) 1 63 138 =
      some saleClearing := by native_decide
  have filled := (checkPreview _ _ _ salePreview).2.2 (excludes.mp positive)
  rw [Inv54.CommittedHistory.fillAt, rank] at filled
  have zero : min (2 + bidWeight mappingBase (stateMemory rotated) 1) saleClearing.filledLots -
      min 2 saleClearing.filledLots = 0 := Option.some.inj filled
  have complete (eligible : Bool) (call : EngineCall) (result : Clearing)
      (returned : (runObserved mappingBase (stateMemory rotated) 20 20 eligible call).map Prod.fst =
        some result) :
      ∃ stored, (readScalars stored).clearing = result ∧ position mappingBase stored 1 = some (9, 0) := by
    cases run : runObserved mappingBase (stateMemory rotated) 20 20 eligible call with
    | none => simp [run] at returned
    | some pair =>
      obtain ⟨actual, stored⟩ := pair
      have eq : actual = result := by simpa [run] using returned
      subst actual
      let committed : Inv18.CommittedClose.CommittedFinalizations :=
        fun auction index observed before after clearing =>
          auction = start.auction ∧ index = 4 ∧ observed = call ∧
          before = stateMemory rotated ∧ after = stored ∧ clearing = result
      have outcome := terminal eligible call stored result committed
        (by simpa only [controller] using! run) ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
      have owner : (fullOwner mappingBase (stateMemory displaced) 1).toNat = 9 := by native_decide
      exact ⟨stored, outcome.2.1, owner ▸ outcome.2.2 positive⟩
  obtain ⟨saleStored, saleRead, salePosition⟩ := complete true sale saleClearing (by native_decide)
  obtain ⟨cancelStored, cancelRead, cancelPosition⟩ := complete false cancel {} (by native_decide)
  exact ⟨saleStored, cancelStored, rank, zero, saleRead, salePosition, cancelRead, cancelPosition⟩

end Inv54.EngineHistory.Examples

#print axioms Inv54.EngineHistory.Examples.refund_then_rotate
#print axioms Inv54.EngineHistory.Examples.full_key_and_grid
#print axioms Inv54.EngineHistory.Examples.send_balances
#print axioms Inv54.EngineHistory.Examples.caller_position
