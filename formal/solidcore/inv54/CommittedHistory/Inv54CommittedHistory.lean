import Inv18CommittedClose

set_option autoImplicit false

namespace Inv54.CommittedHistory

open Inv51 Inv51.Storage Inv54.Lifecycle Inv54.BidPrefix
open Inv18.PublicHistory Inv18.CommittedClose
open Inv18.PublicView (Clearing readScalars)
open Inv54.ClosingRead (FreshSetup capWord floorWord termsAt)
open Inv54.Finalization (MappingApart position bidOwner)

/-- A cut in a public history, followed by the same local transitions as Trace. -/
inductive Continuation (terms : Terms) (auction : AuctionBinding) (base : MappingBase)
    (forkTime : ForkTimeReads) (paid : CommittedRefunds)
    (start : Nat) (opening : Memory) (initial : Auction) (initialEvents : List Entry) :
    Nat → Memory → Auction → List Entry → Prop
  | refl : Continuation terms auction base forkTime paid start opening initial initialEvents
      start opening initial initialEvents
  | submit {i : Nat} {before after : Memory} {book next : Auction} {events : List Entry}
      {caller : BitVec 160} {now : Nat} {lots minimum balance : Word} {id : Id} {writes : BidWrites} :
      Continuation terms auction base forkTime paid start opening initial initialEvents i before book events →
      Snapshot terms base after next →
      ControllerAdmission auction forkTime i minimum →
      Submission base before after book next caller now lots minimum balance id writes →
      Continuation terms auction base forkTime paid start opening initial initialEvents (i + 1) after next events
  | refundBid {i : Nat} {before after : Memory} {book : Auction} {events : List Entry}
      {id : Id} {caller recipient : BitVec 160} {writes : RefundWrites} :
      Continuation terms auction base forkTime paid start opening initial initialEvents i before book events →
      Snapshot terms base after book →
      leftId base before 0 = 0 → rightId base before 0 = 0 →
      Payment auction base paid i before after id caller recipient writes →
      Continuation terms auction base forkTime paid start opening initial initialEvents (i + 1) after book
        (((readBid base before id).target id).entry :: events)

private theorem row_entry {base : MappingBase} {memory : Memory} {cursor id : Id}
    {tree : Tree} {bid : Entry} (rep : Represents base memory cursor tree)
    (member : bid ∈ tree.entries) (key : id.toNat = bid.1) :
    ((readBid base memory id).target id).entry = bid := by
  induction tree generalizing cursor with
  | empty => simp [Tree.entries] at member
  | node i p n l r hl hr =>
    obtain ⟨_, cursorKey, priceRead, weight, _, left, right⟩ := rep
    simp only [Tree.entries, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at member
    rcases member with (member | rfl) | member
    · exact hl left member
    · have same := BitVec.toNat_inj.mp (key.trans cursorKey.symm)
      subst id
      exact Prod.ext key (Prod.ext priceRead weight)
    · exact hr right member

private theorem submit_members {book next : Auction} {p n : Nat}
    (reachable : Reachable book) (step : book.submit p n = some next) :
    next.root.erase.entries.Perm ((book.bidCount + 1, p, n) :: book.root.erase.entries) := by
  obtain ⟨_, tree, root, _⟩ := reachable_invariant reachable
  let added : Entry := (book.bidCount + 1, p, n)
  change (if book.bidCount < bidLimit ∧ 0 < n ∧ (book.root.insert added).lots ≤ lotLimit then
    some ⟨added.1, book.root.insert added⟩ else none) = some next at step
  split at step
  · cases step
    simpa only [root, encoded_insert, (encoded_metadata _).1] using insert_entries added tree
  · cases step

theorem admitted_bid {terms : Terms} {auction : AuctionBinding} {base : MappingBase}
    {forkTime : ForkTimeReads} {paid : CommittedRefunds} {i : Nat}
    {before after : Memory} {book next : Auction} {events : List Entry}
    {caller : BitVec 160} {now : Nat} {lots minimum balance : Word} {id : Id} {writes : BidWrites}
    (trace : Trace terms auction base forkTime paid i before book events)
    (closing : Snapshot terms base after next)
    (step : Submission base before after book next caller now lots minimum balance id writes) :
    ((readBid base after id).target id).entry ∈ next.root.erase.entries ∧
    (readBid base after id).owner = caller ∧ (readBid base after id).settled = false := by
  obtain ⟨opening, history, _, _⟩ := trace.history
  obtain ⟨key, _, _, _, submitted⟩ := step.admitted opening closing
  obtain ⟨_, _, row, _⟩ := submitWrites_facts step.success
  have entries := submit_members (Inv18.Book.StorageRows.admission_facts history.admissions).1 submitted
  exact ⟨entries.mem_iff.mpr (by simp [BidRow.target, key]),
    by rw [step.rowWrite, row], by rw [step.rowWrite, row]⟩

/-- Refunds stutter on the raw book and preserve the owner. Submissions use
    a fresh key, so an existing bid keeps its owner, price and lot count. -/
theorem Continuation.track {terms : Terms} {auction : AuctionBinding} {base : MappingBase}
    {forkTime : ForkTimeReads} {paid : CommittedRefunds} {start finish : Nat}
    {opening closing : Memory} {initial final : Auction} {oldEvents events : List Entry}
    (steps : Continuation terms auction base forkTime paid start opening initial oldEvents
      finish closing final events)
    (prior : Trace terms auction base forkTime paid start opening initial oldEvents)
    (id : Id) (member : ((readBid base opening id).target id).entry ∈ initial.root.erase.entries) :
    Trace terms auction base forkTime paid finish closing final events ∧ Extension initial final ∧
    ((readBid base opening id).target id).entry ∈ final.root.erase.entries ∧
    (readBid base closing id).target id = (readBid base opening id).target id := by
  induction steps with
  | refl => exact ⟨prior, .refl, member, rfl⟩
  | @submit i before after book next events caller now lots minimum balance newId writes _ closing guards step ih =>
    obtain ⟨trace, extension, oldMember, same⟩ := ih
    obtain ⟨openingRep, history, _, _⟩ := trace.history
    obtain ⟨key, _, _, positive, submitted⟩ := step.admitted openingRep closing
    have reachable := (Inv18.Book.StorageRows.admission_facts history.admissions).1
    have newMember := (submit_members reachable submitted).mem_iff.mpr (List.mem_cons_of_mem _ oldMember)
    have distinct : id ≠ newId := by
      obtain ⟨_, tree, root, _, _, _, _, keys, _⟩ := reachable_invariant reachable
      rw [root, (encoded_metadata tree).1] at oldMember
      have bounded := (keys _ oldMember).2
      change id.toNat ≤ book.bidCount at bounded
      intro eq
      rw [eq, key] at bounded
      omega
    refine ⟨.submit trace closing guards step, .submit extension positive submitted, newMember, ?_⟩
    exact Target.mk.injEq .. |>.mpr ⟨row_entry closing.tree newMember rfl,
      (congrArg BitVec.toNat (step.ownerFrame id distinct)).trans (congrArg Target.owner same)⟩
  | refundBid _ closing left right payment ih =>
    obtain ⟨trace, extension, oldMember, same⟩ := ih
    refine ⟨.refundBid trace closing left right payment, extension, oldMember, ?_⟩
    exact Target.mk.injEq .. |>.mpr ⟨row_entry closing.tree oldMember rfl,
      (congrArg BitVec.toNat (payment.ownerFrame id)).trans (congrArg Target.owner same)⟩

/-- Engine earlyRefundAttoEth, with the modeled checked prefix read. The
    arithmetic of the reached bid is bounded by its successful admission. -/
def quoteAt (base : MappingBase) (memory : Memory) (id : Id) : Option Nat := do
  let row := readBid base memory id
  let view := readScalars memory
  if view.finalized || row.owner == 0 || row.settled then return 0
  if row.minimum = 0 then none
  else
    let ahead ← Inv54.BidPrefix.run base memory id 137 (rootId memory) 0
    if ahead < min view.targetLots.toNat (view.inventoryAttoRep.toNat / row.minimum) then return 0
    else add256 0 (row.lots * view.lotAttoEth.toNat)

def fillAt (base : MappingBase) (memory : Memory) (id : Id) (result : Clearing) : Option Nat := do
  let ahead ← Inv54.BidPrefix.run base memory id 137 (rootId memory) 0
  return min (ahead + bidWeight base memory id) result.filledLots - min ahead result.filledLots

private theorem close_read {terms : Terms} {base : MappingBase} {memory : Memory} {book : Auction}
    (snapshot : Snapshot terms base memory book) (history : Extension genesis book)
    (setup : FreshSetup memory) (eligible : Bool) (floor : Word)
    (aligned : (floorWord eligible floor).toNat % terms.grid = 0) :
    ∃ result, Inv54.ClosingRead.preview base memory eligible floor = some result ∧
      result.filledLots = closeCount book.root (capWord memory eligible).toNat
        terms.inventory (floorWord eligible floor).toNat := by
  obtain ⟨result, read, count⟩ := Inv54.ClosingRead.represented_close_read history snapshot.tree
    setup terms.authority eligible floor (by
      rw [← Inv54.ClosingRead.floorWord_nat, termsAt, snapshot.termsMatch.grid]
      exact aligned)
  refine ⟨result, read, ?_⟩
  rw [← Inv54.ClosingRead.capWord_nat, ← Inv54.ClosingRead.floorWord_nat,
    termsAt, snapshot.termsMatch.inventory] at count
  unfold closeCount
  by_cases zero : (capWord memory eligible).toNat = 0
  · simp only [zero, ite_true] at count ⊢
    exact (Option.some.inj count).symm
  · simp only [ite_eq_right zero] at count ⊢
    rw [Inv54.ClosingRead.funded_read history snapshot.tree] at count
    exact (Option.some.inj count).symm

private theorem preview_aligned {base : MappingBase} {memory : Memory} {eligible : Bool}
    {floor : Word} {result : Clearing} (fresh : (readScalars memory).finalized = false)
    (read : Inv54.ClosingRead.preview base memory eligible floor = some result) :
    (floorWord eligible floor).toNat % (readScalars memory).repGrid.toNat = 0 := by
  unfold Inv54.ClosingRead.preview Inv18.PublicView.previewFinalization Inv18.PublicView.run at read
  rw [ite_eq_right (by simp [fresh])] at read
  split at read
  · cases read
  · rename_i guard
    simp only [not_or] at guard
    exact Classical.byContradiction guard.2.2.2

private theorem setup_at {terms : Terms} {base : MappingBase} {memory : Memory} {book : Auction}
    (snapshot : Snapshot terms base memory book) (deadline : terms.deadline ≠ 0)
    (grid : terms.grid ≠ 0) (lot : 0 < terms.lotValue)
    (bound : terms.cap ≤ (2^128 - 1) / terms.lotValue) : FreshSetup memory := by
  refine ⟨snapshot.fresh, ?_, ?_, ?_, ?_⟩
  · simpa only [snapshot.termsMatch.deadline]
  · simpa only [snapshot.termsMatch.grid]
  · simpa only [snapshot.termsMatch.lotValue]
  · simpa only [snapshot.termsMatch.cap, snapshot.termsMatch.lotValue]

/-- The selected ID comes from a committed admission, possibly followed by
    further operations before the quote. -/
inductive BidOrigin (terms : Terms) (auction : AuctionBinding) (base : MappingBase)
    (forkTime : ForkTimeReads) (paid : CommittedRefunds) (id : Id) :
    Nat → Memory → Auction → List Entry → Prop
  | admitted {i finish : Nat} {before after opening : Memory} {book next initial : Auction}
      {events initialEvents : List Entry} {caller : BitVec 160} {now : Nat}
      {lots minimum balance : Word} {writes : BidWrites} :
      Trace terms auction base forkTime paid i before book events →
      Snapshot terms base after next →
      ControllerAdmission auction forkTime i minimum →
      Submission base before after book next caller now lots minimum balance id writes →
      Continuation terms auction base forkTime paid (i + 1) after next events
        finish opening initial initialEvents →
      BidOrigin terms auction base forkTime paid id finish opening initial initialEvents

private theorem BidOrigin.reached {terms : Terms} {auction : AuctionBinding} {base : MappingBase}
    {forkTime : ForkTimeReads} {paid : CommittedRefunds} {start : Nat}
    {opening : Memory} {initial : Auction} {events : List Entry} {id : Id}
    (origin : BidOrigin terms auction base forkTime paid id start opening initial events) :
    Trace terms auction base forkTime paid start opening initial events ∧
    ((readBid base opening id).target id).entry ∈ initial.root.erase.entries ∧
    (readBid base opening id).lots * terms.lotValue ≤ lotLimit := by
  cases origin with
  | admitted trace snapshot guards step through =>
    obtain ⟨member, _, _⟩ := admitted_bid trace snapshot step
    obtain ⟨prior, _, retained, same⟩ := through.track (.submit trace snapshot guards step) id member
    have bound := step.success
    dsimp only [submitWrites] at bound
    split at bound
    · rename_i guard
      obtain ⟨_, _, row, _⟩ := submitWrites_facts step.success
      have fixedLot := trace.history.1.termsMatch.lotValue
      have size := congrArg (fun target : Target => target.entry.2.2) same
      change (readBid base opening id).lots = _ at size
      rw [size, step.rowWrite, row, ← fixedLot]
      exact ⟨prior, congrArg Target.entry same ▸ retained,
        (Nat.le_div_iff_mul_le guard.2.2.1).mp guard.2.2.2.2.1⟩
    · cases bound

/-- Literal quote and original-cap, floor-zero preview use the quote
    snapshot. Every smaller-cap, natural-floor close of the later raw book
    still excludes the same row, regardless of its later settlement bit. -/
theorem catalogue {terms : Terms} {auction : AuctionBinding} {base : MappingBase}
    {forkTime : ForkTimeReads} {paid : CommittedRefunds} {start finish : Nat}
    {opening closing : Memory} {initial final : Auction} {oldEvents events : List Entry} {id : Id}
    (origin : BidOrigin terms auction base forkTime paid id start opening initial oldEvents)
    (steps : Continuation terms auction base forkTime paid start opening initial oldEvents
      finish closing final events)
    (owner : (readBid base opening id).owner ≠ 0)
    (unsettled : (readBid base opening id).settled = false)
    (setup : FreshSetup opening) :
    Trace terms auction base forkTime paid finish closing final events ∧
    (readBid base closing id).target id = (readBid base opening id).target id ∧
    ∃ amount result lots ahead,
      quoteAt base opening id = some amount ∧
      Inv54.ClosingRead.preview base opening true 0 = some result ∧
      fillAt base opening id result = some lots ∧
      (0 < amount ↔ lots = 0) ∧
      Inv54.BidPrefix.run base closing id 137 (rootId closing) 0 = some ahead ∧
      (∀ cap floor, cap ≤ terms.cap → lots = 0 →
        min (ahead + bidWeight base closing id) (closeCount final.root cap terms.inventory floor) -
          min ahead (closeCount final.root cap terms.inventory floor) = 0) := by
  obtain ⟨prior, member, escrow⟩ := origin.reached
  obtain ⟨trace, extension, laterMember, same⟩ := steps.track prior id member
  obtain ⟨openingRep, history, _, _⟩ := prior.history
  obtain ⟨closingRep, laterHistory, _, _⟩ := trace.history
  let bid := ((readBid base opening id).target id).entry
  have lotPos : 0 < terms.lotValue := openingRep.termsMatch.lotValue ▸ setup.lotPositive
  have openingRead := represented_prefix (Inv18.Book.StorageRows.admission_facts history.admissions).1
    openingRep.tree bid member id rfl 137 (by decide)
  have closingRead := represented_prefix (Inv18.Book.StorageRows.admission_facts laterHistory.admissions).1
    closingRep.tree bid laterMember id rfl 137 (by decide)
  have modelPrefix {book : Auction} (admissions : Extension genesis book)
      (member : bid ∈ book.root.erase.entries) :
      bidPrefix bid book.root = some (rank bid book.root.erase.entries) := by
    obtain ⟨_, tree, root, _, sorted, _, unique, _⟩ :=
      reachable_invariant (Inv18.Book.StorageRows.admission_facts admissions).1
    rw [root, (encoded_metadata tree).1] at member ⊢
    exact model_rank tree bid member sorted unique
  have minimumNonzero : (readBid base opening id).minimum ≠ 0 :=
    Nat.ne_of_gt ((Inv18.Book.StorageRows.admission_facts history.admissions).2 bid member).1
  have productFits : (readBid base opening id).lots * terms.lotValue < 2^256 :=
    Nat.lt_of_le_of_lt escrow (by decide : lotLimit < 2^256)
  have quoteValue : quoteAt base opening id =
      some (openRefund bid (rank bid initial.root.erase.entries) terms.lotValue terms.cap terms.inventory) := by
    simp [quoteAt, openingRep.fresh, show (readBid base opening id).owner ≠ 0#160 from owner, unsettled, openingRead, openRefund, capacity,
      bid, BidRow.target, openingRep.termsMatch.cap, openingRep.termsMatch.lotValue,
      openingRep.termsMatch.inventory, minimumNonzero, add256, productFits]
    split <;> rfl
  obtain ⟨result, preview, count⟩ := close_read openingRep history.admissions setup true 0 (by simp [floorWord])
  have countNow : result.filledLots = closeCount initial.root terms.cap terms.inventory 0 := by
    simpa [capWord, floorWord, openingRep.termsMatch.cap] using count
  have sizeLater : bidWeight base closing id = bid.2.2 := congrArg (fun t : Target => t.entry.2.2) same
  refine ⟨trace, same, _, result, closeFill initial.root bid (rank bid initial.root.erase.entries)
    terms.cap terms.inventory 0, _, quoteValue, preview, ?_, ?_, closingRead, ?_⟩
  · simp [fillAt, openingRead, countNow, closeFill, bid, BidRow.target, readBid]
  · obtain ⟨a, _, hp, _, iffQuote, _⟩ := Inv54.catalogue history.admissions extension bid member
      terms.lotValue terms.cap terms.inventory terms.cap 0 lotPos (Nat.le_refl _)
    rw [modelPrefix history.admissions member, Option.some.injEq] at hp
    exact hp.symm ▸ iffQuote
  · intro cap floor smaller excluded
    obtain ⟨a, b, h₁, h₂, _, persists⟩ := Inv54.catalogue history.admissions extension bid member
      terms.lotValue terms.cap terms.inventory cap floor lotPos smaller
    rw [modelPrefix history.admissions member, Option.some.injEq] at h₁
    rw [modelPrefix laterHistory.admissions laterMember, Option.some.injEq] at h₂
    subst a
    subst b
    simpa only [closeFill, sizeLater] using persists excluded

/-- Join the cut history to the committed engine invocation and finalized
    position read, using the same full bid key across the three snapshots. -/
theorem committed_position {terms : Terms} {auction : AuctionBinding} {base : MappingBase}
    {forkTime : ForkTimeReads} {paid : CommittedRefunds} {start finish : Nat}
    {opening closing stored : Memory} {initial final : Auction} {oldEvents events : List Entry}
    {id : Id} {call : EngineCall} {result : Clearing} {eligible : Bool}
    {committed : CommittedFinalizations}
    (origin : BidOrigin terms auction base forkTime paid id start opening initial oldEvents)
    (steps : Continuation terms auction base forkTime paid start opening initial oldEvents
      finish closing final events)
    (owner : (readBid base opening id).owner ≠ 0)
    (unsettled : (readBid base opening id).settled = false)
    (setup : FreshSetup opening)
    (apart : MappingApart base)
    (success : runObserved base closing auction.controller.toNat terms.authority eligible call =
      some (result, stored))
    (commit : committed auction finish call closing stored result) :
    ∃ amount hypothetical lots,
      quoteAt base opening id = some amount ∧
      Inv54.ClosingRead.preview base opening true 0 = some hypothetical ∧
      fillAt base opening id hypothetical = some lots ∧
      (0 < amount ↔ lots = 0) ∧
      committed auction finish call closing stored result ∧
      (readScalars stored).clearing = result ∧
      (0 < amount → position base stored id = some ((readBid base opening id).owner.toNat, 0)) := by
  obtain ⟨trace, same, amount, hypothetical, lots, ahead, quoted, preview, fill, iffQuote, prefixRead, persists⟩ :=
    catalogue origin steps owner unsettled setup
  obtain ⟨openSnapshot, _, _, _⟩ := origin.reached.1.history
  obtain ⟨snapshot, history, _, _⟩ := trace.history
  have closeSetup := setup_at snapshot
    (openSnapshot.termsMatch.deadline ▸ setup.started) (openSnapshot.termsMatch.grid ▸ setup.grid)
    (openSnapshot.termsMatch.lotValue ▸ setup.lotPositive)
    (by simpa only [openSnapshot.termsMatch.cap, openSnapshot.termsMatch.lotValue] using setup.targetBound)
  unfold runObserved at success
  have operands : call.cap = capWord closing eligible ∧ call.floor = floorWord eligible call.floor := by
    split at success
    · assumption
    · cases success
  rw [ite_eq_left operands] at success
  obtain ⟨read, finalized, clearing, _, words, prefixFrame⟩ :=
    Inv54.Finalization.successful_readback apart success
  have aligned := preview_aligned snapshot.fresh read
  rw [snapshot.termsMatch.grid] at aligned
  obtain ⟨actual, readActual, count⟩ := close_read snapshot history.admissions closeSetup eligible call.floor aligned
  have eq := Option.some.inj (readActual.symm.trans read)
  subst actual
  have capBound : call.cap.toNat ≤ terms.cap := by
    rw [operands.1]
    cases eligible <;> simp [capWord, snapshot.termsMatch.cap]
  have ownerStored : bidOwner base stored id = (readBid base opening id).owner.toNat := by
    simpa [bidOwner, Inv54.Finalization.bidderField, readBid, bidField, ownerField,
      words id 0 (by decide)] using! congrArg Target.owner same
  have weightStored : bidWeight base stored id = bidWeight base closing id := by
    unfold bidWeight
    rw [words id bidLots.slot (by decide)]
  refine ⟨amount, hypothetical, lots, quoted, preview, fill, iffQuote, commit, clearing, ?_⟩
  intro positive
  have zero := persists call.cap.toNat call.floor.toNat capBound (iffQuote.mp positive)
  rw [operands.1, operands.2, ← count] at zero
  have nonzero : (readBid base opening id).owner.toNat ≠ 0 :=
    fun missing => owner (BitVec.toNat_inj.mp missing)
  simp [position, finalized, clearing, ownerStored, nonzero, weightStored,
    prefixFrame id 137, prefixRead, zero]

open _root_.ClosingRead (Capital FeedConfig Attempt CapitalTrace NativeRead choiceDeadline
  canonical blank quote operands)

/-- The controller-facing composition uses the same invocation for INV-18
    deadline accounting and the INV-54 finalized position. -/
theorem controller_committed_position {terms : Terms} {auction : AuctionBinding} {base : MappingBase}
    {forkTime : ForkTimeReads} {paid : CommittedRefunds} {start finish parent fork : Nat}
    {opening closing stored : Memory} {initial final : Auction} {oldEvents events : List Entry}
    {id : Id} {call : EngineCall} {result : Clearing}
    {committed : CommittedFinalizations} {blockTime : BlockTimes}
    {adapter : _root_.ClosingRead.Auction} {cfg : FeedConfig}
    {atClose atFinalize : Capital} {pre post : List Attempt}
    (origin : BidOrigin terms auction base forkTime paid id start opening initial oldEvents)
    (steps : Continuation terms auction base forkTime paid start opening initial oldEvents
      finish closing final events)
    (owner : (readBid base opening id).owner ≠ 0)
    (unsettled : (readBid base opening id).settled = false)
    (setup : FreshSetup opening)
    (opened : OpenedTerms terms auction parent adapter)
    (apart : MappingApart base)
    (deployed : 0 < parent)
    (closeHistory : CapitalTrace (choiceDeadline parent) 0 ⟨0, 0, 0⟩ atClose)
    (finalHistory : CapitalTrace (choiceDeadline parent) (Inv20.deadline parent) atClose atFinalize)
    (native : NativeRead parent fork)
    (sameForkRead : fork = (forkTime finish auction.zoltar auction.universeId).toNat)
    (late : ∀ attempt ∈ post, Inv20.deadline parent ≤ attempt.now)
    (floorFits : (operands parent fork adapter atFinalize
      (quote cfg (canonical (Inv20.deadline parent) cfg (pre ++ post) blank))).2 < 2^256)
    (timestampRead : call.timestamp = blockTime finish)
    (calldataRead :
      let q := quote cfg (canonical (Inv20.deadline parent) cfg (pre ++ post) blank)
      (call.cap.toNat, call.floor.toNat) = operands parent fork adapter atFinalize q)
    (success :
      let q := quote cfg (canonical (Inv20.deadline parent) cfg (pre ++ post) blank)
      runObserved base closing auction.controller.toNat terms.authority
        (eligibleFlag parent fork adapter atFinalize q) call = some (result, stored))
    (commit : committed auction finish call closing stored result) :
    committed auction finish call closing stored result ∧ call.timestamp = blockTime finish ∧
    (call.cap.toNat, call.floor.toNat) =
      operands parent 0 adapter atClose (quote cfg (canonical (Inv20.deadline parent) cfg pre blank)) ∧
    (readScalars stored).clearing = result ∧
    ∃ amount hypothetical lots,
      quoteAt base opening id = some amount ∧
      Inv54.ClosingRead.preview base opening true 0 = some hypothetical ∧
      fillAt base opening id hypothetical = some lots ∧
      (0 < amount ↔ lots = 0) ∧
      (0 < amount → position base stored id = some ((readBid base opening id).owner.toNat, 0)) := by
  obtain ⟨prior, member, _⟩ := origin.reached
  obtain ⟨trace, _, _, _⟩ := steps.track prior id member
  obtain ⟨committedCall, timestamp, calldata, _, _, storedClearing, _, _, _, _⟩ :=
    accounting trace opened apart deployed closeHistory finalHistory native sameForkRead late
      floorFits timestampRead calldataRead success commit
  obtain ⟨amount, hypothetical, lots, quoted, preview, fill, qualifies, _, _, zero⟩ :=
    committed_position origin steps owner unsettled setup apart success commit
  exact ⟨committedCall, timestamp, calldata, storedClearing,
    amount, hypothetical, lots, quoted, preview, fill, qualifies, zero⟩

end Inv54.CommittedHistory

#print axioms Inv54.CommittedHistory.admitted_bid
#print axioms Inv54.CommittedHistory.Continuation.track
#print axioms Inv54.CommittedHistory.catalogue
#print axioms Inv54.CommittedHistory.committed_position
#print axioms Inv54.CommittedHistory.controller_committed_position
