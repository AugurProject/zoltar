import Inv54Composition
import PublicView

set_option autoImplicit false

namespace Inv54.ClosingRead

open Inv51 Inv51.Storage Inv54.Lifecycle Inv18.PublicView
open Inv54.BidPrefix (Represents rootId rawLots)

/-- The engine's pre-finalization scalar reads supply the shared opening terms.
    The controller authority is supplied by the lifecycle projection. -/
def termsAt (memory : Memory) (authority : Nat) : Terms :=
  let view := readScalars memory
  ⟨view.closesAt.toNat, view.lotAttoEth.toNat, view.targetLots.toNat,
    view.inventoryAttoRep.toNat, view.repGrid.toNat, authority⟩

structure FreshSetup (memory : Memory) : Prop where
  fresh : (readScalars memory).finalized = false
  started : (readScalars memory).closesAt.toNat ≠ 0
  grid : (readScalars memory).repGrid.toNat ≠ 0
  lotPositive : 0 < (readScalars memory).lotAttoEth.toNat
  targetBound : (readScalars memory).targetLots.toNat ≤
    (2^128 - 1) / (readScalars memory).lotAttoEth.toNat

def capWord (memory : Memory) (eligible : Bool) : Word :=
  if eligible then (readScalars memory).targetLots else 0

def floorWord (eligible : Bool) (quoteFloor : Word) : Word :=
  if eligible then quoteFloor else 0

@[simp] theorem capWord_nat (memory : Memory) (authority : Nat) (eligible : Bool) :
    (capWord memory eligible).toNat = closeCap (termsAt memory authority) eligible := by
  cases eligible <;> rfl

@[simp] theorem floorWord_nat (eligible : Bool) (quoteFloor : Word) :
    (floorWord eligible quoteFloor).toNat = closeFloor eligible quoteFloor.toNat := by
  cases eligible <;> rfl

private theorem extendHistory {s u : Auction} (history : Extension genesis s)
    (extension : Extension s u) : Extension genesis u := by
  induction extension with
  | refl => exact history
  | submit _ positive success ih => exact .submit ih positive success

/-- 138 loop tests cover every reachable root, including the zero-cursor exit. -/
theorem funded_read {base : MappingBase} {memory : Memory} {book : Auction}
    (history : Extension genesis book)
    (represented : Represents base memory (rootId memory) book.root.erase)
    (cap inventory floor : Nat) :
    fundedRun base memory cap inventory floor 138 (rootId memory) 0 =
      some (funded cap inventory floor book.root 0) := by
  obtain ⟨reachable, positive⟩ := Inv18.Book.StorageRows.admission_facts history
  obtain ⟨_, tree, root, _⟩ := reachable_invariant reachable
  have encoded : encode book.root.erase = book.root := by
    rw [root, (encoded_metadata tree).1]
  have height : book.root.erase.height = book.root.height := by
    rw [root, (encoded_metadata tree).1, (encoded_metadata tree).2.1]
  have enough := (Inv51.catalogue reachable).2.2
  have cache : rawLots base memory (rootId memory) = book.root.erase.weight := by
    revert represented
    generalize book.root.erase = erased
    intro rep
    cases erased with
    | empty => exact rep.2
    | node => exact rep.2.2.2.2.1
  have fits : book.root.erase.weight < 2^256 := by
    rw [← cache]
    exact Nat.lt_trans (BitVec.isLt _) (by decide : 2^128 < 2^256)
  simpa only [encoded] using fundedRun_eq represented (fun bid mem => (positive bid mem).1)
    cap inventory floor 138 0 (by omega) (by simpa using fits)

def preview (base : MappingBase) (memory : Memory) (eligible : Bool) (quoteFloor : Word) :
    Option Clearing :=
  previewFinalization base memory (capWord memory eligible) (floorWord eligible quoteFloor) 138

/-- The selected preview fill equals the selected storage read, with a default
    zero result on the cap-zero path. Both observe the same fresh engine. -/
theorem represented_close_read {base : MappingBase} {memory : Memory} {book : Auction}
    (history : Extension genesis book)
    (represented : Represents base memory (rootId memory) book.root.erase)
    (setup : FreshSetup memory) (authority : Nat) (eligible : Bool) (quoteFloor : Word)
    (aligned : closeFloor eligible quoteFloor.toNat % (termsAt memory authority).grid = 0) :
    let terms := termsAt memory authority
    let cap := closeCap terms eligible
    let floor := closeFloor eligible quoteFloor.toNat
    ∃ result, preview base memory eligible quoteFloor = some result ∧
      (if cap = 0 then some 0
        else fundedRun base memory cap terms.inventory floor 138 (rootId memory) 0) =
        some result.filledLots := by
  have capNat := capWord_nat memory authority eligible
  have withinTarget : (capWord memory eligible).toNat ≤ (readScalars memory).targetLots.toNat := by
    rw [capNat]
    exact closeCap_le (termsAt memory authority) eligible
  have cashFits : (readScalars memory).targetLots.toNat * (readScalars memory).lotAttoEth.toNat <
      2^256 := by
    have bound := (Nat.le_div_iff_mul_le setup.lotPositive).mp setup.targetBound
    exact Nat.lt_of_le_of_lt bound (by decide)
  have height := (Inv51.catalogue (Inv18.Book.StorageRows.admission_facts history).1).2.2
  obtain ⟨resultEq, feasible, _⟩ :=
    represented_preview history represented (capWord memory eligible) (floorWord eligible quoteFloor)
      138 setup.fresh setup.started withinTarget setup.grid
      (by rw [floorWord_nat]; exact aligned) cashFits (by omega)
  refine ⟨_, resultEq, ?_⟩
  simp only [expected_fill, capNat, floorWord_nat]
  change (if closeCap (termsAt memory authority) eligible = 0 then some 0 else
    fundedRun base memory (closeCap (termsAt memory authority) eligible)
      (termsAt memory authority).inventory (closeFloor eligible quoteFloor.toNat)
      138 (rootId memory) 0) = _
  have fillBound := feasible.2.1
  rw [capNat] at fillBound
  split
  · rename_i zero
    congr 1
    rw [floorWord_nat] at fillBound
    exact (Nat.eq_zero_of_le_zero (zero ▸ fillBound)).symm
  · exact funded_read history represented _ _ _

/-- Feed the fresh preview's fill into lifecycle finalization on the same book
    used for the closing bid-prefix read. -/
theorem quote_refund_then_position (target : Target)
    (base : MappingBase) (opening closing : Memory) (bidId : Id)
    (key : bidId.toNat = target.entry.1) (s : OpenState) (later : Auction)
    (history : Extension genesis s.book) (extension : Extension s.book later)
    (member : target.entry ∈ s.book.root.erase.entries)
    (openingRep : Represents base opening (rootId opening) s.book.root.erase)
    (closingRep : Represents base closing (rootId closing) later.root.erase)
    (existsBid : target.owner ≠ 0) (unsettled : s.settled = false)
    (setup : FreshSetup closing) (authority : Nat) :
    let terms := termsAt closing authority
    ∃ ahead after,
      BidPrefix.run base opening bidId 137 (rootId opening) 0 = some ahead ∧
      BidPrefix.run base closing bidId 137 (rootId closing) 0 = some after ∧
      (0 < earlyQuote terms target false s.settled ahead ↔
        closeFill s.book.root target.entry ahead terms.cap terms.inventory 0 = 0) ∧
      (∀ cap floor : Nat, cap ≤ terms.cap →
        closeFill s.book.root target.entry ahead terms.cap terms.inventory 0 = 0 →
        closeFill later.root target.entry after cap terms.inventory floor = 0) ∧
      ∀ (paid : OpenState) (closed : ClosedState)
        (bidder recipient amount closer now : Nat) (eligible : Bool) (quoteFloor : Word),
        refund terms target s bidder recipient ahead = some (amount, paid) →
        (do
          let result ← preview base closing eligible quoteFloor
          finalize terms (paid.withBook later) closer now eligible quoteFloor.toNat result.filledLots
        ) = some closed →
        ∃ result, preview base closing eligible quoteFloor = some result ∧
          closed.recordedLots = result.filledLots ∧
          amount = target.entry.2.2 * terms.lotValue ∧
          paid.book = s.book ∧ closed.prior.settled = true ∧
          closed.recordedLots =
            closeCount later.root (closeCap terms eligible) terms.inventory
              (closeFloor eligible quoteFloor.toNat) ∧
          bidPosition target closed after = some (bidder, 0) := by
  let terms := termsAt closing authority
  obtain ⟨ahead, after, beforeRead, afterRead, quote, persists, lifecycle⟩ :=
    Composition.quote_refund_then_position terms target base opening closing bidId key s later
      history extension member openingRep closingRep existsBid unsettled setup.lotPositive
  refine ⟨ahead, after, beforeRead, afterRead, quote, persists, ?_⟩
  intro paid closed bidder recipient amount closer now eligible quoteFloor refundOk closeOk
  cases read : preview base closing eligible quoteFloor with
  | none => simp [read] at closeOk
  | some result =>
    simp only [read] at closeOk
    change finalize terms (paid.withBook later) closer now eligible quoteFloor.toNat
      result.filledLots = some closed at closeOk
    have guard : closeFloor eligible quoteFloor.toNat % terms.grid = 0 ∧
        closed.recordedLots = if closeCap terms eligible = 0 then 0 else result.filledLots := by
      simp only [finalize] at closeOk
      split at closeOk
      · rename_i check
        cases closeOk
        exact ⟨check.2.2.2, rfl⟩
      · cases closeOk
    have laterHistory := extendHistory history extension
    obtain ⟨actual, readActual, search⟩ :=
      represented_close_read laterHistory closingRep setup authority eligible quoteFloor guard.1
    have same := Option.some.inj (readActual.symm.trans read)
    subst actual
    change (if closeCap terms eligible = 0 then some 0
      else fundedRun base closing (closeCap terms eligible) terms.inventory
        (closeFloor eligible quoteFloor.toNat) 138 (rootId closing) 0) =
      some result.filledLots at search
    have fundedRead (nonzero : closeCap terms eligible ≠ 0) :
        result.filledLots = funded (closeCap terms eligible) terms.inventory
          (closeFloor eligible quoteFloor.toNat) later.root 0 := by
      simp only [ite_eq_right nonzero, funded_read laterHistory closingRep] at search
      exact (Option.some.inj search).symm
    have records : closed.recordedLots = result.filledLots := by
      rw [guard.2]
      split
      · rename_i zero
        simpa only [ite_eq_left zero, Option.some.injEq] using search
      · rfl
    exact ⟨result, rfl, records, lifecycle paid closed bidder recipient amount closer now eligible
      quoteFloor.toNat result.filledLots fundedRead refundOk closeOk⟩

end Inv54.ClosingRead

#print axioms Inv54.ClosingRead.funded_read
#print axioms Inv54.ClosingRead.represented_close_read
#print axioms Inv54.ClosingRead.quote_refund_then_position
