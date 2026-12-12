import Inv54ClosingRead

set_option autoImplicit false

namespace Inv54.Finalization

open Inv51 Inv51.Storage Inv18.PublicView Inv54.ClosingRead
open Inv54.BidPrefix (rootId leftId rightId rawLots price add256)

private def setWord (memory : Memory) (cell value : Word) : Memory :=
  fun address => if address = cell then value else memory address

def bidderField : Field := ⟨0, 0, 160⟩
def withdrawnField : Field := ⟨7, 0, 256⟩

private def finalizedField : Field := ⟨9, 0, 8⟩
private def limitField : Field := ⟨14, 0, 8⟩

/-- Engine assignments through the optional accounting update. The external
    collateral transfer follows these writes. -/
def writeClearing (memory : Memory) (result : Clearing) : Memory :=
  let memory := setWord memory 10 (BitVec.ofNat 256 result.attoRepPerLot)
  let memory := setWord memory 11 (BitVec.ofNat 256 result.filledLots)
  let memory := setWord memory 12 (BitVec.ofNat 256 result.raisedAttoEth)
  let memory := setWord memory 13 (BitVec.ofNat 256 result.soldAttoRep)
  writeField memory 14 limitField (if result.raiseLimitReached then 1 else 0)

def markFinalized (memory : Memory) : Memory :=
  writeField memory 9 finalizedField 1

def writeFinalization (memory : Memory) (result : Clearing) : Option Memory := do
  let memory := markFinalized (writeClearing memory result)
  if result.raisedAttoEth = 0 then return memory
  else
    let withdrawn ← add256 (memory (BitVec.ofNat 256 withdrawnField.slot)).toNat result.raisedAttoEth
    return setWord memory (BitVec.ofNat 256 withdrawnField.slot) (BitVec.ofNat 256 withdrawn)

/-- The engine guard and preview run against the pre-write snapshot. -/
def run (base : MappingBase) (memory : Memory) (sender controller now : Nat)
    (eligible : Bool) (quoteFloor : Word) : Option (Clearing × Memory) := do
  let view := readScalars memory
  if sender ≠ controller ∨ view.closesAt.toNat = 0 ∨ view.finalized = true ∨
      now < view.closesAt.toNat then none
  else
    let result ← preview base memory eligible quoteFloor
    let stored ← writeFinalization memory result
    return (result, stored)

private def Fits (result : Clearing) : Prop :=
  result.attoRepPerLot < 2^256 ∧ result.filledLots < 2^256 ∧
  result.raisedAttoEth < 2^256 ∧ result.soldAttoRep < 2^256

private theorem funded_bound {base : MappingBase} {memory : Memory} {cap inventory floor fuel : Nat}
    {id : Id} {lots result : Nat} (within : lots ≤ cap)
    (success : fundedRun base memory cap inventory floor fuel id lots = some result) :
    result ≤ cap := by
  induction fuel generalizing id lots with
  | zero => cases success
  | succ fuel ih =>
    rw [fundedRun] at success
    split at success
    · cases success
      exact within
    obtain ⟨before, _, success⟩ := Option.bind_eq_some_iff.mp success
    dsimp only at success
    split at success
    · cases success
    split at success
    · exact ih within success
    obtain ⟨through, _, success⟩ := Option.bind_eq_some_iff.mp success
    split at success
    · cases success
      exact Nat.min_le_left _ _
    · rename_i exceeds
      exact ih (Nat.le_trans (Nat.le_of_lt (Nat.lt_of_not_ge exceeds))
        (Nat.min_le_left _ _)) success

private theorem preview_fits {base : MappingBase} {memory : Memory} {eligible : Bool}
    {quoteFloor : Word} {result : Clearing}
    (fresh : (readScalars memory).finalized = false)
    (success : preview base memory eligible quoteFloor = some result) : Fits result := by
  unfold preview previewFinalization Inv18.PublicView.run at success
  rw [ite_eq_right (by simp [fresh])] at success
  simp only [Option.pure_def] at success
  split at success
  · cases success
  split at success
  · cases success
    exact ⟨by decide, by decide, by decide, by decide⟩
  obtain ⟨fill, fillOk, success⟩ := Option.bind_eq_some_iff.mp success
  split at success
  · cases success
    exact ⟨by decide, by decide, by decide, by decide⟩
  obtain ⟨bid, _, success⟩ := Option.bind_eq_some_iff.mp success
  obtain ⟨raised, raisedOk, success⟩ := Option.bind_eq_some_iff.mp success
  obtain ⟨sold, soldOk, success⟩ := Option.bind_eq_some_iff.mp success
  cases success
  let rate := max (price base memory (BitVec.ofNat 96 bid.toNat))
    (floorWord eligible quoteFloor).toNat
  change (if fill * (readScalars memory).lotAttoEth.toNat < 2^256 then
    some (fill * (readScalars memory).lotAttoEth.toNat) else none) = some raised at raisedOk
  change (if fill * rate < 2^256 then some (fill * rate) else none) = some sold at soldOk
  split at raisedOk <;> try contradiction
  split at soldOk <;> try contradiction
  cases raisedOk
  cases soldOk
  have priceFits : price base memory (BitVec.ofNat 96 bid.toNat) < 2^256 :=
    BitVec.isLt _
  have floorFits := (floorWord eligible quoteFloor).isLt
  have rateFits : rate < 2^256 := by
    dsimp only [rate]
    omega
  exact ⟨rateFits, Nat.lt_of_le_of_lt (funded_bound (Nat.zero_le _) fillOk) (BitVec.isLt _),
    by assumption, by assumption⟩

private theorem run_steps {base : MappingBase} {before after : Memory}
    {sender controller now : Nat} {eligible : Bool} {quoteFloor : Word} {result : Clearing}
    (success : run base before sender controller now eligible quoteFloor = some (result, after)) :
    (readScalars before).finalized = false ∧ (readScalars before).closesAt.toNat ≤ now ∧
    preview base before eligible quoteFloor = some result ∧
    writeFinalization before result = some after := by
  dsimp only [run] at success
  split at success
  · cases success
  rename_i guard
  obtain ⟨value, read, success⟩ := Option.bind_eq_some_iff.mp success
  obtain ⟨stored, written, success⟩ := Option.bind_eq_some_iff.mp success
  cases success
  simp only [not_or] at guard
  exact ⟨Bool.eq_false_iff.mpr guard.2.2.1, Nat.le_of_not_gt guard.2.2.2, read, written⟩

private theorem preview_aligned {base : MappingBase} {memory : Memory} {eligible : Bool}
    {quoteFloor : Word} {result : Clearing}
    (fresh : (readScalars memory).finalized = false)
    (success : preview base memory eligible quoteFloor = some result) :
    (floorWord eligible quoteFloor).toNat % (readScalars memory).repGrid.toNat = 0 := by
  unfold preview previewFinalization Inv18.PublicView.run at success
  rw [ite_eq_right (by simp [fresh])] at success
  simp only [Option.pure_def] at success
  split at success
  · cases success
  · rename_i guard
    simp only [not_or] at guard
    exact Classical.byContradiction guard.2.2.2

/-- Scalar cells touched by either successful engine write branch. -/
def changedCells : List Word := [7#256, 9#256, 10#256, 11#256, 12#256, 13#256, 14#256]

/-- Solidity mapping addresses used by the bid and prefix reads must avoid
    the engine's scalar writes, including after modular slot addition. -/
structure MappingApart (base : MappingBase) : Prop where
  node : ∀ id slot, slot < 3 → nodeCell base id slot ∉ changedCells
  bid : ∀ id slot, slot < 3 → bidCell base id slot ∉ changedCells

private theorem write_frame {memory stored : Memory} {result : Clearing}
    (success : writeFinalization memory result = some stored)
    {cell : Word} (apart : cell ∉ changedCells) : stored cell = memory cell := by
  simp only [changedCells, List.mem_cons, List.not_mem_nil, or_false, not_or] at apart
  obtain ⟨a7, a9, a10, a11, a12, a13, a14⟩ := apart
  unfold writeFinalization at success
  split at success
  · cases success
    simp [markFinalized, writeClearing, writeField, setWord, a9, a10, a11, a12, a13, a14]
  · obtain ⟨_, _, success⟩ := Option.bind_eq_some_iff.mp success
    cases success
    simp [withdrawnField, markFinalized, writeClearing, writeField, setWord, a7, a9, a10, a11, a12, a13, a14]

private theorem stored_scalars {memory stored : Memory} {result : Clearing}
    (success : writeFinalization memory result = some stored) (fits : Fits result) :
    (readScalars stored).finalized = true ∧ (readScalars stored).clearing = result := by
  let marked := markFinalized (writeClearing memory result)
  have readMarked : ∀ cell : Word, cell ≠ 7#256 → stored cell = marked cell := by
    intro cell apart
    unfold writeFinalization at success
    split at success
    · cases success
      rfl
    · obtain ⟨_, _, success⟩ := Option.bind_eq_some_iff.mp success
      cases success
      simp [withdrawnField, setWord, apart, marked]
  obtain ⟨rate, fill, raised, sold⟩ := fits
  cases result with
  | mk r f c s limit =>
    change decide (readField finalizedField (stored 9) ≠ 0) = true ∧
      (⟨(stored 10).toNat, (stored 11).toNat, (stored 12).toNat,
        (stored 13).toNat, decide (readField limitField (stored 14) ≠ 0)⟩ : Clearing) =
        ⟨r, f, c, s, limit⟩
    rw [readMarked 9 (by decide), readMarked 10 (by decide), readMarked 11 (by decide),
      readMarked 12 (by decide), readMarked 13 (by decide), readMarked 14 (by decide)]
    have packed (word : Word) (byte : BitVec finalizedField.width) :
        readField finalizedField (replaceField finalizedField word byte) = byte := by
      apply BitVec.eq_of_getLsbD_eq
      intro bit bound
      rw [readField, BitVec.getLsbD_extractLsb']
      have inWord : finalizedField.offset + bit < 256 := by
        dsimp [finalizedField] at *
        omega
      rw [replace_bit _ _ _ _ inWord]
      simp [finalizedField] at bound ⊢
      simp [bound]
    have limitPacked (word : Word) (byte : BitVec limitField.width) :
        readField limitField (replaceField limitField word byte) = byte := packed word byte
    cases limit <;>
      simp [marked, markFinalized, writeClearing, writeField, setWord, packed, limitPacked,
        BitVec.toNat_ofNat, Nat.mod_eq_of_lt, rate, fill, raised, sold] <;> decide

private theorem prefix_frame {base : MappingBase} {memory stored : Memory} {result : Clearing}
    (apart : MappingApart base) (success : writeFinalization memory result = some stored)
    (target id : Id) (fuel lots : Nat) :
    BidPrefix.run base stored target fuel id lots = BidPrefix.run base memory target fuel id lots := by
  have node (i : Id) : decodeNode base stored i = decodeNode base memory i := by
    unfold decodeNode
    rw [write_frame success (apart.node i 0 (by decide)),
      write_frame success (apart.node i 1 (by decide)),
      write_frame success (apart.node i 2 (by decide))]
  have limits (i : Id) : price base stored i = price base memory i := by
    dsimp only [price, BidPrefix.bidMinimumField]
    rw [write_frame success (apart.bid i 2 (by decide))]
  have sizes (i : Id) : bidWeight base stored i = bidWeight base memory i := by
    dsimp only [bidWeight, bidLots]
    rw [write_frame success (apart.bid i 1 (by decide))]
  induction fuel generalizing id lots with
  | zero => rfl
  | succ fuel ih =>
    have same (i : Id) :
        BidPrefix.run base stored target fuel i = BidPrefix.run base memory target fuel i :=
      funext (ih i)
    simp only [BidPrefix.run, leftId, rightId, rawLots, node, limits, sizes, same]

/-- Invert a successful opened engine close and derive its finalized getter,
    preserved raw bid row, and preserved prefix traversal. -/
theorem successful_readback {base : MappingBase} {before after : Memory}
    {sender controller now : Nat} {eligible : Bool} {quoteFloor : Word} {result : Clearing}
    (apart : MappingApart base)
    (success : run base before sender controller now eligible quoteFloor = some (result, after)) :
    preview base before eligible quoteFloor = some result ∧
    (readScalars after).finalized = true ∧ (readScalars after).clearing = result ∧
    (∀ cap floor fuel, previewFinalization base after cap floor fuel = some result) ∧
    (∀ bid slot, slot < 3 → after (bidCell base bid slot) = before (bidCell base bid slot)) ∧
    (∀ bid fuel, BidPrefix.run base after bid fuel (rootId after) 0 =
      BidPrefix.run base before bid fuel (rootId before) 0) := by
  obtain ⟨fresh, _, read, written⟩ := run_steps success
  obtain ⟨flag, clearing⟩ := stored_scalars written (preview_fits fresh read)
  refine ⟨read, flag, clearing, ?_, ?_, ?_⟩
  · intro cap floor fuel
    rw [finalized_readback _ _ _ _ _ flag, clearing]
  · exact fun bid slot bound => write_frame written (apart.bid bid slot bound)
  · intro bid fuel
    have root : rootId after = rootId before := by
      dsimp only [rootId, BidPrefix.rootField]
      rw [write_frame written (by decide : 18#256 ∉ changedCells)]
    rw [root, prefix_frame apart written]

def bidOwner (base : MappingBase) (memory : Memory) (bid : Id) : Nat :=
  (readField bidderField (memory (bidCell base bid bidderField.slot))).toNat

/-- The bidder and lot count projected by the finalized controller position.
    This computes the two projected fields of a successful previewBid. -/
def position (base : MappingBase) (memory : Memory) (bid : Id) : Option (Nat × Nat) := do
  let view := readScalars memory
  let owner := bidOwner base memory bid
  if !view.finalized || owner == 0 then none
  else
    let ahead ← BidPrefix.run base memory bid 137 (rootId memory) 0
    return (owner, min (ahead + bidWeight base memory bid) view.clearing.filledLots -
      min ahead view.clearing.filledLots)

open Lifecycle in
/-- Feed the successful engine write and its subsequent readback into the
    opening-quote, refund and finalized-position proof. -/
theorem quote_refund_then_position (target : Target)
    (base : MappingBase) (opening closing : Memory) (bidId : Id)
    (key : bidId.toNat = target.entry.1) (s : OpenState) (later : Auction)
    (history : Extension genesis s.book) (extension : Extension s.book later)
    (member : target.entry ∈ s.book.root.erase.entries)
    (openingRep : BidPrefix.Represents base opening (rootId opening) s.book.root.erase)
    (closingRep : BidPrefix.Represents base closing (rootId closing) later.root.erase)
    (existsBid : target.owner ≠ 0) (unsettled : s.settled = false)
    (setup : FreshSetup closing) (authority controller : Nat) (apart : MappingApart base)
    (owner : bidOwner base closing bidId = target.owner)
    (size : bidWeight base closing bidId = target.entry.2.2) :
    let terms := termsAt closing authority
    ∃ ahead,
      BidPrefix.run base opening bidId 137 (rootId opening) 0 = some ahead ∧
      (0 < earlyQuote terms target false s.settled ahead ↔
        closeFill s.book.root target.entry ahead terms.cap terms.inventory 0 = 0) ∧
      (∀ cap floor : Nat, cap ≤ terms.cap →
        closeFill s.book.root target.entry ahead terms.cap terms.inventory 0 = 0 →
        ∃ next, BidPrefix.run base closing bidId 137 (rootId closing) 0 = some next ∧
          closeFill later.root target.entry next cap terms.inventory floor = 0) ∧
      ∀ (paid : OpenState) (stored : Memory) (result : Clearing)
        (bidder recipient amount now : Nat) (eligible : Bool) (quoteFloor : Word),
        refund terms target s bidder recipient ahead = some (amount, paid) →
        run base closing controller controller now eligible quoteFloor = some (result, stored) →
        ∃ closed,
          finalize terms (paid.withBook later) authority now eligible quoteFloor.toNat
            result.filledLots = some closed ∧
          amount = target.entry.2.2 * terms.lotValue ∧
          paid.book = s.book ∧ closed.prior.settled = true ∧
          (readScalars stored).clearing.filledLots = closed.recordedLots ∧
          closed.recordedLots = closeCount later.root (closeCap terms eligible) terms.inventory
            (closeFloor eligible quoteFloor.toNat) ∧
          position base stored bidId = some (bidder, 0) := by
  obtain ⟨ahead, next, openingRead, closingRead, quote, persists, lifecycle⟩ :=
    ClosingRead.quote_refund_then_position target base opening closing bidId key s later
      history extension member openingRep closingRep existsBid unsettled setup authority
  refine ⟨ahead, openingRead, quote, fun cap floor bound zero =>
    ⟨next, closingRead, persists cap floor bound zero⟩, ?_⟩
  intro paid stored result bidder recipient amount now eligible quoteFloor refunded executed
  let terms := termsAt closing authority
  obtain ⟨fresh, deadline, read, _⟩ := run_steps executed
  obtain ⟨_, flag, clearing, _, bidFrame, prefixFrame⟩ := successful_readback apart executed
  have aligned : closeFloor eligible quoteFloor.toNat % terms.grid = 0 := by
    rw [← floorWord_nat]
    exact preview_aligned fresh read
  let closed : ClosedState := ⟨paid.withBook later,
    if closeCap terms eligible = 0 then 0 else result.filledLots⟩
  have finalized :
      finalize terms (paid.withBook later) authority now eligible quoteFloor.toNat
        result.filledLots = some closed := by
    have deadlineReached : terms.deadline ≤ now := deadline
    change (if authority = terms.authority ∧ terms.deadline ≤ now ∧
        closeCap terms eligible ≤ terms.cap ∧ closeFloor eligible quoteFloor.toNat % terms.grid = 0
      then some closed else none) = some closed
    have isAuthority : authority = terms.authority := rfl
    simp [isAuthority, deadlineReached, closeCap_le, aligned]
  obtain ⟨actual, readActual, recorded, full, paidBook, settled, count, positionRead⟩ :=
    lifecycle paid closed bidder recipient amount authority now eligible quoteFloor refunded
      (by simpa only [read] using! finalized)
  have same := Option.some.inj (readActual.symm.trans read)
  subst actual
  have storedOwner : bidOwner base stored bidId = target.owner := by
    simpa only [bidOwner, bidderField, bidFrame bidId 0 (by decide)] using owner
  have storedSize : bidWeight base stored bidId = target.entry.2.2 := by
    rw [← size]
    unfold bidWeight
    rw [bidFrame bidId bidLots.slot (by decide)]
  refine ⟨closed, finalized, full, paidBook, settled, by rw [clearing, recorded], count, ?_⟩
  rw [position]
  simp [flag, storedOwner, existsBid, prefixFrame bidId 137, closingRead, storedSize, clearing]
  simpa [bidPosition, existsBid, recorded] using positionRead

end Inv54.Finalization

#print axioms Inv54.Finalization.successful_readback
#print axioms Inv54.Finalization.quote_refund_then_position
