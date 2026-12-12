import Inv54CommittedHistory

set_option autoImplicit false

namespace Inv54.QuoteCut

open Inv51 Inv51.Storage Inv54.Lifecycle
open Inv18.PublicHistory Inv18.PublicView
open Inv54.CommittedHistory
open Inv54.ClosingRead (FreshSetup)
open Inv54.BidPrefix (rootId leftId rightId)

structure StartArgs where
  deadline : Word
  lot : Word
  target : Word
  inventory : Word
  grid : Word

def StartArgs.terms (args : StartArgs) (auction : AuctionBinding) : Terms :=
  ⟨args.deadline.toNat, args.lot.toNat, args.target.toNat, args.inventory.toNat,
    args.grid.toNat, auction.controller.toNat⟩

/-- Arithmetic on the successful open path: subtraction is guarded by the
    timestamp comparison, and the engine's remainder needs a nonzero grid. -/
def startChecks (args : StartArgs) (time : Word) : Prop :=
  time.toNat < args.deadline.toNat ∧ 86400 ≤ args.deadline.toNat - time.toNat ∧
  0 < args.lot.toNat ∧ args.target.toNat ≤ (2^128 - 1) / args.lot.toNat ∧ args.grid.toNat ≠ 0

def fullId (id : Id) : Word := id.zeroExtend 256

def fullOwner (base : MappingBase) (memory : Memory) (key : Word) : BitVec 160 :=
  readField ownerField (memory (base key (BitVec.ofNat 256 bidsSlot)))

@[simp] theorem fullOwner_key (base : MappingBase) (memory : Memory) (id : Id) :
    fullOwner base memory (fullId id) = (readBid base memory id).owner := by
  simp [fullOwner, fullId, readBid, bidField, bidCell, ownerField]

structure Cut where
  occurrence : Nat
  memory : Memory
  book : Auction
  refunds : List Entry

/-- All receipts concern the same deployed pair. An implementation of this
    interface must authenticate calls, return data and enclosing commits. -/
structure Receipts where
  opened : AuctionBinding → Word → StartArgs → Memory → Prop
  submitted : AuctionBinding → Nat → Memory → Memory →
    BitVec 160 → Nat → Word → Word → Word → Word → Prop
  refunded : AuctionBinding → Nat → Memory → Memory →
    Word → BitVec 160 → BitVec 160 → Nat → Prop
  readQuote : AuctionBinding → Nat → Memory → Word → Prop

structure Opening (receipts : Receipts) (auction : AuctionBinding) (base : MappingBase)
    (args : StartArgs) (memory : Memory) (key : Word) : Prop where
  receipt : ∃ time, receipts.opened auction time args memory ∧ startChecks args time
  snapshot : Snapshot (args.terms auction) base memory genesis
  emptyOwner : fullOwner base memory key = 0

structure Context where
  receipts : Receipts
  auction : AuctionBinding
  base : MappingBase
  args : StartArgs
  forkTime : ForkTimeReads
  paid : CommittedRefunds

def Context.terms (ctx : Context) : Terms := ctx.args.terms ctx.auction

/-- A chronological slice of projected, committed mutations. The observation
    index advances once per included writer and is shared by the read receipt. -/
inductive Segment (ctx : Context) (key : Word) (first : Cut) : Cut → Prop
  | refl : Segment ctx key first first
  | submit {cut : Cut} {after : Memory} {next : Auction}
      {caller : BitVec 160} {time : Nat} {lots minimum balance : Word} {id : Id} {writes : BidWrites} :
      Segment ctx key first cut →
      ctx.receipts.submitted ctx.auction cut.occurrence cut.memory after caller time lots minimum balance (fullId id) →
      Snapshot ctx.terms ctx.base after next →
      ControllerAdmission ctx.auction ctx.forkTime cut.occurrence minimum →
      Submission ctx.base cut.memory after cut.book next caller time lots minimum balance id writes →
      (key ≠ fullId id → fullOwner ctx.base after key = fullOwner ctx.base cut.memory key) →
      Segment ctx key first ⟨cut.occurrence + 1, after, next, cut.refunds⟩
  | refund {cut : Cut} {after : Memory}
      {id : Id} {caller recipient : BitVec 160} {writes : RefundWrites} :
      Segment ctx key first cut →
      ctx.receipts.refunded ctx.auction cut.occurrence cut.memory after (fullId id) caller recipient writes.amount →
      Snapshot ctx.terms ctx.base after cut.book →
      leftId ctx.base cut.memory 0 = 0 → rightId ctx.base cut.memory 0 = 0 →
      Payment ctx.auction ctx.base ctx.paid cut.occurrence cut.memory after id caller recipient writes →
      (fullOwner ctx.base after key = fullOwner ctx.base cut.memory key) →
      Segment ctx key first ⟨cut.occurrence + 1, after, cut.book,
        ((readBid ctx.base cut.memory id).target id).entry :: cut.refunds⟩

def genesisCut (memory : Memory) : Cut := ⟨0, memory, genesis, []⟩

theorem Segment.continuation {ctx : Context} {first last : Cut} {key : Word} (run : Segment ctx key first last) :
    Continuation ctx.terms ctx.auction ctx.base ctx.forkTime ctx.paid
      first.occurrence first.memory first.book first.refunds last.occurrence last.memory last.book last.refunds := by
  induction run with
  | refl => exact .refl
  | submit _ _ snapshot guards step _ ih => exact .submit ih snapshot guards step
  | refund _ _ snapshot left right step _ ih => exact .refundBid ih snapshot left right step

def ReturnedBefore (ctx : Context) (last : Nat) (key : Word) : Prop :=
  ∃ occurrence before after caller time lots minimum balance,
    occurrence < last ∧
    ctx.receipts.submitted ctx.auction occurrence before after caller time lots minimum balance key

theorem ReturnedBefore.next {ctx : Context} {last : Nat} {key : Word}
    (returned : ReturnedBefore ctx last key) : ReturnedBefore ctx (last + 1) key := by
  obtain ⟨index, before, after, caller, time, lots, minimum, balance, earlier, receipt⟩ := returned
  exact ⟨index, before, after, caller, time, lots, minimum, balance, by omega, receipt⟩

/-- Recover the admitted engine return key from a nonzero owner at the full
    calldata key, without truncating the calldata to select a row. -/
theorem Segment.origin {ctx : Context} {memory : Memory} {last : Cut} {key : Word}
    (opening : Opening ctx.receipts ctx.auction ctx.base ctx.args memory key)
    (run : Segment ctx key (genesisCut memory) last) :
    Trace ctx.terms ctx.auction ctx.base ctx.forkTime ctx.paid
      last.occurrence last.memory last.book last.refunds ∧
    (fullOwner ctx.base last.memory key ≠ 0 → ∃ id,
      key = fullId id ∧ ReturnedBefore ctx last.occurrence key ∧ BidOrigin ctx.terms ctx.auction ctx.base ctx.forkTime ctx.paid
        id last.occurrence last.memory last.book last.refunds) := by
  induction run with
  | refl =>
    exact ⟨.start opening.snapshot, fun existsRow => False.elim (existsRow opening.emptyOwner)⟩
  | @submit cut after next caller time lots minimum balance newId writes _ receipt snapshot guards step frame ih =>
    refine ⟨.submit ih.1 snapshot guards step, ?_⟩
    intro existsRow
    by_cases same : key = fullId newId
    · exact ⟨newId, same,
        ⟨cut.occurrence, cut.memory, after, caller, time, lots, minimum, balance, Nat.lt_succ_self _, same ▸ receipt⟩,
        .admitted ih.1 snapshot guards step .refl⟩
    · obtain ⟨id, eq, returned, origin⟩ := ih.2 (fun zero => existsRow ((frame same).trans zero))
      refine ⟨id, eq, returned.next, ?_⟩
      cases origin with
      | admitted trace admitted guarded submission through =>
        exact .admitted trace admitted guarded submission (.submit through snapshot guards step)
  | refund _ _ snapshot left right step frame ih =>
    refine ⟨.refundBid ih.1 snapshot left right step, ?_⟩
    intro existsRow
    obtain ⟨id, eq, returned, origin⟩ := ih.2 (fun zero => existsRow (frame.trans zero))
    refine ⟨id, eq, returned.next, ?_⟩
    cases origin with
    | admitted trace admitted guarded submission through =>
      exact .admitted trace admitted guarded submission (.refundBid through snapshot left right step)

theorem Opening.setup {ctx : Context} {memory : Memory} {cut : Cut} {key : Word}
    (opening : Opening ctx.receipts ctx.auction ctx.base ctx.args memory key)
    (snapshot : Snapshot ctx.terms ctx.base cut.memory cut.book) : FreshSetup cut.memory := by
  obtain ⟨_, _, before, _, lot, bound, grid⟩ := opening.receipt
  have started : ctx.terms.deadline ≠ 0 := by
    change ctx.args.deadline.toNat ≠ 0
    omega
  exact ⟨snapshot.fresh, snapshot.termsMatch.deadline ▸ started, snapshot.termsMatch.grid ▸ grid,
    snapshot.termsMatch.lotValue ▸ lot, by
      rw [snapshot.termsMatch.cap, snapshot.termsMatch.lotValue]
      exact bound⟩

private theorem preview_count {ctx : Context} {cut : Cut}
    (trace : Trace ctx.terms ctx.auction ctx.base ctx.forkTime ctx.paid
      cut.occurrence cut.memory cut.book cut.refunds)
    (setup : FreshSetup cut.memory) (cap floor : Word) (smaller : cap.toNat ≤ ctx.terms.cap)
    (aligned : floor.toNat % ctx.terms.grid = 0) :
    ∃ preview, previewFinalization ctx.base cut.memory cap floor 138 = some preview ∧
      preview.filledLots = closeCount cut.book.root cap.toNat ctx.terms.inventory floor.toNat := by
  obtain ⟨snapshot, history, _, _⟩ := trace.history
  have height := (Inv51.catalogue (Inv18.Book.StorageRows.admission_facts history.admissions).1).2.2
  have cash := (Nat.le_div_iff_mul_le setup.lotPositive).mp setup.targetBound
  obtain ⟨read, feasible, _⟩ := represented_preview history.admissions snapshot.tree cap floor 138
    setup.fresh setup.started (snapshot.termsMatch.cap ▸ smaller) setup.grid
    (snapshot.termsMatch.grid ▸ aligned) (Nat.lt_of_le_of_lt cash (by decide)) (by omega)
  refine ⟨_, read, ?_⟩
  simp only [expected_fill, snapshot.termsMatch.inventory]
  unfold closeCount
  split
  · rename_i zero
    have capBound := feasible.2.1
    rw [zero, snapshot.termsMatch.inventory] at capBound
    rw [zero]
    exact Nat.eq_zero_of_le_zero capBound
  · rfl

/-- Both literal clauses at a read of an existing unsettled bid, followed by
    any committed extension on the same book. The second conjunct gives both
    the mathematical comparison and every grid-aligned packed preview. -/
theorem catalogue {ctx : Context} {memory : Memory} {atQuote later : Cut} {calldata : Word}
    (opening : Opening ctx.receipts ctx.auction ctx.base ctx.args memory calldata)
    (prior : Segment ctx calldata (genesisCut memory) atQuote)
    (read : ctx.receipts.readQuote ctx.auction atQuote.occurrence atQuote.memory calldata)
    (suffix : Segment ctx calldata atQuote later)
    (existing : fullOwner ctx.base atQuote.memory calldata ≠ 0)
    (unsettled : readField settledField
      (atQuote.memory (ctx.base calldata (BitVec.ofNat 256 bidsSlot))) = 0) :
    ∃ id amount preview lots ahead,
      ctx.receipts.readQuote ctx.auction atQuote.occurrence atQuote.memory calldata ∧
      calldata = fullId id ∧ ReturnedBefore ctx atQuote.occurrence calldata ∧
      (readBid ctx.base later.memory id).target id = (readBid ctx.base atQuote.memory id).target id ∧
      quoteAt ctx.base atQuote.memory id = some amount ∧
      previewFinalization ctx.base atQuote.memory (readScalars atQuote.memory).targetLots 0 138 = some preview ∧
      fillAt ctx.base atQuote.memory id preview = some lots ∧
      (0 < amount ↔ lots = 0) ∧
      Inv54.BidPrefix.run ctx.base later.memory id 137 (rootId later.memory) 0 = some ahead ∧
      (∀ cap floor : Nat, cap ≤ ctx.terms.cap → lots = 0 →
        min (ahead + bidWeight ctx.base later.memory id) (closeCount later.book.root cap ctx.terms.inventory floor) -
          min ahead (closeCount later.book.root cap ctx.terms.inventory floor) = 0) ∧
      (∀ cap floor : Word, cap.toNat ≤ ctx.terms.cap → floor.toNat % ctx.terms.grid = 0 → lots = 0 →
        ∃ result, previewFinalization ctx.base later.memory cap floor 138 = some result ∧
          fillAt ctx.base later.memory id result = some 0) := by
  obtain ⟨trace, recover⟩ := prior.origin opening
  obtain ⟨id, key, returned, origin⟩ := recover existing
  have owner : (readBid ctx.base atQuote.memory id).owner ≠ 0 := by simpa [key] using existing
  have freshBid : (readBid ctx.base atQuote.memory id).settled = false := by
    rw [key] at unsettled
    simp [readBid, bidField, bidCell, fullId, settledField] at unsettled ⊢
    simp [unsettled]
  obtain ⟨laterTrace, same, amount, preview, lots, ahead, quote, initialRead, fill, iffQuote, rank, excludes⟩ :=
    Inv54.CommittedHistory.catalogue origin suffix.continuation owner freshBid (opening.setup trace.history.1)
  refine ⟨id, amount, preview, lots, ahead, read, key, returned, same, quote, initialRead, fill, iffQuote, rank, excludes, ?_⟩
  intro cap floor smaller aligned zero
  obtain ⟨result, value, count⟩ := preview_count laterTrace (opening.setup laterTrace.history.1) cap floor smaller aligned
  refine ⟨result, value, ?_⟩
  rw [fillAt, rank]
  change some (min (ahead + bidWeight ctx.base later.memory id) result.filledLots -
    min ahead result.filledLots) = some 0
  rw [count, excludes _ _ smaller zero]

end Inv54.QuoteCut

#print axioms Inv54.QuoteCut.Segment.continuation
#print axioms Inv54.QuoteCut.Segment.origin
#print axioms Inv54.QuoteCut.Opening.setup
#print axioms Inv54.QuoteCut.catalogue
