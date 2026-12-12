import RefundStep

set_option autoImplicit false
set_option maxRecDepth 8192
set_option maxHeartbeats 6000000

namespace Inv54.EngineHistory

open Inv51 Inv51.Storage Inv51.Insertion Inv18.PublicHistory Inv18.PublicView
open Inv54.QuoteCut Inv54.AdmissionWrites
open Inv54.OpeningWrites (ownerCell MappingFrame)
open Inv54.QuoteRead (mappingBase)
open Inv54.BidPrefix (leftId rightId add256)
open Inv18.CommittedClose (EngineCall CommittedFinalizations runObserved)
open Inv54.Finalization (MappingApart position)
open SolidCore.Solidity.Source (State)
open SolidCore.Solidity.Source.ABI (Bytes encodeWord)

abbrev OpenAuth := Inv54.OpeningWrites.Observation → Prop

private theorem submit_sentinel {auth : Observation → Prop} {key : Word} {obs : Observation}
    {book : Auction} (addresses : SeparationAt mappingBase key)
    (route : Route auth mappingBase key obs) (reached : Reachable book)
    (pre : AuctionRep mappingBase obs.before book) :
    decodeNode mappingBase obs.after 0 = decodeNode mappingBase obs.before 0 := by
  let base := mappingBase
  let sep := addresses.narrow
  have fundedAt (cell : Word) (ne : cell ≠ depositCell) : obs.funded cell = obs.before cell := ite_eq_right ne
  have funded (i : Id) : Same base obs.before obs.funded i :=
    scalar_same (addresses.scalarNodes _ (by decide))
      (fun i s hs => addresses.scalarBids _ i s (by decide) hs) fundedAt i
  have count : counter obs.funded = book.bidCount := by
    simpa only [counter, fundedAt countCell (by decide)] using pre.count
  have unused : Unused base obs.funded book.bidCount := by
    intro i hi
    simpa only [child, (funded i).1] using pre.unused i hi
  obtain ⟨_, t, shape, balanced, _, _, _, ids, _⟩ := reachable_invariant reached
  have old : Rep base obs.funded (rootId obs.funded) (encode t) := by
    rw [show rootId obs.funded = rootId obs.before from
      congrArg (readField rootField) (fundedAt rootCell (by decide))]
    exact shape ▸ pre.tree.transport (fun i _ => funded i)
  have run := route.insertion
  generalize hp : obs.published = published at run
  cases run with
  | @success out result cap positive width inserted =>
    let added := newId obs.funded
    have idNat : added.toNat = book.bidCount + 1 := by
      unfold added newId
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt, count]
      unfold bidLimit at cap
      omega
    have nz : added ≠ 0 := by
      intro h
      rw [h] at idNat
      change 0 = book.bidCount + 1 at idNat
      omega
    have bound i (hi : Owns (encode t) i) : i.toNat ≤ book.bidCount := by
      obtain ⟨a, ha, eq⟩ := owns_entry t i hi
      exact eq ▸ (ids a ha).2
    have fresh : ¬ Owns (encode t) added := fun h => by have := bound _ h; omega
    have oldStart := old.transport (n := start base obs.funded added obs.bidder obs.engineMinimum obs.engineLots)
      (fun i hi => start_other sep (by
        intro h
        subst i
        exact hi.elim nz fresh))
    have leaf := start_leaf (b := obs.bidder) (p := obs.engineMinimum) sep nz width
      old.sentinel (unused added (by omega))
    have run := (Committed.insertWrites_iff sep.toSeparated).mp inserted
    rw [root_start sep] at run
    have changes := (insert_refines sep.toSeparated t oldStart balanced leaf fresh run).2
    have frame := (funded 0).trans
      ((start_other (m := obs.funded) (b := obs.bidder) (p := obs.engineMinimum) (l := obs.engineLots) sep
        (Ne.symm nz)).trans
        ((changes 0 (Ne.symm nz) old.zero_not_owned).trans (publish_same (m := result) (id := out) sep 0)))
    have tail (s : Nat) (hs : s < 3) : obs.after (nodeCell base 0 s) =
        obs.published (nodeCell base 0 s) := by
      rw [route.committed]
      exact Inv54.OpeningWrites.replay_frame _ _ _ (route.tailNodes 0 s hs)
    rw [show decodeNode base obs.after 0 = decodeNode base obs.published 0 by
      simp only [decodeNode, tail 0 (by decide), tail 1 (by decide), tail 2 (by decide)],
      hp]
    exact frame.1

structure SendBalances where
  recipientBefore : Word
  engineBefore : Word
  recipientAfter : Word
  engineAfter : Word

/-- The nonzero send path reads the recipient first. Its checked addition and
comparison must succeed before the engine post-balance is checked. -/
def sendGuard (balances : SendBalances) (amount : Nat) : Bool :=
  add256 balances.recipientBefore.toNat amount == some balances.recipientAfter.toNat &&
    add256 balances.engineAfter.toNat amount == some balances.engineBefore.toNat

theorem send_deltas {balances : SendBalances} {amount : Nat}
    (guard : sendGuard balances amount = true) :
    balances.recipientAfter.toNat - balances.recipientBefore.toNat = amount ∧
    balances.engineBefore.toNat - balances.engineAfter.toNat = amount := by
  have delta {before after : Word} (ok : add256 before.toNat amount = some after.toNat) :
      after.toNat - before.toNat = amount := by
    unfold add256 at ok
    split at ok
    · have h := Option.some.inj ok
      omega
    · contradiction
  simp only [sendGuard, Bool.and_eq_true, beq_iff_eq] at guard
  exact ⟨delta guard.1, delta guard.2⟩

structure RefundObservation where
  binding : AuctionBinding
  occurrence : Nat
  before : Memory
  after : Memory
  key : Word
  caller : BitVec 160
  recipient : BitVec 160
  engineSender : BitVec 160
  engineReceiver : BitVec 160
  amount : Word
  engineReturn : Bytes
  publicReturn : Bytes
  collateralToken : BitVec 160
  balances : SendBalances
  transferSucceeded : Bool
  enclosingSucceeded : Bool

/-- Authentication binds the token and the observations to the ordered
balanceOf/safeTransfer calls of this engine invocation. -/
def observedRefunds (auth : RefundObservation → Prop) : CommittedRefunds :=
  fun auction payout => ∃ obs, auth obs ∧ obs.binding = auction ∧
    obs.engineReceiver = auction.engine ∧ obs.occurrence = payout.occurrence ∧
    obs.key = fullId payout.id ∧ obs.recipient = payout.recipient ∧
    obs.amount.toNat = payout.amount ∧ 0 < payout.amount ∧
    obs.transferSucceeded = true ∧ sendGuard obs.balances payout.amount = true ∧
    obs.enclosingSucceeded = true

/-- Ordered open refund path. Authentication supplies the actual nested
call, transfer success and enclosing commit. -/
structure RefundRoute (ctx : Context) (auth : RefundObservation → Prop)
    (obs : RefundObservation) : Prop where
  authenticated : auth obs
  binding : obs.binding = ctx.auction
  parties : obs.engineSender = obs.binding.controller ∧ obs.engineReceiver = obs.binding.engine
  source : ∃ writes, openRefund obs.before obs.key obs.caller obs.recipient = some writes ∧
    obs.amount.toNat = writes.amount ∧ obs.after = settle obs.before obs.key writes.withdrawn
  returns : obs.engineReturn = encodeWord obs.amount.toNat ∧ obs.publicReturn = obs.engineReturn
  receipt : ctx.receipts.refunded ctx.auction obs.occurrence obs.before obs.after
    obs.key obs.caller obs.recipient obs.amount.toNat
  transfer : obs.transferSucceeded = true
  guard : sendGuard obs.balances obs.amount.toNat = true
  committed : obs.enclosingSucceeded = true

theorem RefundRoute.balance_deltas {ctx : Context} {auth : RefundObservation → Prop}
    {obs : RefundObservation} (route : RefundRoute ctx auth obs) :
    obs.balances.recipientAfter.toNat - obs.balances.recipientBefore.toNat = obs.amount.toNat ∧
    obs.balances.engineBefore.toNat - obs.balances.engineAfter.toNat = obs.amount.toNat :=
  send_deltas route.guard

theorem RefundRoute.payout {ctx : Context} {auth : RefundObservation → Prop}
    {obs : RefundObservation} {id : Id} (route : RefundRoute ctx auth obs)
    (key : obs.key = fullId id) :
    observedRefunds auth ctx.auction ⟨obs.occurrence, id, obs.recipient, obs.amount.toNat⟩ := by
  obtain ⟨writes, ok, amount, _⟩ := route.source
  exact ⟨obs, route.authenticated, route.binding, route.parties.2.trans
    (congrArg AuctionBinding.engine route.binding), rfl, key, rfl, rfl,
    amount.symm ▸ (refund_quote ok).2, route.transfer, route.guard, route.committed⟩

theorem RefundRoute.public_result {ctx : Context} {auth : RefundObservation → Prop}
    {obs : RefundObservation} (route : RefundRoute ctx auth obs) :
    ∃ writes : RefundWrites, 0 < writes.amount ∧
      Inv54.QuoteRead.execute obs.before obs.key (Inv54.QuoteRead.packedPrefix obs.before) =
        some writes.amount ∧
      obs.after = settle obs.before obs.key writes.withdrawn ∧
      obs.publicReturn = encodeWord writes.amount := by
  obtain ⟨writes, ok, exactAmount, stores⟩ := route.source
  obtain ⟨quote, positive⟩ := refund_quote ok
  exact ⟨writes, positive, quote, stores, route.returns.2.trans (route.returns.1.trans
    (congrArg encodeWord exactAmount))⟩

theorem RefundRoute.selected_result {ctx : Context} {auth : RefundObservation → Prop}
    {obs : RefundObservation} {amount : Nat}
    (route : RefundRoute ctx auth obs)
    (addresses : SeparationAt mappingBase obs.key)
    (quoted : Inv54.QuoteRead.execute obs.before obs.key
      (Inv54.QuoteRead.packedPrefix obs.before) = some amount) :
    0 < amount ∧ obs.publicReturn = encodeWord amount ∧
    fullOwner mappingBase obs.after obs.key = fullOwner mappingBase obs.before obs.key ∧
    readField settledField (obs.after (ownerCell mappingBase obs.key)) = 1 := by
  obtain ⟨writes, positive, quote, stores, returned⟩ := route.public_result
  rw [quoted] at quote
  cases quote
  exact ⟨positive, returned, stores ▸ settle_owner (addresses.keyScalars 7 (by decide)),
    stores ▸ settle_selected (addresses.keyScalars 7 (by decide))⟩

/-- At the enclosing call boundary, a revert discards the whole attempted
engine memory, including effects of successful descendant calls. -/
def commitMemory (success : Bool) (before attempted : Memory) : Memory :=
  if success then attempted else before

theorem reverted_memory (before attempted : Memory) :
    commitMemory false before attempted = before := rfl

/-- The operation index counts committed open mutations. Read-only and rolled
back executions are stutters at this index under Solidity transaction semantics. -/
inductive Run (ctx : Context) (keys : Word → Prop)
    (submitAuth : Observation → Prop) (refundAuth : RefundObservation → Prop)
    (startIndex : Nat) (startMemory : Memory) : Nat → Memory → Prop
  | refl : Run ctx keys submitAuth refundAuth startIndex startMemory startIndex startMemory
  | submit {index memory obs} :
      Run ctx keys submitAuth refundAuth startIndex startMemory index memory →
      obs.binding = ctx.auction → obs.occurrence = index → obs.before = memory →
      ctx.forkTime index ctx.auction.zoltar ctx.auction.universeId = obs.forkRead →
      ctx.receipts.submitted obs.binding obs.occurrence obs.before obs.after
        obs.caller obs.time obs.lots obs.minimum obs.balance obs.publicReturn →
      (∀ key, keys key → Route submitAuth mappingBase key obs) →
      Run ctx keys submitAuth refundAuth startIndex startMemory (index + 1) obs.after
  | refund {index memory obs} :
      Run ctx keys submitAuth refundAuth startIndex startMemory index memory →
      obs.occurrence = index → obs.before = memory → keys obs.key → RefundRoute ctx refundAuth obs →
      Run ctx keys submitAuth refundAuth startIndex startMemory (index + 1) obs.after
  | readOnly {index memory} :
      Run ctx keys submitAuth refundAuth startIndex startMemory index memory →
      Run ctx keys submitAuth refundAuth startIndex startMemory index memory
  | reverted {index memory} (attempted : Memory) :
      Run ctx keys submitAuth refundAuth startIndex startMemory index memory →
      Run ctx keys submitAuth refundAuth startIndex startMemory index (commitMemory false memory attempted)

structure Facts (ctx : Context) (keys : Word → Prop) (opened : Memory) (cut : Cut) : Prop where
  reached : Reachable cut.book
  rep : AuctionRep mappingBase cut.memory cut.book
  snapshot : Snapshot ctx.terms mappingBase cut.memory cut.book
  left : leftId mappingBase cut.memory 0 = 0
  right : rightId mappingBase cut.memory 0 = 0
  prior : ∀ key, keys key → Segment ctx key (genesisCut opened) cut

theorem Run.extend {ctx : Context} {keys : Word → Prop} {submitAuth refundAuth}
    {opened : Memory} {first : Cut} {index : Nat} {memory : Memory} {selected : Word}
    (canonical : ctx.base = mappingBase) (paidBy : ctx.paid = observedRefunds refundAuth)
    (tracked : keys selected)
    (addresses : ∀ key, keys key → SeparationAt mappingBase key)
    (opening : ∀ key, keys key → Opening ctx.receipts ctx.auction ctx.base ctx.args opened key)
    (initial : Facts ctx keys opened first)
    (run : Run ctx keys submitAuth refundAuth first.occurrence first.memory index memory) :
    ∃ cut, cut.occurrence = index ∧ cut.memory = memory ∧ Facts ctx keys opened cut ∧
      ∀ key, keys key → Segment ctx key first cut := by
  cases ctx
  rename_i receipts auction base args forkTime paid
  change base = mappingBase at canonical
  subst base
  let ctx : Context := ⟨receipts, auction, mappingBase, args, forkTime, paid⟩
  induction run with
  | refl => exact ⟨first, rfl, rfl, initial, fun _ _ => .refl⟩
  | @submit index memory obs _ binding occurrence before fork receipt routes ih =>
    obtain ⟨cut, atIndex, atMemory, facts, through⟩ := ih
    have link : AtCut ctx cut obs := ⟨binding, occurrence.trans atIndex.symm, before.trans atMemory.symm,
      by rw [atIndex]; exact fork, receipt⟩
    obtain ⟨next, id, writes, returned, reached, rep, snap, step, _, _, _⟩ :=
      (routes selected tracked).refines (ctx := ctx) (addresses selected tracked) facts.reached
        (link.before ▸ facts.rep) (link.before ▸ facts.snapshot)
    have sentinel := submit_sentinel (addresses selected tracked) (routes selected tracked)
      facts.reached (link.before ▸ facts.rep)
    have edge {start : Cut} (key : Word) (hk : keys key)
        (prior : Segment ctx key start cut) : Segment ctx key start (afterCut cut obs next) := by
      obtain ⟨next', id', writes', returned', _, _, snap', step', _, _, frame⟩ :=
        (routes key hk).refines (ctx := ctx) (addresses key hk) facts.reached
          (link.before ▸ facts.rep) (link.before ▸ facts.snapshot)
      have ids : id = id' := by
        have h := returned.symm.trans returned'
        simpa [fullId] using congrArg (fun w : Word => w.truncate 96) h
      subst id'
      have books : next = next' := by
        have counts : next.bidCount = next'.bidCount := snap.count.symm.trans snap'.count
        have roots : next.root = next'.root := step.insert.trans step'.insert.symm
        cases next
        cases next'
        simp_all
      subst next'
      have got := link.receipt
      rw [link.binding, link.occurrence, link.before, returned] at got
      exact .submit prior got snap ⟨link.forkRead.trans (routes key hk).unforked,
        link.binding ▸ (routes key hk).floor⟩ (link.before ▸ step)
        (fun ne => link.before ▸ frame (returned ▸ ne))
    refine ⟨afterCut cut obs next, congrArg (· + 1) atIndex, rfl,
      ⟨reached, rep, snap, ?_, ?_, fun key hk => edge key hk (facts.prior key hk)⟩,
      fun key hk => edge key hk (through key hk)⟩
    · simpa only [afterCut, leftId, sentinel, link.before] using facts.left
    · simpa only [afterCut, rightId, sentinel, link.before] using facts.right
  | @refund index memory obs _ occurrence before hk route ih =>
    obtain ⟨cut, atIndex, atMemory, facts, through⟩ := ih
    have pre := before.trans atMemory.symm
    have atOcc := occurrence.trans atIndex.symm
    obtain ⟨writes, ok, amount, after⟩ := route.source
    rw [pre] at ok after
    obtain ⟨id, key, _, _⟩ := ((facts.prior obs.key hk).origin (opening obs.key hk)).2 (refund_selected ok)
    have apart : SeparationAt mappingBase (fullId id) := key ▸ addresses obs.key hk
    rw [key] at ok after
    have transfer := route.payout key
    rw [← paidBy] at transfer
    rw [atOcc, amount] at transfer
    have payment := refund_payment apart ok transfer
    have snapshot := refund_snapshot (n := writes.withdrawn) apart facts.snapshot
    have sentinel := refund_sentinel (m := cut.memory) (n := writes.withdrawn) apart
    let final : Cut := ⟨cut.occurrence + 1, obs.after, cut.book,
      ((readBid mappingBase cut.memory id).target id).entry :: cut.refunds⟩
    have edge {start : Cut} (k : Word) (tracked : keys k)
        (prior : Segment ctx k start cut) : Segment ctx k start final := by
      have receipt := route.receipt
      rw [atOcc, pre, key, amount] at receipt
      exact .refund prior receipt (after ▸ snapshot) facts.left facts.right (after ▸ payment)
        (after ▸ settle_owner ((addresses k tracked).keyScalars 7 (by decide)))
    refine ⟨final, congrArg (· + 1) atIndex, rfl,
      ⟨facts.reached, ?_, ?_, ?_, ?_, fun k tr => edge k tr (facts.prior k tr)⟩,
      fun k tr => edge k tr (through k tr)⟩
    · simpa only [final, after] using refund_rep (n := writes.withdrawn) apart facts.rep
    · simpa only [final, after] using snapshot
    · simpa only [final, after] using sentinel.1.trans facts.left
    · simpa only [final, after] using sentinel.2.trans facts.right
  | readOnly _ ih => exact ih
  | reverted attempted _ ih => simpa only [reverted_memory] using ih

theorem preview_guards {base : MappingBase} {m : Memory} {cap floor : Word} {fuel : Nat}
    {result : Clearing} (fresh : (readScalars m).finalized = false)
    (success : previewFinalization base m cap floor fuel = some result) :
    (readScalars m).closesAt.toNat ≠ 0 ∧ cap.toNat ≤ (readScalars m).targetLots.toNat ∧
    (readScalars m).repGrid.toNat ≠ 0 ∧ floor.toNat % (readScalars m).repGrid.toNat = 0 := by
  unfold previewFinalization Inv18.PublicView.run at success
  rw [ite_eq_right (by simp [fresh])] at success
  split at success
  · contradiction
  · rename_i h
    simp only [not_or, Nat.not_lt] at h
    exact ⟨h.1, h.2.1, h.2.2.1, Classical.byContradiction h.2.2.2⟩

theorem opening_mapping_frame {key : Word} (addresses : SeparationAt mappingBase key) :
    MappingFrame mappingBase key := by
  have outside (cell : Word) (apart : ∀ s : Word, s.toNat ≤ 18 → cell ≠ s) :
      cell ∉ Inv54.OpeningWrites.layout.slots := by
    change cell ∉ ([0, 1, 2, 3, 4, 5] : List Word)
    intro h
    simp only [List.mem_cons, List.not_mem_nil, or_false] at h
    rcases h with h | h | h | h | h | h <;> exact apart _ (by decide) h
  refine ⟨outside _ (fun s hs => (addresses.scalarNodes s hs 0 0 (by decide)).symm),
    outside _ (fun s hs => (addresses.scalarNodes s hs 0 1 (by decide)).symm),
    outside _ ?_, outside _ addresses.keyScalars⟩
  intro s hs
  change bidCell mappingBase 0 0 ≠ s
  exact (addresses.scalarBids s 0 0 hs (by decide)).symm

theorem catalogue {openAuth : OpenAuth} {opened : Inv54.OpeningWrites.Observation}
    {submitAuth : Observation → Prop} {refundAuth : RefundObservation → Prop}
    {keys : Word → Prop} {key : Word} {quoteIndex laterIndex : Nat}
    {quoteMemory laterMemory : Memory} {state : State}
    (opening : Inv54.OpeningWrites.Represented openAuth opened)
    (receipts : Receipts) (forkTime : ForkTimeReads)
    (tracked : keys key)
    (addresses : ∀ k, keys k → SeparationAt mappingBase k)
    (prior : Run (Inv54.OpeningWrites.context receipts openAuth opened forkTime (observedRefunds refundAuth))
      keys submitAuth refundAuth 0 opened.after quoteIndex quoteMemory)
    (suffix : Run (Inv54.OpeningWrites.context receipts openAuth opened forkTime (observedRefunds refundAuth))
      keys submitAuth refundAuth quoteIndex quoteMemory laterIndex laterMemory)
    (read : receipts.readQuote opened.auction quoteIndex quoteMemory key)
    (storage : quoteMemory = Inv54.QuoteRead.stateMemory state)
    (existing : fullOwner mappingBase quoteMemory key ≠ 0)
    (unsettled : readField settledField (quoteMemory (ownerCell mappingBase key)) = 0)
    (fuel : Nat) (enough : 131 ≤ fuel) :
    ∃ (atQuote last : Cut) (id : Id) (amount : Nat) (preview : Clearing) (lots ahead : Nat),
      atQuote.occurrence = quoteIndex ∧ atQuote.memory = quoteMemory ∧
      last.occurrence = laterIndex ∧ last.memory = laterMemory ∧
      key = fullId id ∧
      ReturnedBefore (Inv54.OpeningWrites.context receipts openAuth opened forkTime (observedRefunds refundAuth)) quoteIndex key ∧
      Inv54.QuoteRead.observed (fuel + 23) state key.toNat = some (encodeWord amount) ∧
      Inv54.QuoteRead.execute quoteMemory key (Inv54.QuoteRead.packedPrefix quoteMemory) = some amount ∧
      previewFinalization mappingBase quoteMemory opened.operandReads.target 0 138 = some preview ∧
      Inv54.CommittedHistory.fillAt mappingBase quoteMemory id preview = some lots ∧
      (0 < amount ↔ lots = 0) ∧
      Inv54.BidPrefix.run mappingBase laterMemory id 137 (Inv54.BidPrefix.rootId laterMemory) 0 = some ahead ∧
      (∀ cap floor : Nat, cap ≤ opened.operandReads.target.toNat → lots = 0 →
        min (ahead + bidWeight mappingBase laterMemory id)
          (Inv54.closeCount last.book.root cap opened.operandReads.inventory.toNat floor) -
        min ahead (Inv54.closeCount last.book.root cap opened.operandReads.inventory.toNat floor) = 0) ∧
      (∀ cap floor : Word, cap.toNat ≤ opened.operandReads.target.toNat →
        floor.toNat % opened.operandReads.grid.toNat = 0 → lots = 0 →
        ∃ result, previewFinalization mappingBase laterMemory cap floor 138 = some result ∧
          Inv54.CommittedHistory.fillAt mappingBase laterMemory id result = some 0) ∧
      (∀ (cap floor : Word) (result : Clearing),
        previewFinalization mappingBase laterMemory cap floor 138 = some result →
        cap.toNat ≤ opened.operandReads.target.toNat ∧
        floor.toNat % opened.operandReads.grid.toNat = 0 ∧
        (lots = 0 → Inv54.CommittedHistory.fillAt mappingBase laterMemory id result = some 0)) ∧
      (∀ (eligible : Bool) (call : EngineCall) (stored : Memory) (result : Clearing)
        (committed : CommittedFinalizations),
        runObserved mappingBase laterMemory opened.auction.controller.toNat
          opened.auction.controller.toNat eligible call = some (result, stored) →
        committed opened.auction laterIndex call laterMemory stored result →
        committed opened.auction laterIndex call laterMemory stored result ∧
        (readScalars stored).clearing = result ∧
        (0 < amount → position mappingBase stored id =
          some ((fullOwner mappingBase quoteMemory key).toNat, 0))) := by
  let ctx := Inv54.OpeningWrites.context receipts openAuth opened forkTime (observedRefunds refundAuth)
  have openedAt (k : Word) (hk : keys k) :
      Opening ctx.receipts ctx.auction ctx.base ctx.args opened.after k :=
    opening.opening receipts (opening_mapping_frame (addresses k hk))
  obtain ⟨snap, _, left, right, _⟩ := opening.genesis (opening_mapping_frame (addresses key tracked))
  have initial : Facts ctx keys opened.after (genesisCut opened.after) :=
    ⟨.genesis, opening_rep opening (addresses key tracked), snap, left, right, fun _ _ => .refl⟩
  obtain ⟨atQuote, qi, qm, facts, _⟩ := Run.extend rfl rfl tracked addresses openedAt initial prior
  have rest : Run ctx keys submitAuth refundAuth atQuote.occurrence atQuote.memory laterIndex laterMemory := by
    rwa [qi, qm]
  obtain ⟨last, li, lm, final, through⟩ := Run.extend rfl rfl tracked addresses openedAt facts rest
  have current := facts.prior key tracked
  have existsBid : fullOwner mappingBase atQuote.memory key ≠ 0 := qm ▸ existing
  obtain ⟨_, recover⟩ := current.origin (openedAt key tracked)
  obtain ⟨id, full, _, origin⟩ := recover existsBid
  have readAt : ctx.receipts.readQuote ctx.auction atQuote.occurrence atQuote.memory key := by
    change receipts.readQuote opened.auction atQuote.occurrence atQuote.memory key
    rwa [qi, qm]
  obtain ⟨id', amount, preview, lots, ahead, _, full', returned, _, amountRead, closeRead, fill,
    iffZero, rank, excludes, packed⟩ :=
    QuoteCut.catalogue (openedAt key tracked) current readAt (through key tracked)
      existsBid (qm ▸ unsettled)
  have same : id = id' := by
    simpa [fullId] using congrArg (fun w : Word => w.truncate 96) (full.symm.trans full')
  subst id'
  have member : ((readBid ctx.base atQuote.memory id).target id).entry ∈ atQuote.book.root.erase.entries := by
    cases origin with
    | admitted beforeTrace snapshot guards submission tail =>
      obtain ⟨added, _, _⟩ := Inv54.CommittedHistory.admitted_bid beforeTrace snapshot submission
      obtain ⟨_, _, retained, unchanged⟩ := tail.track
        (.submit beforeTrace snapshot guards submission) id added
      rwa [unchanged]
  have atState := qm.trans storage
  have represented := facts.snapshot.tree
  rw [atState] at represented amountRead
  change Inv54.CommittedHistory.quoteAt mappingBase (Inv54.QuoteRead.stateMemory state) id = some amount at amountRead
  have abi := (Inv54.QuoteWrapper.abi_return_of_represents facts.reached represented
    _ member id rfl fuel enough).1
  rw [amountRead] at abi
  have value : Inv54.QuoteRead.execute quoteMemory key (Inv54.QuoteRead.packedPrefix quoteMemory) =
      some amount := by
    rw [full, Inv54.QuoteRead.execute_quoteAt, storage, amountRead]
  have capWord : (readScalars atQuote.memory).targetLots = opened.operandReads.target :=
    BitVec.toNat_inj.mp facts.snapshot.termsMatch.cap
  rw [capWord, qm] at closeRead
  refine ⟨atQuote, last, id, amount, preview, lots, ahead, qi, qm, li, lm, full, qi ▸ returned,
    full ▸ abi, value, closeRead, qm ▸ fill, iffZero, lm ▸ rank, ?_, ?_, ?_, ?_⟩
  · intro cap floor smaller zero
    exact lm ▸ excludes cap floor smaller zero
  · intro cap floor smaller aligned zero
    exact lm ▸ packed cap floor smaller aligned zero
  · intro cap floor result success
    have readLast : previewFinalization mappingBase last.memory cap floor 138 = some result :=
      lm ▸ success
    obtain ⟨_, bounded, _, aligned⟩ := preview_guards final.snapshot.fresh readLast
    rw [final.snapshot.termsMatch.cap] at bounded
    rw [final.snapshot.termsMatch.grid] at aligned
    refine ⟨bounded, aligned, fun zero => ?_⟩
    obtain ⟨result', read', filled⟩ := packed cap floor bounded aligned zero
    change previewFinalization mappingBase last.memory cap floor 138 = some result' at read'
    rw [readLast] at read'
    cases read'
    exact lm ▸ filled

  · intro eligible call stored result committed success commit
    have apart : MappingApart mappingBase := by
      have outside (cell : Word) (sep : ∀ s : Word, s.toNat ≤ 18 → s ≠ cell) :
          cell ∉ Inv54.Finalization.changedCells := by
        intro h
        simp only [Inv54.Finalization.changedCells, List.mem_cons, List.not_mem_nil, or_false] at h
        rcases h with h | h | h | h | h | h | h <;> exact sep _ (by decide) h.symm
      exact ⟨fun i s hs => outside _ (fun cell hc => (addresses key tracked).scalarNodes cell hc i s hs),
        fun i s hs => outside _ (fun cell hc => (addresses key tracked).scalarBids cell i s hc hs)⟩
    have owner : (readBid mappingBase atQuote.memory id).owner ≠ 0 := by
      simpa [full] using existsBid
    have unspent : (readBid mappingBase atQuote.memory id).settled = false := by
      have raw := qm ▸ unsettled
      rw [full] at raw
      simp [ownerCell, readBid, bidField, bidCell, fullId, settledField] at raw ⊢
      simp [raw]
    have close := Inv54.CommittedHistory.committed_position origin
      (through key tracked).continuation owner unspent ((openedAt key tracked).setup facts.snapshot)
      apart (lm ▸ success) (li ▸ lm ▸ commit)
    obtain ⟨actual, _, _, quoted, _, _, _, _, clearing, zero⟩ := close
    rw [full, Inv54.QuoteRead.execute_quoteAt] at value
    have eq : actual = amount := Option.some.inj (quoted.symm.trans (qm ▸ value))
    refine ⟨commit, clearing, fun positive => ?_⟩
    simpa [full, qm] using! zero (eq.symm ▸ positive)

end Inv54.EngineHistory

#print axioms Inv54.EngineHistory.RefundRoute.public_result
#print axioms Inv54.EngineHistory.RefundRoute.selected_result
#print axioms Inv54.EngineHistory.reverted_memory
#print axioms Inv54.EngineHistory.Run.extend
#print axioms Inv54.EngineHistory.preview_guards
#print axioms Inv54.EngineHistory.opening_mapping_frame
#print axioms Inv54.EngineHistory.catalogue
#print axioms Inv54.EngineHistory.send_deltas
#print axioms Inv54.EngineHistory.RefundRoute.balance_deltas
#print axioms Inv54.EngineHistory.RefundRoute.payout
