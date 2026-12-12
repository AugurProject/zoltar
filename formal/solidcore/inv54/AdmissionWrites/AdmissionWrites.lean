import OpeningWrites
import Inv51Committed

set_option autoImplicit false

namespace Inv54.AdmissionWrites

open Inv51 Inv51.Storage Inv51.Insertion Inv18.PublicHistory Inv18.PublicView
open Inv54.QuoteCut
open Inv54.OpeningWrites (Store replay replay_frame ownerCell)

def depositCell : Word := 6

/-- Distinct resulting word addresses, including modular slot offsets.
    The public key can be wider than every allocated ID. -/
structure SeparationAt (base : MappingBase) (key : Word) : Prop where
  narrow : Insertion.Separation base
  scalarNodes : ∀ cell : Word, cell.toNat ≤ 18 → OutsideNodes base cell
  scalarBids : ∀ (cell : Word) (i : Id) (s : Nat), cell.toNat ≤ 18 → s < 3 →
    cell ≠ bidCell base i s
  keyNodes : OutsideNodes base (ownerCell base key)
  keyScalars : ∀ cell : Word, cell.toNat ≤ 18 → ownerCell base key ≠ cell
  keyBids : ∀ (i : Id) (s : Nat), s < 3 → key ≠ fullId i →
    ownerCell base key ≠ bidCell base i s

structure Observation where
  binding : AuctionBinding
  occurrence : Nat
  before : Memory
  after : Memory
  caller : BitVec 160
  lots : Word
  minimum : Word
  pullFrom : BitVec 160
  pullTo : BitVec 160
  pullAmount : Word
  controllerLot : Word
  engineSender : BitVec 160
  engineReceiver : BitVec 160
  bidder : BitVec 160
  engineLots : Word
  engineMinimum : Word
  time : Nat
  balance : Word
  forkRead : Word
  engineReturn : Word
  publicReturn : Word
  depositWord : Word
  published : Memory
  tail : List Store

def Observation.funded (obs : Observation) : Memory :=
  writeWord obs.before depositCell obs.depositWord

/-- Source projections of one successful ordinary call and its nested engine
    frame. Authentication supplies the actual observations and commit. -/
structure Route (auth : Observation → Prop) (base : MappingBase)
    (key : Word) (obs : Observation) : Prop where
  authenticated : auth obs
  parties : obs.pullFrom = obs.caller ∧ obs.pullTo = obs.binding.engine ∧
    obs.engineSender = obs.binding.controller ∧ obs.engineReceiver = obs.binding.engine ∧
    obs.bidder = obs.caller
  operands : obs.engineLots = obs.lots ∧ obs.engineMinimum = obs.minimum ∧
    obs.pullAmount.toNat = obs.lots.toNat * obs.controllerLot.toNat ∧
    obs.controllerLot = (readScalars obs.before).lotAttoEth
  floor : obs.binding.minimumCollateralAttoRepPerLot.toNat ≤ obs.minimum.toNat
  unforked : obs.forkRead = 0
  guards : ∃ writes, submitWrites base obs.before obs.bidder obs.time
    obs.engineLots obs.engineMinimum obs.balance = some writes
  deposit : obs.depositWord.toNat = scalar obs.before depositedField + obs.pullAmount.toNat
  insertion : Committed.Admission base obs.funded obs.bidder obs.engineMinimum obs.engineLots obs.published
  engineId : obs.engineReturn = BitVec.ofNat 256 (counter obs.funded + 1)
  forwarded : obs.publicReturn = obs.engineReturn
  committed : obs.after = replay obs.published obs.tail
  tailScalars : ∀ cell : Word, cell.toNat ≤ 18 → cell ∉ obs.tail.map Prod.fst
  tailNodes : ∀ (i : Id) (s : Nat), s < 3 → nodeCell base i s ∉ obs.tail.map Prod.fst
  tailBids : ∀ (i : Id) (s : Nat), s < 3 → bidCell base i s ∉ obs.tail.map Prod.fst
  tailKey : ownerCell base key ∉ obs.tail.map Prod.fst

private theorem scalar_word (m : Memory) (f : Field) (width : f.width = 256)
    (offset : f.offset = 0) : scalar m f = (m (BitVec.ofNat 256 f.slot)).toNat := by
  cases f
  subst_vars
  simp [scalar, readField]

private theorem deposit_of_success {base : MappingBase} {m : Memory} {caller : BitVec 160}
    {time : Nat} {lots minimum balance : Word} {w : BidWrites}
    (h : submitWrites base m caller time lots minimum balance = some w) :
    w.deposited = scalar m depositedField + lots.toNat * (readScalars m).lotAttoEth.toNat := by
  dsimp only [submitWrites] at h
  split at h
  · cases p : Inv18.PublicHistory.pricePrefix base m minimum.toNat 138 (Inv54.BidPrefix.rootId m) 0 <;>
      simp only [p, Option.bind_none, Option.bind_some] at h
    · contradiction
    split at h
    · cases b : Inv54.BidPrefix.add256 balance.toNat (scalar m withdrawnField) <;>
        simp only [b, Option.bind_none, Option.bind_some] at h
      · contradiction
      split at h
      · cases h
        rfl
      · contradiction
    · contradiction
  · contradiction

private theorem eraseWeight (t : Stored) (valid : t.valid) : t.erase.weight = t.lots := by
  induction t with
  | empty => rfl
  | node a h w l r il ir =>
    obtain ⟨_, cached, _, _, lv, rv⟩ := valid
    change l.erase.weight + a.2.2 + r.erase.weight = w
    rw [il lv, ir rv]
    exact cached.symm

private theorem represents {base : MappingBase} {m : Memory} {i : Id} {t : Stored}
    (rep : Rep base m i t) (valid : t.valid) :
    Inv54.BidPrefix.Represents base m i t.erase := by
  induction rep with
  | empty _ w => exact ⟨rfl, w⟩
  | @node j a h wNat li ri l r nz head left right offL offR apart il ir =>
    obtain ⟨entryEq, _, w, linkL, linkR⟩ := head
    obtain ⟨_, cached, _, _, lv, rv⟩ := valid
    have p := congrArg (fun e : Entry => e.2.1) entryEq
    refine ⟨nz, congrArg Prod.fst entryEq, ?_,
      congrArg (fun e : Entry => e.2.2) entryEq, ?_, ?_, ?_⟩
    · simpa [Inv54.BidPrefix.price, Inv54.BidPrefix.bidMinimumField, readField, entry, Insertion.price] using p
    · rw [show Inv54.BidPrefix.rawLots base m _ = weight base m _ from rfl, w, cached,
        eraseWeight l lv, eraseWeight r rv]
    · rw [← linkL] at il
      exact il lv
    · rw [← linkR] at ir
      exact ir rv

private theorem header (old : Word) (bidder : BitVec 160) :
    readField ownerField (replaceField bidHeader old (bidder.zeroExtend 176)) = bidder ∧
    readField settledField (replaceField bidHeader old (bidder.zeroExtend 176)) = 0 ∧
    readField feesRemovedField (replaceField bidHeader old (bidder.zeroExtend 176)) = 0 := by
  have lane (offset width : Nat) (inside : offset + width ≤ 176) :
      readField ⟨0, offset, width⟩ (replaceField bidHeader old (bidder.zeroExtend 176)) =
        (bidder.zeroExtend 176).extractLsb' offset width := by
    apply BitVec.eq_of_getLsbD_eq
    intro bit bound
    change bit < width at bound
    simp only [readField, BitVec.getLsbD_extractLsb', bound, decide_true, Bool.true_and]
    -- `BitVec 176` matches `BitVec bidHeader.width` only after unfolding.
    erw [replace_bit bidHeader old (bidder.zeroExtend 176) (offset + bit) (by omega)]
    simp [bidHeader, show offset + bit < 176 by omega]
  refine ⟨?_, ?_, ?_⟩
  · change readField ⟨0, 0, 160⟩ _ = bidder
    rw [lane _ _ (by decide)]
    apply BitVec.eq_of_getLsbD_eq
    intro bit bound
    simp [bound,
      show bit < 176 by omega]
  · change readField ⟨0, 160, 8⟩ _ = 0
    rw [lane _ _ (by decide)]
    apply BitVec.eq_of_getLsbD_eq
    intro bit bound
    simp [bound]
  · change readField ⟨0, 168, 8⟩ _ = 0
    rw [lane _ _ (by decide)]
    apply BitVec.eq_of_getLsbD_eq
    intro bit bound
    simp [bound,
      BitVec.getLsbD_of_ge bidder (168 + bit) (by omega)]

private theorem selectedRow {base : MappingBase} {m : Memory} {i : Id}
    {bidder : BitVec 160} {p lots : Word} (sep : Insertion.Separation base) :
    readBid base (writeBid base m i bidder p lots) i =
      ⟨bidder, false, false, lots.toNat, p.toNat⟩ := by
  have h : writeBid base m i bidder p lots (bidCell base i 0) =
      replaceField bidHeader (m (bidCell base i 0)) (bidder.zeroExtend 176) := by
    simp [writeBid, writeWord, sep.bids i i 0 1 (by decide) (by decide) (.inr (by decide)),
      sep.bids i i 0 2 (by decide) (by decide) (.inr (by decide))]
    exact Inv51.Storage.writeField_here _ _ _ _
  have e := writeBid_entry (m := m) (id := i) (b := bidder) (p := p) (l := lots) sep
  obtain ⟨owner, settled, fees⟩ := header (m (bidCell base i 0)) bidder
  simp only [readBid, bidField, ownerField, settledField, feesRemovedField] at *
  change Inv51.Insertion.entry _ _ _ = _ at e
  have w := congrArg (fun x : Entry => x.2.2) e
  have q := congrArg (fun x : Entry => x.2.1) e
  change bidWeight _ _ _ = _ at w
  have q' : Inv54.BidPrefix.price base (writeBid base m i bidder p lots) i = p.toNat := by
    simpa [Inv54.BidPrefix.price, Inv54.BidPrefix.bidMinimumField, readField, entry, Insertion.price] using q
  rw [h, owner, settled, fees, w, q']
  rfl

private theorem readBid_frame {base : MappingBase} {m n : Memory} {i : Id}
    (h : ∀ s, s < 3 → n (bidCell base i s) = m (bidCell base i s)) :
    readBid base n i = readBid base m i := by
  simp [readBid, bidField, ownerField, settledField, feesRemovedField, bidWeight, bidLots,
    Inv54.BidPrefix.price, Inv54.BidPrefix.bidMinimumField, h 0 (by decide), h 1 (by decide),
    h 2 (by decide)]

private theorem transport {base : MappingBase} {m n : Memory} {book : Auction}
    (rep : AuctionRep base m book) (count : n countCell = m countCell)
    (root : n rootCell = m rootCell) (rows : ∀ i, Same base m n i) :
    AuctionRep base n book := by
  refine ⟨by simpa only [counter, count] using rep.count, ?_, ?_⟩
  · rw [show rootId n = rootId m from congrArg (readField rootField) root]
    exact rep.tree.transport (fun i _ => rows i)
  · intro i hi
    simpa only [child, (rows i).1] using rep.unused i hi

/-- The extra packed insertion invariant starts at the same physical opening
    as the quote history, including unused links at every narrow ID. -/
theorem opening_rep {auth : Inv54.OpeningWrites.Observation → Prop}
    {obs : Inv54.OpeningWrites.Observation} {key : Word}
    (opening : Inv54.OpeningWrites.Represented auth obs)
    (addresses : SeparationAt Inv54.QuoteRead.mappingBase key) :
    AuctionRep Inv54.QuoteRead.mappingBase obs.after Inv54.genesis := by
  let base := Inv54.QuoteRead.mappingBase
  have apart (cell : Word) (different : ∀ s : Word, s.toNat ≤ 18 → cell ≠ s) :
      cell ∉ Inv54.OpeningWrites.layout.slots := by
    change cell ∉ ([0, 1, 2, 3, 4, 5] : List Word)
    intro member
    simp only [List.mem_cons, List.not_mem_nil, or_false] at member
    rcases member with h | h | h | h | h | h <;> exact different _ (by decide) h
  have node (i : Id) (s : Nat) (bound : s < 3) : obs.after (nodeCell base i s) = 0 :=
    opening.frame _ (apart _ (fun cell h => (addresses.scalarNodes cell h i s bound).symm))
  have links (i : Id) : (decodeNode base obs.after i).links = decodeLinks 0 := by
    simp only [decodeNode, node i 0 (by decide)]
  have count := opening.frame countCell (by decide)
  have root := opening.frame rootCell (by decide)
  refine ⟨?_, ?_, ?_⟩
  · change (obs.after countCell).toNat = 0
    rw [count]
    rfl
  · have zero : rootId obs.after = 0 := by
      unfold rootId
      rw [root]
      rfl
    rw [zero]
    apply Rep.empty
    · unfold height
      rw [links]
      rfl
    · change (decodeLots (obs.after (nodeCell base 0 1))).subtreeLots.toNat = 0
      rw [node 0 1 (by decide)]
      rfl
  · intro i _
    unfold child
    rw [links]
    exact ⟨rfl, rfl⟩

theorem Route.refines {auth : Observation → Prop} {ctx : Context} {key : Word}
    {obs : Observation} {book : Auction}
    (addresses : SeparationAt ctx.base key) (route : Route auth ctx.base key obs)
    (previous : Reachable book) (pre : AuctionRep ctx.base obs.before book)
    (snapshot : Snapshot ctx.terms ctx.base obs.before book) :
    ∃ next id writes,
      obs.publicReturn = fullId id ∧ Reachable next ∧ AuctionRep ctx.base obs.after next ∧
      Snapshot ctx.terms ctx.base obs.after next ∧
      Submission ctx.base obs.before obs.after book next obs.caller obs.time
        obs.lots obs.minimum obs.balance id writes ∧
      fullOwner ctx.base obs.after obs.publicReturn = obs.caller ∧
      readField settledField (obs.after (ownerCell ctx.base obs.publicReturn)) = 0 ∧
      (key ≠ obs.publicReturn → fullOwner ctx.base obs.after key = fullOwner ctx.base obs.before key) := by
  let base := ctx.base
  let id := newId obs.funded
  have fundedAt (cell : Word) (ne : cell ≠ depositCell) : obs.funded cell = obs.before cell :=
    ite_eq_right ne
  have fundedRows (i : Id) : Same base obs.before obs.funded i :=
    scalar_same (addresses.scalarNodes _ (by decide)) (fun i s hs => addresses.scalarBids _ i s (by decide) hs)
      fundedAt i
  have fundedRep := transport pre (fundedAt countCell (by decide))
    (fundedAt rootCell (by decide)) fundedRows
  obtain ⟨next, submitted, publishedRep⟩ :=
    submit_refines addresses.narrow previous fundedRep (route.insertion.toSubmit addresses.narrow.toSeparated)
  have tailAt (cell : Word) (away : cell ∉ obs.tail.map Prod.fst) :
      obs.after cell = obs.published cell := by
    rw [route.committed]
    exact replay_frame _ _ _ away
  have tailScalar (cell : Word) (bound : cell.toNat ≤ 18) : obs.after cell = obs.published cell :=
    tailAt cell (route.tailScalars cell bound)
  have tailBid (i : Id) (s : Nat) (bound : s < 3) :
      obs.after (bidCell base i s) = obs.published (bidCell base i s) :=
    tailAt _ (route.tailBids i s bound)
  have tailRows (i : Id) : Same base obs.published obs.after i := by
    refine ⟨?_, tailBid i⟩
    have keep (s : Nat) (hs : s < 3) : obs.after (nodeCell base i s) =
        obs.published (nodeCell base i s) := tailAt _ (route.tailNodes i s hs)
    simp only [decodeNode, keep 0 (by decide), keep 1 (by decide), keep 2 (by decide)]
  have post := transport publishedRep (tailScalar countCell (by decide))
    (tailScalar rootCell (by decide)) tailRows
  have reached : Reachable next := .submit previous submitted
  obtain ⟨writes, success⟩ := route.guards
  have successPublic := success
  rw [route.parties.2.2.2.2, route.operands.1, route.operands.2.1] at successPublic
  obtain ⟨count, _, row, _, _, _⟩ := submitWrites_facts success
  have deposit := deposit_of_success success
  let started := start base obs.funded id obs.bidder obs.engineMinimum obs.engineLots
  obtain ⟨out, result, cap, _, _, inserted, published⟩ :
      ∃ out result, counter obs.funded < bidLimit ∧ 0 < obs.engineLots.toNat ∧
        obs.engineLots.toNat < 2^128 ∧
        Committed.InsertWrites base started (rootId started) id out result ∧
        obs.published = publish result out := by
    have run := route.insertion
    generalize obs.published = final at run ⊢
    cases run with
    | success cap positive fit run => exact ⟨_, _, cap, positive, fit, run, rfl⟩
  have nodeOnly := ((Committed.insertWrites_iff addresses.narrow.toSeparated).mp inserted).outside
  have idNat : id.toNat = counter obs.funded + 1 := by
    unfold id newId
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt]
    unfold bidLimit at cap
    omega
  have returned : obs.publicReturn = fullId id := by
    rw [route.forwarded, route.engineId]
    apply BitVec.toNat_inj.mp
    rw [← idNat, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := id.isLt; omega)]
    simp [fullId]
    exact (Nat.mod_eq_of_lt (show id.toNat < 2^256 by have := id.isLt; omega)).symm
  have keyCount : id.toNat = writes.count := by
    rw [idNat, count, scalar_word _ _ rfl rfl]
    change (obs.funded countCell).toNat + 1 = _
    rw [fundedAt countCell (by decide)]
    rfl
  have afterCount : scalar obs.after countField = id.toNat := by
    rw [scalar_word _ _ rfl rfl]
    change (obs.after countCell).toNat = _
    erw [tailScalar _ (by decide), published, publish, writeField_elsewhere _ _ _ _ _ (by decide : countCell ≠ rootCell),
      nodeOnly _ addresses.narrow.countNodes]
    exact scalar_count addresses.narrow _ _ _
  have startAt (cell : Word) (cnt : cell ≠ countCell) (nodes : OutsideNodes base cell)
      (bids : ∀ s, s < 3 → cell ≠ bidCell base id s) : started cell = obs.funded cell := by
    unfold started start
    erw [node_at (by decide : nodeSubtreeLots.slot < 3) cell nodes,
      node_at (by decide : nodeHeight.slot < 3) cell nodes]
    unfold writeBid
    simp only [writeWord, ite_eq_right (bids 2 (by decide)), ite_eq_right (bids 1 (by decide))]
    erw [writeField_elsewhere _ _ _ _ _ (bids 0 (by decide))]
    exact ite_eq_right cnt
  have stable (cell : Word) (dep : cell ≠ depositCell) (cnt : cell ≠ countCell)
      (rt : cell ≠ rootCell) (nodes : OutsideNodes base cell)
      (bids : ∀ s, s < 3 → cell ≠ bidCell base id s)
      (tail : cell ∉ obs.tail.map Prod.fst) : obs.after cell = obs.before cell := by
    erw [tailAt _ tail, published, publish, writeField_elsewhere _ _ _ _ _ rt, nodeOnly _ nodes,
      startAt _ cnt nodes bids, fundedAt _ dep]
  have scalarFrame (cell : Word) (bound : cell.toNat ≤ 18) (dep : cell ≠ depositCell)
      (cnt : cell ≠ countCell) (rt : cell ≠ rootCell) : obs.after cell = obs.before cell :=
    stable cell dep cnt rt (addresses.scalarNodes _ bound)
      (fun s hs => addresses.scalarBids _ _ s bound hs) (route.tailScalars _ bound)
  have deposited : scalar obs.after depositedField = writes.deposited := by
    rw [scalar_word _ _ rfl rfl]
    change (obs.after depositCell).toNat = _
    have nodes : OutsideNodes base depositCell := addresses.scalarNodes _ (by decide)
    have bids (s : Nat) (hs : s < 3) : depositCell ≠ bidCell base id s :=
      addresses.scalarBids _ _ _ (by decide) hs
    erw [tailScalar _ (by decide), published, publish,
      writeField_elsewhere _ _ _ _ _ (by decide : depositCell ≠ rootCell),
      nodeOnly _ nodes, startAt _ (by decide) nodes bids,
      show obs.funded depositCell = obs.depositWord by simp [Observation.funded, writeWord],
      route.deposit, route.operands.2.2.1, route.operands.2.2.2, deposit, route.operands.1]
  have selected : readBid base obs.after id = writes.row := by
    rw [readBid_frame (tailBid id), published,
      readBid_frame (publish_same addresses.narrow id).2,
      readBid_frame (nodeOnly.bids addresses.narrow.toSeparated id), row]
    unfold started start
    erw [readBid_frame ((node_at (by decide : nodeSubtreeLots.slot < 3)).bids addresses.narrow.toSeparated id),
      readBid_frame ((node_at (by decide : nodeHeight.slot < 3)).bids addresses.narrow.toSeparated id)]
    exact selectedRow addresses.narrow
  have otherRow (i : Id) (ne : i ≠ id) : readBid base obs.after i = readBid base obs.before i := by
    rw [readBid_frame (tailBid i), published, readBid_frame (publish_same addresses.narrow i).2,
      readBid_frame (nodeOnly.bids addresses.narrow.toSeparated i),
      readBid_frame (start_other addresses.narrow ne).2, readBid_frame (fundedRows i).2]
  have valid := (Inv51.catalogue reached).1
  have postSnapshot : Snapshot ctx.terms base obs.after next := by
    refine ⟨represents post.tree valid, ?_, ?_, ?_, ?_⟩
    · rw [scalar_word _ countField rfl rfl]
      exact post.count
    · constructor
      · change (obs.after 0).toNat = _
        rw [scalarFrame 0 (by decide) (by decide) (by decide) (by decide)]
        exact snapshot.termsMatch.deadline
      · change (obs.after 1).toNat = _
        rw [scalarFrame 1 (by decide) (by decide) (by decide) (by decide)]
        exact snapshot.termsMatch.lotValue
      · change (obs.after 2).toNat = _
        rw [scalarFrame 2 (by decide) (by decide) (by decide) (by decide)]
        exact snapshot.termsMatch.cap
      · change (obs.after 3).toNat = _
        rw [scalarFrame 3 (by decide) (by decide) (by decide) (by decide)]
        exact snapshot.termsMatch.inventory
      · change (obs.after 5).toNat = _
        rw [scalarFrame 5 (by decide) (by decide) (by decide) (by decide)]
        exact snapshot.termsMatch.grid
    · change decide (readField ⟨9, 0, 8⟩ (obs.after 9) ≠ 0) = false
      rw [scalarFrame 9 (by decide) (by decide) (by decide) (by decide)]
      exact snapshot.fresh
    · rw [otherRow 0 (by
        intro eq
        have h := congrArg BitVec.toNat eq
        rw [idNat] at h
        contradiction)]
      exact snapshot.zeroOwner
  have insertedBook : next.root = book.root.insert ((readBid base obs.after id).target id).entry ∧
      next.root.lots ≤ lotLimit := by
    rw [selected, row]
    have keyNat : id.toNat = book.bidCount + 1 := idNat.trans (congrArg (· + 1) fundedRep.count)
    dsimp only [Auction.submit] at submitted
    split at submitted
    · rename_i checks
      have eq := Option.some.inj submitted
      refine ⟨?_, ?_⟩
      · simpa [BidRow.target, keyNat] using (congrArg Auction.root eq).symm
      · rw [← eq]
        exact checks.2.2
    · contradiction
  refine ⟨next, id, writes, returned, reached, post, postSnapshot,
    ⟨successPublic, keyCount, afterCount.trans keyCount, deposited, selected, insertedBook.1,
      insertedBook.2, ?_, fun i ne => congrArg BidRow.owner (otherRow i ne),
      fun i ne => congrArg BidRow.settled (otherRow i ne)⟩, ?_, ?_, ?_⟩
  · rw [scalar_word _ _ rfl rfl, scalar_word _ _ rfl rfl]
    exact congrArg BitVec.toNat (scalarFrame 7 (by decide) (by decide) (by decide) (by decide))
  · rw [returned, fullOwner_key, selected, row, route.parties.2.2.2.2]
  · have settled := congrArg BidRow.settled (selected.trans row)
    rw [returned]
    simp [readBid, bidField, settledField, ownerCell, fullId, bidCell] at settled ⊢
    -- Lean 4.36 finds no `LawfulBEq` for this field width; read the `bne` through `decide`.
    simp only [bne, Bool.not_eq_false'] at settled
    exact of_decide_eq_true settled
  · intro different
    change readField ownerField (obs.after (ownerCell base key)) =
      readField ownerField (obs.before (ownerCell base key))
    rw [show obs.after (ownerCell base key) = obs.before (ownerCell base key) from
      stable _ (addresses.keyScalars _ (by decide)) (addresses.keyScalars _ (by decide))
        (addresses.keyScalars _ (by decide)) addresses.keyNodes
        (fun s bound => addresses.keyBids _ s bound (returned ▸ different)) route.tailKey]

/-- The observed frame is attached to the same chronological edge that the
    journal and fork read name. Return data is attached before narrowing. -/
structure AtCut (ctx : Context) (cut : Cut) (obs : Observation) : Prop where
  binding : obs.binding = ctx.auction
  occurrence : obs.occurrence = cut.occurrence
  before : obs.before = cut.memory
  forkRead : ctx.forkTime cut.occurrence ctx.auction.zoltar ctx.auction.universeId = obs.forkRead
  receipt : ctx.receipts.submitted obs.binding obs.occurrence obs.before obs.after
    obs.caller obs.time obs.lots obs.minimum obs.balance obs.publicReturn

def afterCut (cut : Cut) (obs : Observation) (next : Auction) : Cut :=
  ⟨cut.occurrence + 1, obs.after, next, cut.refunds⟩

theorem Route.extend {auth : Observation → Prop} {ctx : Context} {key : Word}
    {obs : Observation} {first cut : Cut}
    (addresses : SeparationAt ctx.base key) (route : Route auth ctx.base key obs)
    (link : AtCut ctx cut obs) (prior : Segment ctx key first cut)
    (previous : Reachable cut.book) (pre : AuctionRep ctx.base cut.memory cut.book)
    (snapshot : Snapshot ctx.terms ctx.base cut.memory cut.book) :
    ∃ next id, obs.publicReturn = fullId id ∧
      Segment ctx key first (afterCut cut obs next) ∧
      Reachable next ∧ AuctionRep ctx.base obs.after next ∧
      Snapshot ctx.terms ctx.base obs.after next ∧
      fullOwner ctx.base obs.after obs.publicReturn = obs.caller ∧
      readField settledField (obs.after (ownerCell ctx.base obs.publicReturn)) = 0 := by
  obtain ⟨next, id, writes, returned, reached, rep, post, step, owner, settled, frame⟩ :=
    route.refines addresses previous (link.before ▸ pre) (link.before ▸ snapshot)
  have receipt := link.receipt
  rw [link.binding, link.occurrence, link.before, returned] at receipt
  have guards : ControllerAdmission ctx.auction ctx.forkTime cut.occurrence obs.minimum :=
    ⟨link.forkRead.trans route.unforked, link.binding ▸ route.floor⟩
  have actual := link.before ▸ step
  exact ⟨next, id, returned, .submit prior receipt post guards actual
    (fun ne => link.before ▸ frame (returned ▸ ne)), reached, rep, post, owner, settled⟩

/-- Apply the opening-to-ABI theorem at the boundary of this admission.
    The read calldata is the observed public return word. -/
theorem abi_return_after_admission {openAuth : Inv54.OpeningWrites.Observation → Prop}
    {opened : Inv54.OpeningWrites.Observation}
    {auth : Observation → Prop} {obs : Observation} {cut : Cut}
    {state : SolidCore.Solidity.Source.State}
    (opening : Inv54.OpeningWrites.Represented openAuth opened)
    (later : Receipts) (forkTime : ForkTimeReads) (paid : CommittedRefunds)
    (openingApart : Inv54.OpeningWrites.MappingFrame Inv54.QuoteRead.mappingBase obs.publicReturn)
    (addresses : SeparationAt Inv54.QuoteRead.mappingBase obs.publicReturn)
    (route : Route auth Inv54.QuoteRead.mappingBase obs.publicReturn obs)
    (link : AtCut (Inv54.OpeningWrites.context later openAuth opened forkTime paid) cut obs)
    (prior : Segment (Inv54.OpeningWrites.context later openAuth opened forkTime paid)
      obs.publicReturn (genesisCut opened.after) cut)
    (pre : AuctionRep Inv54.QuoteRead.mappingBase cut.memory cut.book)
    (storage : obs.after = Inv54.QuoteRead.stateMemory state)
    (read : later.readQuote opened.auction (cut.occurrence + 1) obs.after obs.publicReturn)
    (nonzero : obs.caller ≠ 0)
    (fuel : Nat) (enough : 131 ≤ fuel) :
    ∃ next id amount preview lots,
      Segment (Inv54.OpeningWrites.context later openAuth opened forkTime paid)
        obs.publicReturn (genesisCut opened.after) (afterCut cut obs next) ∧
      obs.publicReturn = fullId id ∧
      ReturnedBefore (Inv54.OpeningWrites.context later openAuth opened forkTime paid)
        (cut.occurrence + 1) obs.publicReturn ∧
      Inv54.QuoteRead.observed (fuel + 23) state obs.publicReturn.toNat =
        some (SolidCore.Solidity.Source.ABI.encodeWord amount) ∧
      previewFinalization Inv54.QuoteRead.mappingBase obs.after opened.operandReads.target 0 138 =
        some preview ∧
      Inv54.CommittedHistory.fillAt Inv54.QuoteRead.mappingBase obs.after id preview = some lots ∧
      (0 < amount ↔ lots = 0) := by
  have initial := opening.opening later openingApart
  have history := (prior.origin initial).1.history
  have previous := (Inv18.Book.StorageRows.admission_facts history.2.1.admissions).1
  obtain ⟨next, _, _, extended, _, _, _, owner, settled⟩ :=
    route.extend addresses link prior previous pre history.1
  obtain ⟨id, amount, preview, lots, _, key, _, abi, previewRead, fill, eligible, _, _, _⟩ :=
    Inv54.OpeningWrites.abi_return_from_open opening later forkTime paid openingApart
      (atQuote := afterCut cut obs next) storage extended read .refl (owner ▸ nonzero) settled fuel enough
  have receipt := link.receipt
  rw [link.binding, link.occurrence, link.before] at receipt
  refine ⟨next, id, amount, preview, lots, extended, key,
    ⟨cut.occurrence, cut.memory, obs.after, obs.caller, obs.time, obs.lots, obs.minimum,
      obs.balance, Nat.lt_succ_self _, receipt⟩, abi, previewRead, fill, eligible⟩

private theorem append {ctx : Context} {key : Word} {first middle last : Cut}
    (prior : Segment ctx key first middle) (through : Segment ctx key middle last) :
    Segment ctx key first last := by
  induction through with
  | refl => exact prior
  | submit _ receipt snapshot guards step frame ih =>
    exact .submit ih receipt snapshot guards step frame
  | refund _ receipt snapshot left right payment frame ih =>
    exact .refund ih receipt snapshot left right payment frame

private theorem chronological {ctx : Context} {key : Word} {a b : Cut}
    (segment : Segment ctx key a b) : a.occurrence ≤ b.occurrence := by
  induction segment with
  | refl => exact Nat.le_refl _
  | submit _ _ _ _ _ _ ih => exact Nat.le_trans ih (Nat.le_succ _)
  | refund _ _ _ _ _ _ _ ih => exact Nat.le_trans ih (Nat.le_succ _)

/-- The admitted key can be quoted after intervening mutations, including a
    later admission that excludes it. The receipt witness still names this
    observation's occurrence. -/
theorem abi_return_at_later_cut {openAuth : Inv54.OpeningWrites.Observation → Prop}
    {opened : Inv54.OpeningWrites.Observation}
    {auth : Observation → Prop} {obs : Observation} {cut : Cut}
    (opening : Inv54.OpeningWrites.Represented openAuth opened)
    (later : Receipts) (forkTime : ForkTimeReads) (paid : CommittedRefunds)
    (openingApart : Inv54.OpeningWrites.MappingFrame Inv54.QuoteRead.mappingBase obs.publicReturn)
    (addresses : SeparationAt Inv54.QuoteRead.mappingBase obs.publicReturn)
    (route : Route auth Inv54.QuoteRead.mappingBase obs.publicReturn obs) :
    let ctx := Inv54.OpeningWrites.context later openAuth opened forkTime paid
    let key := obs.publicReturn
    AtCut ctx cut obs →
    Segment ctx key (genesisCut opened.after) cut →
    AuctionRep ctx.base cut.memory cut.book →
    ∃ next, Segment ctx key (genesisCut opened.after) (afterCut cut obs next) ∧
      ∀ {atQuote last : Cut} {state : SolidCore.Solidity.Source.State},
        Segment ctx key (afterCut cut obs next) atQuote →
        atQuote.memory = Inv54.QuoteRead.stateMemory state →
        later.readQuote opened.auction atQuote.occurrence atQuote.memory key →
        Segment ctx key atQuote last →
        fullOwner ctx.base atQuote.memory key ≠ 0 →
        readField settledField (atQuote.memory (ownerCell ctx.base key)) = 0 →
        ∀ fuel, 131 ≤ fuel →
        ∃ id amount preview lots ahead,
          key = fullId id ∧ cut.occurrence < atQuote.occurrence ∧
          ctx.receipts.submitted ctx.auction cut.occurrence cut.memory obs.after obs.caller obs.time
            obs.lots obs.minimum obs.balance key ∧
          Inv54.QuoteRead.observed (fuel + 23) state key.toNat =
            some (SolidCore.Solidity.Source.ABI.encodeWord amount) ∧
          previewFinalization ctx.base atQuote.memory opened.operandReads.target 0 138 = some preview ∧
          Inv54.CommittedHistory.fillAt ctx.base atQuote.memory id preview = some lots ∧
          (0 < amount ↔ lots = 0) ∧
          Inv54.BidPrefix.run ctx.base last.memory id 137 (Inv54.BidPrefix.rootId last.memory) 0 = some ahead ∧
          (∀ cap floor : Nat, cap ≤ opened.operandReads.target.toNat → lots = 0 →
            min (ahead + bidWeight ctx.base last.memory id)
              (Inv54.closeCount last.book.root cap opened.operandReads.inventory.toNat floor) -
            min ahead (Inv54.closeCount last.book.root cap opened.operandReads.inventory.toNat floor) = 0) ∧
          (∀ cap floor : Word, cap.toNat ≤ opened.operandReads.target.toNat →
            floor.toNat % opened.operandReads.grid.toNat = 0 → lots = 0 →
            ∃ result, previewFinalization ctx.base last.memory cap floor 138 = some result ∧
              Inv54.CommittedHistory.fillAt ctx.base last.memory id result = some 0) := by
  dsimp only
  intro link prior pre
  have initial := opening.opening later openingApart
  have history := (prior.origin initial).1.history
  have previous := (Inv18.Book.StorageRows.admission_facts history.2.1.admissions).1
  obtain ⟨next, _, _, edge, _, _, _, _, _⟩ :=
    route.extend addresses link prior previous pre history.1
  refine ⟨next, edge, ?_⟩
  intro atQuote last state through storage read suffix existing unsettled fuel enough
  obtain ⟨id, amount, preview, lots, ahead, key, _, abi, previewRead, fill, eligible, rank, excludes, packed⟩ :=
    Inv54.OpeningWrites.abi_return_from_open opening later forkTime paid openingApart
      storage (append edge through) read suffix existing unsettled fuel enough
  have receipt := link.receipt
  rw [link.binding, link.occurrence, link.before] at receipt
  exact ⟨id, amount, preview, lots, ahead, key, chronological through, receipt,
    abi, previewRead, fill, eligible, rank, excludes, packed⟩

end Inv54.AdmissionWrites

#print axioms Inv54.AdmissionWrites.opening_rep
#print axioms Inv54.AdmissionWrites.Route.refines
#print axioms Inv54.AdmissionWrites.Route.extend
#print axioms Inv54.AdmissionWrites.abi_return_after_admission
#print axioms Inv54.AdmissionWrites.abi_return_at_later_cut
