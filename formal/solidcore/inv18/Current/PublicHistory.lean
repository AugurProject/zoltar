import Eligible

set_option autoImplicit false

namespace Inv18.PublicHistory

open Inv51 Inv51.Storage Inv54 Inv54.Lifecycle Inv18.Eligible
open Inv18.PublicView (Bound readScalars previewFinalization)
open Inv54.BidPrefix (Represents rootId rawLots leftId rightId price add256)

def countField : Field := ⟨11, 0, 256⟩
def depositedField : Field := ⟨10, 0, 256⟩
def maximumField : Field := ⟨9, 0, 256⟩
def floorField : Field := ⟨8, 0, 256⟩
def ownerField : Field := ⟨0, 0, 160⟩
def settledField : Field := ⟨0, 160, 8⟩
def claimedField : Field := ⟨0, 168, 8⟩

def scalar (memory : Memory) (field : Field) : Nat :=
  (readField field (memory (BitVec.ofNat 256 field.slot))).toNat

def bidField (base : MappingBase) (memory : Memory) (id : Id) (field : Field) :
    BitVec field.width :=
  readField field (memory (bidCell base id field.slot))

structure BidRow where
  owner : BitVec 160
  settled : Bool
  claimed : Bool
  lots : Nat
  minimum : Nat

def readBid (base : MappingBase) (memory : Memory) (id : Id) : BidRow :=
  ⟨bidField base memory id ownerField, bidField base memory id settledField != 0,
    bidField base memory id claimedField != 0, bidWeight base memory id, price base memory id⟩

def BidRow.target (row : BidRow) (id : Id) : Target :=
  ⟨(id.toNat, row.minimum, row.lots), row.owner.toNat⟩

/-- _pricePrefix includes every existing bid at the candidate's price.
    Each addition is checked, and fuel includes the test at cursor zero. -/
def pricePrefix (base : MappingBase) (memory : Memory) (minimum : Nat) :
    Nat → Id → Nat → Option Nat
  | 0, _, _ => none
  | fuel + 1, id, lots =>
    if id = 0 then some lots
    else if price base memory id ≤ minimum then
      (add256 (rawLots base memory (leftId base memory id)) (bidWeight base memory id)).bind
        (fun extra => (add256 lots extra).bind
          (pricePrefix base memory minimum fuel (rightId base memory id)))
    else pricePrefix base memory minimum fuel (leftId base memory id) lots

structure BidWrites where
  count : Nat
  deposited : Nat
  row : BidRow

/-- Successful auction guards in source order through the counter and Bid initializer.
    The caller is `msg.sender`. The collateral pull and capital registration follow
    the tree insertion and do not affect these writes. -/
def submitWrites (base : MappingBase) (bound : Bound) (memory : Memory) (caller : BitVec 160)
    (now : Nat) (lots minimum : Word) : Option BidWrites :=
  let s := readScalars bound memory
  let n := lots.toNat
  let p := minimum.toNat
  let deposit := n * s.lotAttoEth.toNat
  let deposited := scalar memory depositedField
  let count := scalar memory countField
  if scalar memory floorField ≤ p ∧ s.opened ∧ now < s.closesAt.toNat ∧
      0 < s.lotAttoEth.toNat ∧ 0 < n ∧ n ≤ lotLimit / s.lotAttoEth.toNat ∧
      deposited ≤ lotLimit ∧ deposit ≤ lotLimit - deposited ∧
      0 < p ∧ s.repGrid.toNat ≠ 0 ∧ p % s.repGrid.toNat = 0 ∧
      p ≤ scalar memory maximumField then
    (pricePrefix base memory p 138 (rootId memory) 0).bind fun ahead =>
      if ahead < min s.targetLots.toNat (s.inventoryAttoRep.toNat / p) ∧ count < bidLimit then
        some ⟨count + 1, deposited + deposit, ⟨caller, false, false, n, p⟩⟩
      else none
  else none

theorem submitWrites_facts {base : MappingBase} {bound : Bound} {memory : Memory} {caller : BitVec 160}
    {now : Nat} {lots minimum : Word} {writes : BidWrites}
    (success : submitWrites base bound memory caller now lots minimum = some writes) :
    writes.count = scalar memory countField + 1 ∧ writes.count ≤ bidLimit ∧
    writes.row = ⟨caller, false, false, lots.toNat, minimum.toNat⟩ ∧
    0 < writes.row.lots ∧ 0 < writes.row.minimum ∧
    scalar memory floorField ≤ writes.row.minimum ∧
    ∃ ahead, pricePrefix base memory writes.row.minimum 138 (rootId memory) 0 = some ahead ∧
      ahead < min (readScalars bound memory).targetLots.toNat
        ((readScalars bound memory).inventoryAttoRep.toNat / writes.row.minimum) := by
  dsimp only [submitWrites] at success
  split at success
  · rename_i checks
    cases prefixResult : pricePrefix base memory minimum.toNat 138 (rootId memory) 0 with
    | none => simp [prefixResult] at success
    | some ahead =>
      simp only [prefixResult, Option.bind_some] at success
      split at success
      · rename_i admitted
        cases success
        exact ⟨rfl, admitted.2, rfl, checks.2.2.2.2.1, checks.2.2.2.2.2.2.2.2.1, checks.1,
          ahead, prefixResult, admitted.1⟩
      · cases success
  · cases success

structure RefundWrites where
  amount : Nat

/-- Open branch of refundBid through the checked refund amount.
    Completion also requires the settled store and Collateral.send. -/
def refundWrites (base : MappingBase) (bound : Bound) (memory : Memory) (id : Id)
    (caller recipient : BitVec 160) : Option RefundWrites :=
  let row := readBid base memory id
  let s := readScalars bound memory
  if row.owner = caller ∧ row.settled = false ∧ recipient ≠ 0 ∧
      s.finalized = false ∧ row.owner ≠ 0 ∧ 0 < row.minimum then
    (Inv54.BidPrefix.run base memory id 137 (rootId memory) 0).bind fun ahead =>
      let amount := row.lots * s.lotAttoEth.toNat
      if min s.targetLots.toNat (s.inventoryAttoRep.toNat / row.minimum) ≤ ahead ∧
          0 < amount ∧ amount < 2^256 then
        some ⟨amount⟩
      else none
  else none

theorem refundWrites_facts {terms : Terms} {base : MappingBase} {bound : Bound} {memory : Memory}
    {id : Id} {caller recipient : BitVec 160} {writes : RefundWrites} (book : Auction)
    (scalars : MatchesTerms terms bound memory)
    (success : refundWrites base bound memory id caller recipient = some writes) :
    let row := readBid base memory id
    row.owner ≠ 0 ∧ row.settled = false ∧ ∃ ahead,
      Inv54.BidPrefix.run base memory id 137 (rootId memory) 0 = some ahead ∧
      refund terms (row.target id) ⟨book, false⟩ caller.toNat recipient.toNat ahead =
        some (writes.amount, ⟨book, true⟩) := by
  dsimp only [refundWrites] at success
  split at success
  · rename_i checks
    cases prefixResult : Inv54.BidPrefix.run base memory id 137 (rootId memory) 0 with
    | none => simp [prefixResult] at success
    | some ahead =>
      simp only [prefixResult, Option.bind_some] at success
      split at success
      · rename_i excluded
        cases success
        have callerNonzero : caller.toNat ≠ 0 := by
          intro zero
          apply checks.2.2.2.2.1
          rw [checks.1]
          exact BitVec.toNat_inj.mp zero
        have recipientNonzero : recipient.toNat ≠ 0 :=
          fun zero => checks.2.2.1 (BitVec.toNat_inj.mp zero)
        rw [scalars.cap, scalars.inventory, scalars.lotValue] at excluded
        refine ⟨checks.2.2.2.2.1, checks.2.1, ahead, rfl, ?_⟩
        simp [refund, earlyQuote, BidRow.target, checks.1, callerNonzero, recipientNonzero,
          Nat.not_lt.mpr excluded.1, Nat.ne_of_gt excluded.2.1, scalars.lotValue]
      · cases success
  · cases success

/-- The prefixResult traversal can terminate successfully only at its target.
    Representation identifies the bid at that cursor with the actual row. -/
private theorem prefix_member {base : MappingBase} {memory : Memory} {target : Id}
    (nonzero : target ≠ 0)
    (zeroLeft : leftId base memory 0 = 0) (zeroRight : rightId base memory 0 = 0) (tree : Tree) (cursor : Id) (fuel lots ahead : Nat)
    (represented : Represents base memory cursor tree)
    (success : Inv54.BidPrefix.run base memory target fuel cursor lots = some ahead) :
    ((readBid base memory target).target target).entry ∈ tree.entries := by
  induction fuel generalizing tree cursor lots with
  | zero => simp [Inv54.BidPrefix.run] at success
  | succ fuel ih =>
    rw [Inv54.BidPrefix.run] at success
    split at success
    · rename_i same
      subst cursor
      cases tree with
      | empty => exact False.elim (nonzero represented.1)
      | node id p n left right =>
        obtain ⟨_, key, minimum, weight, _, _, _⟩ := represented
        simp [readBid, BidRow.target, Tree.entries, key, minimum, weight]
    · cases tree with
      | empty =>
        have leftLoop : leftId base memory cursor = cursor := by rw [represented.1, zeroLeft]
        have rightLoop : rightId base memory cursor = cursor := by rw [represented.1, zeroRight]
        split at success
        · exact ih .empty cursor _ represented (leftLoop ▸ success)
        · cases extra : add256 (rawLots base memory (leftId base memory cursor))
              (bidWeight base memory cursor) with
          | none => simp [extra] at success
          | some delta =>
            cases sum : add256 lots delta with
            | none => simp [extra, sum] at success
            | some total =>
              simp only [extra, sum, Option.bind_some, rightLoop] at success
              exact ih .empty cursor total represented success
      | node id p n left right =>
        obtain ⟨_, _, _, _, _, leftRep, rightRep⟩ := represented
        split at success
        · exact List.mem_append_left _ (List.mem_append_left _ (ih left _ _ leftRep success))
        · cases extra : add256 (rawLots base memory (leftId base memory cursor))
              (bidWeight base memory cursor) with
          | none => simp [extra] at success
          | some delta =>
            cases sum : add256 lots delta with
            | none => simp [extra, sum] at success
            | some total =>
              simp only [extra, sum, Option.bind_some] at success
              exact List.mem_append_right _ (ih right _ _ rightRep success)

structure Snapshot (terms : Terms) (base : MappingBase) (bound : Bound) (memory : Memory) (book : Auction) : Prop where
  tree : Represents base memory (rootId memory) book.root.erase
  count : scalar memory countField = book.bidCount
  termsMatch : MatchesTerms terms bound memory
  fresh : (readScalars bound memory).finalized = false
  zeroOwner : (readBid base memory 0).owner = 0

/-- The auction clone: committed refund transfers are identified by its address. -/
structure AuctionBinding where
  auction : BitVec 160

/-- Boundary for a completed submission. Tree writes are projected to
    Stored.insert; the counter and Bid initializer have separate readbacks. -/
structure Submission (base : MappingBase) (bound : Bound) (before after : Memory) (book next : Auction)
    (caller : BitVec 160) (now : Nat) (lots minimum : Word)
    (id : Id) (writes : BidWrites) : Prop where
  success : submitWrites base bound before caller now lots minimum = some writes
  key : id.toNat = writes.count
  countWrite : scalar after countField = writes.count
  depositWrite : scalar after depositedField = writes.deposited
  rowWrite : readBid base after id = writes.row
  insert : next.root = book.root.insert ((readBid base after id).target id).entry
  cacheFits : next.root.lots ≤ lotLimit
  ownerFrame : ∀ other, other ≠ id → (readBid base after other).owner = (readBid base before other).owner
  settledFrame : ∀ other, other ≠ id → (readBid base after other).settled = (readBid base before other).settled

theorem Submission.admitted {terms : Terms} {base : MappingBase} {bound : Bound} {before after : Memory}
    {book next : Auction} {caller : BitVec 160} {now : Nat} {lots minimum : Word}
    {id : Id} {writes : BidWrites}
    (step : Submission base bound before after book next caller now lots minimum id writes)
    (opening : Snapshot terms base bound before book) (closing : Snapshot terms base bound after next) :
    let row := readBid base after id
    id.toNat = book.bidCount + 1 ∧ row.minimum = minimum.toNat ∧ row.lots = lots.toNat ∧
    0 < row.minimum ∧ book.submit row.minimum row.lots = some next := by
  obtain ⟨count, fits, row, lotsPos, pricePos, _⟩ := submitWrites_facts step.success
  have key := step.key.trans (count.trans (congrArg (· + 1) opening.count))
  have nextCount := closing.count.symm.trans (step.countWrite.trans step.key.symm)
  have oldFits : book.bidCount < bidLimit := by
    have bound := key ▸ (step.key.symm ▸ fits)
    exact Nat.lt_of_succ_le bound
  have rowLots : 0 < (readBid base after id).lots := by rwa [step.rowWrite]
  refine ⟨key, by rw [step.rowWrite, row], by rw [step.rowWrite, row],
    by rwa [step.rowWrite], ?_⟩
  have inserted := step.insert
  simp only [BidRow.target, key] at inserted
  have bound := step.cacheFits
  rw [inserted] at bound
  simp only [Auction.submit, ite_eq_left (And.intro oldFits (And.intro rowLots bound)), Option.some.injEq]
  cases next
  congr
  · exact (nextCount.trans key).symm
  · exact inserted.symm

/-- A committed Collateral.send from a refundBid, identified by its public
    operation occurrence and full bid ID as well as its transfer arguments. -/
structure RefundPayout where
  occurrence : Nat
  id : Id
  recipient : BitVec 160
  amount : Nat
  deriving DecidableEq

abbrev CommittedRefunds := AuctionBinding → RefundPayout → Prop

structure Payment (auction : AuctionBinding) (base : MappingBase) (bound : Bound) (paid : CommittedRefunds)
    (occurrence : Nat) (before after : Memory) (id : Id) (caller recipient : BitVec 160)
    (writes : RefundWrites) : Prop where
  success : refundWrites base bound before id caller recipient = some writes
  settledWrite : (readBid base after id).settled = true
  payout : paid auction ⟨occurrence, id, recipient, writes.amount⟩
  depositFrame : scalar after depositedField = scalar before depositedField
  ownerFrame : ∀ other, (readBid base after other).owner = (readBid base before other).owner
  settledFrame : ∀ other, other ≠ id → (readBid base after other).settled = (readBid base before other).settled

/-- A capital claim before finalization. `bidPosition` admits only a settled bid,
    whose reported fill is zero, so the claim writes its `claimed` byte and no node. -/
structure Claim (base : MappingBase) (before after : Memory) (id : Id) : Prop where
  settled : (readBid base before id).settled = true
  claimedWrite : (readBid base after id).claimed = true
  countFrame : scalar after countField = scalar before countField
  depositFrame : scalar after depositedField = scalar before depositedField
  ownerFrame : ∀ other, (readBid base after other).owner = (readBid base before other).owner
  settledFrame : ∀ other, (readBid base after other).settled = (readBid base before other).settled

/-- One opened auction at transaction boundaries. The occurrence counts all
    modeled operations, including submissions and claims. -/
inductive Trace (terms : Terms) (auction : AuctionBinding) (base : MappingBase) (bound : Bound)
    (paid : CommittedRefunds) :
    Nat → Memory → Auction → List Entry → Prop
  | start {memory : Memory} :
      Snapshot terms base bound memory genesis → Trace terms auction base bound paid 0 memory genesis []
  | submit {occurrence : Nat} {before after : Memory} {book next : Auction}
      {events : List Entry} {caller : BitVec 160}
      {now : Nat} {lots minimum : Word} {id : Id} {writes : BidWrites} :
      Trace terms auction base bound paid occurrence before book events →
      Snapshot terms base bound after next →
      Submission base bound before after book next caller now lots minimum id writes →
      Trace terms auction base bound paid (occurrence + 1) after next events
  | refundBid {occurrence : Nat} {before after : Memory} {book : Auction}
      {events : List Entry} {id : Id} {caller recipient : BitVec 160} {writes : RefundWrites} :
      Trace terms auction base bound paid occurrence before book events →
      Snapshot terms base bound after book →
      leftId base before 0 = 0 → rightId base before 0 = 0 →
      Payment auction base bound paid occurrence before after id caller recipient writes →
      Trace terms auction base bound paid (occurrence + 1) after book
        (((readBid base before id).target id).entry :: events)
  | claim {occurrence : Nat} {before after : Memory} {book : Auction}
      {events : List Entry} {id : Id} :
      Trace terms auction base bound paid occurrence before book events →
      Snapshot terms base bound after book →
      Claim base before after id →
      Trace terms auction base bound paid (occurrence + 1) after book events

/-- The log contains exactly one ID per committed refund step in the trace,
    in newest-first order. Each record has its own committed observation. -/
theorem Trace.refund_log_complete {terms : Terms} {auction : AuctionBinding} {base : MappingBase}
    {bound : Bound} {paid : CommittedRefunds} {occurrence : Nat}
    {memory : Memory} {book : Auction} {events : List Entry}
    (trace : Trace terms auction base bound paid occurrence memory book events) :
    ∃ records : List RefundPayout,
      records.map (fun record => record.id.toNat) = events.map Prod.fst ∧
      (∀ record ∈ records, paid auction record ∧ record.occurrence < occurrence) ∧
      records.Pairwise (fun newer older => older.occurrence < newer.occurrence) := by
  induction trace with
  | start _ => exact ⟨[], rfl, by simp, by simp⟩
  | submit _ _ _ ih =>
    obtain ⟨records, ids, committed, ordered⟩ := ih
    exact ⟨records, ids, fun record member =>
      ⟨(committed record member).1, Nat.lt_succ_of_lt (committed record member).2⟩, ordered⟩
  | claim _ _ _ ih =>
    obtain ⟨records, ids, committed, ordered⟩ := ih
    exact ⟨records, ids, fun record member =>
      ⟨(committed record member).1, Nat.lt_succ_of_lt (committed record member).2⟩, ordered⟩
  | @refundBid occurrence before after book events id caller recipient writes
      previous closing zeroLeft zeroRight step ih =>
    obtain ⟨records, ids, committed, ordered⟩ := ih
    refine ⟨⟨occurrence, id, recipient, writes.amount⟩ :: records, by simpa [BidRow.target] using ids,
      ?_, List.pairwise_cons.mpr ⟨fun record member => (committed record member).2, ordered⟩⟩
    intro record member
    rcases List.mem_cons.mp member with rfl | earlier
    · exact ⟨step.payout, Nat.lt_succ_self _⟩
    · exact ⟨(committed record earlier).1, Nat.lt_succ_of_lt (committed record earlier).2⟩

/-- Extract the history and its paid-ID invariant from the successful steps. -/
theorem Trace.history {terms : Terms} {auction : AuctionBinding} {base : MappingBase}
    {bound : Bound} {paid : CommittedRefunds} {occurrence : Nat}
    {memory : Memory} {book : Auction} {events : List Entry}
    (trace : Trace terms auction base bound paid occurrence memory book events) :
    Snapshot terms base bound memory book ∧ OpenHistory terms base bound book events ∧
      (∀ id, id.toNat ∈ events.map Prod.fst → (readBid base memory id).settled = true) ∧
      (∀ key ∈ events.map Prod.fst, key ≤ book.bidCount) := by
  induction trace with
  | start snapshot =>
    exact ⟨snapshot, .start, by simp, by simp⟩
  | @submit occurrence before after book next events caller now lots minimum id writes previous closing step ih =>
    obtain ⟨opening, history, settled, bounded⟩ := ih
    obtain ⟨key, _, _, positive, submitted⟩ := step.admitted opening closing
    have nextCount := closing.count.symm.trans (step.countWrite.trans step.key.symm)
    refine ⟨closing, .submit history positive submitted, ?_, ?_⟩
    rotate_left
    · intro other logged
      have bound := bounded other logged
      omega
    intro other logged
    have old := settled other logged
    have distinct : other ≠ id := by
      intro same
      have bound := bounded id.toNat (same ▸ logged)
      omega
    exact (step.settledFrame other distinct).trans old
  | @refundBid occurrence before after book events id caller recipient writes previous closing zeroLeft zeroRight step ih =>
    obtain ⟨opening, history, settled, bounded⟩ := ih
    let row := readBid base before id
    obtain ⟨owner, unsettled, ahead, prefixResult, success⟩ := refundWrites_facts book opening.termsMatch step.success
    have nonzero : id ≠ 0 := by
      intro missing
      subst id
      exact owner opening.zeroOwner
    have member := prefix_member nonzero zeroLeft zeroRight _ _ _ _ _ opening.tree prefixResult
    have absent : id.toNat ∉ events.map Prod.fst := by
      intro logged
      exact Bool.noConfusion (unsettled.symm.trans (settled id logged))
    refine ⟨closing,
      .refundBid history (row.target id) absent before id rfl member opening.tree opening.termsMatch
        opening.fresh caller.toNat recipient.toNat ahead writes.amount prefixResult success, ?_, ?_⟩
    rotate_left
    · intro other logged
      rcases List.mem_cons.mp logged with equal | old
      · obtain ⟨_, tree, root, _, _, _, _, keys, _⟩ :=
          reachable_invariant (Inv18.Book.StorageRows.admission_facts history.admissions).1
        rw [root, (encoded_metadata _).1] at member
        exact equal ▸ (keys _ member).2
      · exact bounded other old
    intro other logged
    by_cases same : other = id
    · simpa [same] using step.settledWrite
    · exact (step.settledFrame other same).trans (settled other (by
        simpa [row, BidRow.target, BitVec.toNat_inj, same] using logged))
  | @claim occurrence before after book events id previous closing step ih =>
    obtain ⟨_, history, settled, bounded⟩ := ih
    exact ⟨closing, history, fun other logged => (step.settledFrame other).trans (settled other logged),
      bounded⟩

/-- The two public previews maximize the eligible prefix from the refund
    entries of this trace, and the higher floor cannot increase its length. -/
theorem Trace.preview_floor_order {terms : Terms} {auction : AuctionBinding} {base : MappingBase}
    {bound : Bound} {paid : CommittedRefunds} {occurrence : Nat} {memory : Memory} {book : Auction} {events : List Entry}
    (trace : Trace terms auction base bound paid occurrence memory book events)
    (lotValuePos : 0 < terms.lotValue)
    (cap floor higher : Word) (fuel : Nat)
    (started : (readScalars bound memory).opened = true) (capLe : cap.toNat ≤ terms.cap) (grid : terms.grid ≠ 0)
    (aligned : floor.toNat % terms.grid = 0) (higherAligned : higher.toNat % terms.grid = 0)
    (cashFits : terms.cap * terms.lotValue < 2^256) (enough : book.root.height < fuel)
    (raised : floor.toNat ≤ higher.toNat) :
    let entries := book.root.erase.entries.filter (fun bid => !(events.map Prod.fst).contains bid.1)
    let feasible := fun p => FixedPrefix.PrefixFeasible (demand entries) cap.toNat terms.inventory p
      (Inv18.OrdinalPrices.selectedMinimum entries)
    ∃ low high, previewFinalization base bound memory cap floor fuel = some low ∧
      previewFinalization base bound memory cap higher fuel = some high ∧
      feasible floor.toNat low.filledLots ∧ (∀ j, feasible floor.toNat j → j ≤ low.filledLots) ∧
      feasible higher.toNat high.filledLots ∧ (∀ j, feasible higher.toNat j → j ≤ high.filledLots) ∧
      high.filledLots ≤ low.filledLots := by
  obtain ⟨snapshot, history, _, _⟩ := trace.history
  exact represented_preview_floor_order terms history snapshot.tree snapshot.termsMatch lotValuePos
    cap floor higher fuel snapshot.fresh started capLe grid aligned higherAligned cashFits enough raised

end Inv18.PublicHistory

#print axioms Inv18.PublicHistory.submitWrites_facts
#print axioms Inv18.PublicHistory.refundWrites_facts
#print axioms Inv18.PublicHistory.Submission.admitted
#print axioms Inv18.PublicHistory.Trace.refund_log_complete
#print axioms Inv18.PublicHistory.Trace.history
#print axioms Inv18.PublicHistory.Trace.preview_floor_order
