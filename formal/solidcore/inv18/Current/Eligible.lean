import RefundRead

set_option autoImplicit false

namespace Inv18.Eligible

open Inv51 Inv51.Storage Inv54 Inv54.Lifecycle
open Inv54.BidPrefix (Represents rootId)
open Inv18.Book.StorageRows (admission_facts)
open Inv18.LotAt (select select_iff demand_entries)
open Inv18.OrdinalPrices (selectedMinimum)
open FixedPrefix (PrefixFeasible)

private theorem demand_filter_le (keep : Entry → Bool) (entries : List Entry) :
    demand (entries.filter keep) ≤ demand entries := by
  induction entries with
  | nil => exact Nat.le_refl _
  | cons bid tail ih =>
    cases h : keep bid <;> simp [h, demand] at ih ⊢ <;> omega

private theorem select_exists (entries : List Entry) (ordinal : Nat)
    (positive : 0 < ordinal) (inRange : ordinal ≤ demand entries) :
    ∃ bid, select ordinal entries = some bid := by
  induction entries generalizing ordinal with
  | nil => simp [demand] at inRange; omega
  | cons bid tail ih =>
    change ordinal ≤ bid.2.2 + demand tail at inRange
    rw [select]
    split
    · exact ⟨bid, rfl⟩
    · exact ih _ (by omega) (by omega)

private theorem select_in_range (entries : List Entry) {ordinal : Nat} {bid : Entry}
    (picked : select ordinal entries = some bid) : ordinal ≤ demand entries := by
  induction entries generalizing ordinal with
  | nil => simp [select] at picked
  | cons head tail ih =>
    change ordinal ≤ head.2.2 + demand tail
    rw [select] at picked
    split at picked
    · omega
    · have bound := ih picked
      omega

private theorem filtered_order (keep : Entry → Bool) (entries : List Entry)
    (sorted : entries.Pairwise precedes) {i j : Nat} {a b : Entry}
    (positive : 0 < i) (order : i ≤ j)
    (raw : select i entries = some a) (filtered : select j (entries.filter keep) = some b) :
    a.2.1 ≤ b.2.1 := by
  induction entries generalizing i j with
  | nil => simp [select] at raw
  | cons head tail ih =>
    obtain ⟨headBefore, tailSorted⟩ := List.pairwise_cons.mp sorted
    have headLe (member : b ∈ tail) : head.2.1 ≤ b.2.1 := by
      have forward := headBefore b member
      unfold precedes before at forward
      omega
    by_cases inHead : i ≤ head.2.2
    · simp [select, inHead] at raw
      subst a
      cases h : keep head with
      | false =>
        simp only [List.filter_cons, h, Bool.false_eq_true, ite_false] at filtered
        exact headLe (List.mem_filter.mp
          ((select_iff _ (tailSorted.filter _) _ (by omega) b).mp filtered).1).1
      | true =>
        simp only [List.filter_cons, h, ite_true, select] at filtered
        split at filtered
        · cases filtered; exact Nat.le_refl _
        · exact headLe (List.mem_filter.mp
            ((select_iff _ (tailSorted.filter _) _ (by omega) b).mp filtered).1).1
    · simp only [select, ite_eq_right inHead] at raw
      cases h : keep head with
      | false =>
        simp only [List.filter_cons, h, Bool.false_eq_true, ite_false] at filtered
        exact ih tailSorted (by omega) (by omega) raw filtered
      | true =>
        have later : ¬ j ≤ head.2.2 := by omega
        simp only [List.filter_cons, h, ite_true, select, ite_eq_right later] at filtered
        exact ih tailSorted (by omega) (by omega) raw filtered

/-- At the same positive ordinal, deletion from a sorted book can only
    increase the minimum. Equal prices need no strict price inequality. -/
theorem minimum_le_filtered (keep : Entry → Bool) (entries : List Entry)
    (sorted : entries.Pairwise precedes) (ordinal : Nat) (positive : 0 < ordinal)
    (inRange : ordinal ≤ demand (entries.filter keep)) :
    selectedMinimum entries ordinal ≤ selectedMinimum (entries.filter keep) ordinal := by
  obtain ⟨a, raw⟩ := select_exists entries ordinal positive
    (Nat.le_trans inRange (demand_filter_le keep entries))
  obtain ⟨b, filtered⟩ := select_exists (entries.filter keep) ordinal positive inRange
  simpa [selectedMinimum, raw, filtered] using
    filtered_order keep entries sorted positive (Nat.le_refl _) raw filtered

private theorem rank_le_of_precedes (entries : List Entry) {a b : Entry}
    (ordered : precedes a b) : rank a entries ≤ rank b entries := by
  induction entries with
  | nil => exact Nat.le_refl _
  | cons head tail ih =>
    by_cases earlier : precedes head a
    · have alsoEarlier : precedes head b :=
        before_trans _ _ _ _ _ _ earlier ordered
      simpa [rank, demand, earlier, alsoEarlier] using Nat.add_le_add_left ih head.2.2
    · by_cases alsoEarlier : precedes head b
      · simpa [rank, demand, earlier, alsoEarlier] using
          Nat.le_trans ih (Nat.le_add_left (rank b tail) head.2.2)
      · simpa [rank, demand, earlier, alsoEarlier] using ih

/-- A removed bid starts after every ordinal through the fill. Hence neither
    the selected bid nor any of its predecessors can have been removed. -/
theorem select_filter_through (keep : Entry → Bool) (entries : List Entry)
    (sorted : entries.Pairwise precedes) (fill ordinal : Nat)
    (excluded : ∀ bid ∈ entries, keep bid = false → fill ≤ rank bid entries)
    (positive : 0 < ordinal) (through : ordinal ≤ fill) (inRange : ordinal ≤ demand entries) :
    ∃ bid, select ordinal entries = some bid ∧ select ordinal (entries.filter keep) = some bid := by
  obtain ⟨bid, picked⟩ := select_exists entries ordinal positive inRange
  obtain ⟨mem, lower, upper⟩ := (select_iff _ sorted _ positive _).mp picked
  have retained (b : Entry) (member : b ∈ entries) (le : rank b entries ≤ rank bid entries) :
      keep b = true := by
    cases h : keep b with
    | true => rfl
    | false => have after := excluded b member h; omega
  have rankEq : rank bid (entries.filter keep) = rank bid entries := by
    unfold rank
    have commute : (entries.filter keep).filter (fun b => decide (precedes b bid)) =
        (entries.filter (fun b => decide (precedes b bid))).filter keep := by
      simp only [List.filter_filter, Bool.and_comm]
    rw [commute]
    congr 1
    exact List.filter_eq_self.mpr fun b h => by
      obtain ⟨member, earlier⟩ := List.mem_filter.mp h
      exact retained b member (rank_le_of_precedes entries (of_decide_eq_true earlier))
  have filteredMember := List.mem_filter.mpr ⟨mem, retained bid mem (Nat.le_refl _)⟩
  exact ⟨bid, picked, (select_iff _ (sorted.filter _) _ positive bid).mpr
    ⟨filteredMember, rankEq.symm ▸ lower, rankEq.symm ▸ upper⟩⟩

open Inv18.PublicView (Bound readScalars previewFinalization expected_fill)

/-- Auction scalars tied to the same immutable opening terms throughout the trace.
    The deadline and inventory are words of the clone binding. -/
structure MatchesTerms (terms : Terms) (bound : Bound) (memory : Memory) : Prop where
  deadline : (readScalars bound memory).closesAt.toNat = terms.deadline
  lotValue : (readScalars bound memory).lotAttoEth.toNat = terms.lotValue
  cap : (readScalars bound memory).targetLots.toNat = terms.cap
  inventory : (readScalars bound memory).inventoryAttoRep.toNat = terms.inventory
  grid : (readScalars bound memory).repGrid.toNat = terms.grid

/-- An abstract execution from genesis up to the fresh preview. Submissions
    preserve the refund log. Only a successful refund step can extend it.
    Absence from the log supplies the target's unsettled bit. -/
inductive OpenHistory (terms : Terms) (base : MappingBase) (bound : Bound) : Auction → List Entry → Prop
  | start : OpenHistory terms base bound genesis []
  | submit {book next : Auction} {events : List Entry} {price lots : Nat} :
      OpenHistory terms base bound book events → 0 < price → book.submit price lots = some next →
      OpenHistory terms base bound next events
  | refundBid {book : Auction} {events : List Entry} (previous : OpenHistory terms base bound book events)
      (target : Target) (unsettled : target.entry.1 ∉ events.map Prod.fst)
      (memory : Memory) (bidId : Id) (key : bidId.toNat = target.entry.1)
      (member : target.entry ∈ book.root.erase.entries)
      (represented : Represents base memory (rootId memory) book.root.erase)
      (scalars : MatchesTerms terms bound memory) (fresh : (readScalars bound memory).finalized = false)
      (bidder recipient ahead amount : Nat)
      (prefixRead : BidPrefix.run base memory bidId 137 (rootId memory) 0 = some ahead)
      (success : refund terms target ⟨book, false⟩ bidder recipient ahead = some (amount, ⟨book, true⟩)) :
      OpenHistory terms base bound book (target.entry :: events)

theorem OpenHistory.admissions {terms : Terms} {base : MappingBase} {bound : Bound}
    {book : Auction} {events : List Entry} (history : OpenHistory terms base bound book events) :
    Extension genesis book := by
  induction history with
  | start => exact .refl
  | submit _ positive success ih => exact .submit ih positive success
  | refundBid _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ ih => exact ih

private theorem same_key {entries : List Entry} (unique : (entries.map Prod.fst).Nodup)
    {a b : Entry} (ha : a ∈ entries) (hb : b ∈ entries) (key : a.1 = b.1) : a = b := by
  induction entries with
  | nil => simp at ha
  | cons head tail ih =>
    obtain ⟨absent, tailUnique⟩ := List.nodup_cons.mp unique
    rcases List.mem_cons.mp ha with aHead | ha
    · subst a
      rcases List.mem_cons.mp hb with bHead | hb
      · exact bHead.symm
      · exact False.elim (absent (key.symm ▸ List.mem_map_of_mem hb))
    · rcases List.mem_cons.mp hb with bHead | hb
      · subst b
        exact False.elim (absent (key ▸ List.mem_map_of_mem ha))
      · exact ih tailUnique ha hb

private theorem extension_retains {initial book : Auction}
    (initialReachable : Reachable initial) (extension : Extension initial book)
    {bid : Entry} (member : bid ∈ initial.root.erase.entries) :
    bid ∈ book.root.erase.entries := by
  have result : Reachable book ∧ bid ∈ book.root.erase.entries := by
    induction extension with
    | refl => exact ⟨initialReachable, member⟩
    | @submit previous next price lots _ _ success ih =>
      refine ⟨.submit ih.1 success, ?_⟩
      obtain ⟨_, tree, root, _⟩ := reachable_invariant ih.1
      let added : Entry := (previous.bidCount + 1, price, lots)
      change (if previous.bidCount < bidLimit ∧ 0 < lots ∧
        (previous.root.insert added).lots ≤ lotLimit then
        some ⟨added.1, previous.root.insert added⟩ else none) = some next at success
      split at success
      · cases success
        have old := ih.2
        simp only [root, encoded_insert, (encoded_metadata _).1] at old ⊢
        exact (insert_entries added tree).mem_iff.mpr (List.mem_cons_of_mem _ old)
      · cases success
  exact result.2

private theorem Extension.trans {a b c : Auction}
    (first : Extension a b) (second : Extension b c) : Extension a c := by
  induction second with
  | refl => exact first
  | submit _ positive success ih => exact .submit ih positive success

private theorem raw_count_eq (book : Auction) (cap inventory floor : Nat) :
    closeCount book.root cap inventory floor = funded cap inventory floor book.root 0 := by
  by_cases zero : cap = 0
  · subst cap
    simp only [closeCount, ite_true]
    induction book.root with
    | empty => rfl
    | node entry height lots left right ihLeft _ =>
      simp only [funded, capacity, Nat.zero_min, Nat.zero_add, Nat.zero_le, ite_true]
      split
      · exact ihLeft
      · rfl
  · simp [closeCount, zero]

private theorem refund_rank {terms : Terms} {base : MappingBase} {closing : Memory}
    {book finalBook : Auction} (target : Target) (opening : Memory)
    (bidId : Id) (key : bidId.toNat = target.entry.1)
    (history : Extension genesis book) (later : Extension book finalBook)
    (member : target.entry ∈ book.root.erase.entries)
    (openingRep : Represents base opening (rootId opening) book.root.erase)
    (closingRep : Represents base closing (rootId closing) finalBook.root.erase)
    (lotValuePos : 0 < terms.lotValue) (cap floor : Nat) (capLe : cap ≤ terms.cap)
    (bidder recipient ahead amount : Nat)
    (prefixRead : BidPrefix.run base opening bidId 137 (rootId opening) 0 = some ahead)
    (success : refund terms target ⟨book, false⟩ bidder recipient ahead = some (amount, ⟨book, true⟩)) :
    funded cap terms.inventory floor finalBook.root 0 ≤ rank target.entry finalBook.root.erase.entries := by
  have guard : 0 < earlyQuote terms target false false ahead := by
    simp only [refund] at success
    split at success
    · rename_i h
      exact Nat.pos_of_ne_zero h.2.2.2
    · cases success
  have owner : target.owner ≠ 0 := by
    intro missing
    simp [earlyQuote, missing] at guard
  obtain ⟨before, after, beforeRead, afterRead, quote, persists, _⟩ :=
    Composition.quote_refund_then_position terms target base opening closing bidId key ⟨book, false⟩
      finalBook history later member openingRep closingRep owner rfl lotValuePos
  have beforeEq := Option.some.inj (prefixRead.symm.trans beforeRead)
  have openingReachable := (admission_facts history).1
  have finalMember := extension_retains openingReachable later member
  obtain ⟨reachable, positive⟩ := admission_facts (Extension.trans history later)
  have afterEq := Option.some.inj (afterRead.symm.trans
    (BidPrefix.represented_prefix reachable closingRep target.entry finalMember bidId key 137 (by decide)))
  have excluded := persists cap floor capLe (quote.mp (beforeEq ▸ guard))
  rw [afterEq] at excluded
  unfold closeFill at excluded
  rw [raw_count_eq] at excluded
  dsimp only at excluded
  have lotsPos := (positive _ finalMember).2
  omega

private theorem recorded_rank {terms : Terms} {base : MappingBase} {bound : Bound} {closing : Memory}
    {book finalBook : Auction} {events : List Entry} {bid : Entry}
    (history : OpenHistory terms base bound book events) (later : Extension book finalBook)
    (represented : Represents base closing (rootId closing) finalBook.root.erase)
    (lotValuePos : 0 < terms.lotValue) (cap floor : Nat) (capLe : cap ≤ terms.cap)
    (recorded : bid ∈ events) :
    funded cap terms.inventory floor finalBook.root 0 ≤ rank bid finalBook.root.erase.entries := by
  induction history with
  | start => simp at recorded
  | submit _ positive success ih =>
    exact ih (Extension.trans (.submit .refl positive success) later) recorded
  | refundBid previous target _ opening bidId key member openingRep _ _ bidder recipient ahead amount read success ih =>
    rcases List.mem_cons.mp recorded with rfl | earlier
    · exact refund_rank target opening bidId key previous.admissions later member openingRep
        represented lotValuePos cap floor capLe bidder recipient ahead amount read success
    · exact ih later earlier

private theorem recorded_member {terms : Terms} {base : MappingBase} {bound : Bound}
    {book : Auction} {events : List Entry} (history : OpenHistory terms base bound book events)
    {event : Entry} (logged : event ∈ events) : event ∈ book.root.erase.entries := by
  induction history with
  | start => simp at logged
  | submit previous positive success ih =>
    exact extension_retains (admission_facts previous.admissions).1 (.submit .refl positive success)
      (ih logged)
  | refundBid _ _ _ _ _ _ present _ _ _ _ _ _ _ _ _ ih =>
    rcases List.mem_cons.mp logged with rfl | earlier
    · exact present
    · exact ih earlier

private theorem recorded_entry {terms : Terms} {base : MappingBase} {bound : Bound}
    {book : Auction} {events : List Entry} (history : OpenHistory terms base bound book events)
    {bid : Entry} (member : bid ∈ book.root.erase.entries) (recorded : bid.1 ∈ events.map Prod.fst) :
    bid ∈ events := by
  obtain ⟨event, logged, key⟩ := List.mem_map.mp recorded
  have eventMember := recorded_member history logged
  obtain ⟨_, tree, root, _, _, _, unique, _⟩ :=
    reachable_invariant (admission_facts history.admissions).1
  rw [root, (encoded_metadata _).1] at member eventMember
  exact (same_key unique eventMember member key) ▸ logged

/-- Raw maximality transfers to the filtered order once every removed entry
    is known to begin after the funded prefix. -/
theorem greatest_filtered (keep : Entry → Bool) (entries : List Entry)
    (sorted : entries.Pairwise precedes) (cap inventory floor fill : Nat)
    (raw : PrefixFeasible (demand entries) cap inventory floor (selectedMinimum entries) fill)
    (greatest : ∀ j, PrefixFeasible (demand entries) cap inventory floor (selectedMinimum entries) j →
      j ≤ fill)
    (excluded : ∀ bid ∈ entries, keep bid = false → fill ≤ rank bid entries) :
    let feasible := PrefixFeasible (demand (entries.filter keep)) cap inventory floor
      (selectedMinimum (entries.filter keep))
    feasible fill ∧ ∀ j, feasible j → j ≤ fill := by
  constructor
  · by_cases zero : fill = 0
    · simp [zero, PrefixFeasible]
    · obtain ⟨bid, rawAt, filteredAt⟩ :=
        select_filter_through keep entries sorted fill fill excluded (by omega) (Nat.le_refl _) raw.1
      refine ⟨select_in_range _ filteredAt, raw.2.1, ?_⟩
      simpa [selectedMinimum, rawAt, filteredAt] using raw.2.2
  · intro j eligible
    by_cases zero : j = 0
    · omega
    · apply greatest
      refine ⟨Nat.le_trans eligible.1 (demand_filter_le keep entries), eligible.2.1, ?_⟩
      exact Nat.le_trans (Nat.mul_le_mul_left j
        (Nat.max_le.mpr ⟨Nat.le_trans
          (minimum_le_filtered keep entries sorted j (by omega) eligible.1) (Nat.le_max_left _ _),
          Nat.le_max_right _ _⟩))
        eligible.2.2

/-- The clearing traversal reads the raw stored book. The eligible sequence
    filters out the IDs recorded by successful earlier refunds. -/
theorem represented_final {base : MappingBase} {bound : Bound} {closing : Memory} {book : Auction}
    (terms : Terms) {events : List Entry} (history : OpenHistory terms base bound book events)
    (represented : Represents base closing (rootId closing) book.root.erase)
    (lotValuePos : 0 < terms.lotValue) (cap floor : Nat) (capLe : cap ≤ terms.cap) :
    let entries := book.root.erase.entries.filter (fun bid => !(events.map Prod.fst).contains bid.1)
    let feasible := PrefixFeasible (demand entries) cap terms.inventory floor (selectedMinimum entries)
    let fill := funded cap terms.inventory floor book.root 0
    (if cap = 0 then some 0 else
        Inv18.PublicView.fundedRun base closing cap terms.inventory floor 138 (rootId closing) 0) =
      some fill ∧ feasible fill ∧ (∀ j, feasible j → j ≤ fill) := by
  have reachable := (admission_facts history.admissions).1
  obtain ⟨raw, greatest, _⟩ :=
    Inv18.Clearing.represented_catalogue history.admissions represented cap terms.inventory floor floor
      (Nat.le_refl _)
  rw [← demand_entries] at raw greatest
  refine ⟨?_, greatest_filtered _ _ (Inv51.catalogue reachable).2.1 _ _ _ _ raw greatest ?_⟩
  · by_cases zero : cap = 0
    · have fillZero : funded cap terms.inventory floor book.root 0 = 0 := by have := raw.2.1; omega
      rw [ite_eq_left zero, fillZero]
    · simp only [ite_eq_right zero, Inv18.RefundRead.computed_funding history.admissions represented]
  · intro bid member removed
    have refunded : bid.1 ∈ events.map Prod.fst := by simpa using removed
    exact recorded_rank history .refl represented lotValuePos cap floor capLe
      (recorded_entry history member refunded)

/-- The fresh public preview's fill is feasible and greatest over eligible lots. -/
theorem represented_preview {base : MappingBase} {bound : Bound} {closing : Memory} {book : Auction}
    (terms : Terms) {events : List Entry} (history : OpenHistory terms base bound book events)
    (represented : Represents base closing (rootId closing) book.root.erase)
    (scalars : MatchesTerms terms bound closing) (lotValuePos : 0 < terms.lotValue)
    (cap floor : Word) (fuel : Nat)
    (fresh : (readScalars bound closing).finalized = false)
    (started : (readScalars bound closing).opened = true)
    (capLe : cap.toNat ≤ terms.cap)
    (grid : terms.grid ≠ 0) (aligned : floor.toNat % terms.grid = 0)
    (cashFits : terms.cap * terms.lotValue < 2^256) (enough : book.root.height < fuel) :
    let entries := book.root.erase.entries.filter (fun bid => !(events.map Prod.fst).contains bid.1)
    let feasible := PrefixFeasible (demand entries) cap.toNat terms.inventory floor.toNat
      (selectedMinimum entries)
    ∃ result, previewFinalization base bound closing cap floor fuel = some result ∧
      feasible result.filledLots ∧ ∀ j, feasible j → j ≤ result.filledLots := by
  obtain ⟨_, feasible, greatest⟩ :=
    represented_final terms history represented lotValuePos cap.toNat floor.toNat capLe
  have preview := (Inv18.PublicView.represented_preview history.admissions represented cap floor fuel fresh
    started (by rwa [scalars.cap]) (by rwa [scalars.grid])
    (by rwa [scalars.grid]) (by rwa [scalars.cap, scalars.lotValue]) enough).1
  rw [scalars.inventory] at preview
  exact ⟨_, preview, by simpa only [expected_fill] using feasible,
    by simpa only [expected_fill] using greatest⟩

/-- Both fresh previews return the greatest eligible prefix for their floor.
    Raising the floor while holding the recorded history fixed cannot increase the fill. -/
theorem represented_preview_floor_order {base : MappingBase} {bound : Bound} {closing : Memory} {book : Auction}
    (terms : Terms) {events : List Entry} (history : OpenHistory terms base bound book events)
    (represented : Represents base closing (rootId closing) book.root.erase)
    (scalars : MatchesTerms terms bound closing) (lotValuePos : 0 < terms.lotValue)
    (cap floor higher : Word) (fuel : Nat)
    (fresh : (readScalars bound closing).finalized = false)
    (started : (readScalars bound closing).opened = true)
    (capLe : cap.toNat ≤ terms.cap) (grid : terms.grid ≠ 0)
    (aligned : floor.toNat % terms.grid = 0) (higherAligned : higher.toNat % terms.grid = 0)
    (cashFits : terms.cap * terms.lotValue < 2^256) (enough : book.root.height < fuel)
    (raised : floor.toNat ≤ higher.toNat) :
    let entries := book.root.erase.entries.filter (fun bid => !(events.map Prod.fst).contains bid.1)
    let feasible := fun price => PrefixFeasible (demand entries) cap.toNat terms.inventory price
      (selectedMinimum entries)
    ∃ low high, previewFinalization base bound closing cap floor fuel = some low ∧
      previewFinalization base bound closing cap higher fuel = some high ∧
      feasible floor.toNat low.filledLots ∧ (∀ j, feasible floor.toNat j → j ≤ low.filledLots) ∧
      feasible higher.toNat high.filledLots ∧ (∀ j, feasible higher.toNat j → j ≤ high.filledLots) ∧
      high.filledLots ≤ low.filledLots := by
  obtain ⟨low, lowPreview, lowFeasible, lowGreatest⟩ :=
    represented_preview terms history represented scalars lotValuePos cap floor fuel fresh
      started capLe grid aligned cashFits enough
  obtain ⟨high, highPreview, highFeasible, highGreatest⟩ :=
    represented_preview terms history represented scalars lotValuePos cap higher fuel fresh
      started capLe grid higherAligned cashFits enough
  refine ⟨low, high, lowPreview, highPreview, lowFeasible, lowGreatest, highFeasible, highGreatest, ?_⟩
  apply lowGreatest
  exact ⟨highFeasible.1, highFeasible.2.1, Nat.le_trans
    (Nat.mul_le_mul_left _ (Nat.max_le.mpr ⟨Nat.le_max_left _ _, Nat.le_trans raised (Nat.le_max_right _ _)⟩)) highFeasible.2.2⟩

section Example

private def terms : Terms := ⟨10, 3, 6, 12, 2, 1⟩
-- Clone words 3 (closing time) and 4 (inventory).
private def bound : Bound := ⟨10, 12⟩
private def first : Tree := .node 1 4 5 .empty .empty
private def opened : Auction := ⟨2, encode (.node 1 4 5 .empty (.node 2 4 2 .empty .empty))⟩
private def third : Auction := ⟨3, encode (.node 2 4 2 first (.node 3 4 1 .empty .empty))⟩
private def finalTree : Tree :=
  .node 2 4 2 first (.node 3 4 1 .empty (.node 4 6 1 .empty .empty))
private def finalBook : Auction := ⟨4, encode finalTree⟩

-- Give each fixture row its own mapping address range.
private def base : MappingBase := fun key slot =>
  BitVec.ofNat 256 (100 + 8 * key.toNat + if slot.toNat = nodesSlot then 4 else 0)

private def snapshot (bidCount : Nat) : Memory := fun address =>
  BitVec.ofNat 256 (match address.toNat with
    | 1 => 2^160
    | 2 => 3
    | 3 => 6
    | 4 => 2
    | 20 => if bidCount ≥ 3 then 2 else 1
    | 109 => 5
    | 110 => 4
    | 112 => if bidCount ≥ 3 then 0 else 2 * 2^96
    | 113 => if bidCount ≥ 3 then 5 else 7
    | 117 => 2
    | 118 => 4
    | 120 => if bidCount ≥ 3 then 1 + 3 * 2^96 else 0
    | 121 => if bidCount ≥ 3 then bidCount + 5 else 2
    | 125 => if bidCount ≥ 3 then 1 else 0
    | 126 => if bidCount ≥ 3 then 4 else 0
    | 128 => if bidCount = 4 then 4 * 2^96 else 0
    | 129 => bidCount - 2
    | 133 => if bidCount ≥ 4 then 1 else 0
    | 134 => if bidCount ≥ 4 then 6 else 0
    | 137 => if bidCount ≥ 4 then 1 else 0
    | _ => 0)

private theorem openRep : Represents base (snapshot 2) (rootId (snapshot 2))
    opened.root.erase := by
  rw [opened, (encoded_metadata _).1]
  simp only [Represents]
  decide

private theorem finalRep : Represents base (snapshot 4) (rootId (snapshot 4))
    finalBook.root.erase := by
  rw [finalBook, (encoded_metadata _).1]
  simp only [finalTree, first, Represents]
  decide

private theorem thirdRep : Represents base (snapshot 3) (rootId (snapshot 3))
    third.root.erase := by
  rw [third, (encoded_metadata _).1]
  simp only [first, Represents]
  decide

private theorem snapshotTerms (bidCount : Nat) : MatchesTerms terms bound (snapshot bidCount) :=
  ⟨rfl, rfl, rfl, rfl, rfl⟩

private def secondBid : Entry := (2, 4, 2)
private def thirdBid : Entry := (3, 4, 1)
private def refunds : List Entry := [thirdBid, secondBid]

-- Abstract admission omits the Solidity exclusion guard. The second submission
-- has five preceding lots at minimum 4, above min(6, 12 / 4) = 3.
private theorem openedHistory : OpenHistory terms base bound opened [] :=
  .submit (.submit .start (price := 4) (lots := 5) (by decide)
    (show genesis.submit 4 5 = some ⟨1, encode first⟩ from rfl)) (price := 4) (lots := 2) (by decide) rfl

private theorem finalHistory : OpenHistory terms base bound finalBook refunds := by
  have secondPaid : OpenHistory terms base bound opened [secondBid] :=
    .refundBid openedHistory ⟨secondBid, 9⟩ (by decide) (snapshot 2) 2 rfl
      (by decide) openRep (snapshotTerms 2) rfl 9 10 5 6 rfl rfl
  have thirdAdmitted : OpenHistory terms base bound third [secondBid] :=
    .submit secondPaid (price := 4) (lots := 1) (by decide) rfl
  have thirdPaid : OpenHistory terms base bound third refunds :=
    .refundBid thirdAdmitted ⟨thirdBid, 11⟩ (by decide) (snapshot 3) 3 rfl
      (by decide) thirdRep (snapshotTerms 3) rfl 11 12 7 3 rfl rfl
  exact .submit thirdPaid (price := 6) (lots := 1) (by decide) rfl

-- A filter that omits the second refund keeps bid 3 and disagrees with the history.
example :
    finalBook.root.erase.entries.filter (fun bid => !([2] : List Nat).contains bid.1) ≠
      finalBook.root.erase.entries.filter (fun bid => !(refunds.map Prod.fst).contains bid.1) := by
  decide

-- Bid 4 can obtain a positive quote at the closing snapshot and remains eligible.
example :
    BidPrefix.run base (snapshot 4) 4 137 (rootId (snapshot 4)) 0 = some 8 ∧
      earlyQuote terms ⟨(4, 6, 1), 13⟩ false false 8 = 3 ∧
      (4, 6, 1) ∈ finalBook.root.erase.entries.filter (fun bid => !(refunds.map Prod.fst).contains bid.1) :=
  ⟨rfl, rfl, by decide⟩

/-- Both refunds precede the last admission and remain in the stored book.
    The previews at floors 4 and 6 both end partway through bid 1. -/
example :
    let entries := finalBook.root.erase.entries.filter (fun bid => !(refunds.map Prod.fst).contains bid.1)
    let feasible := fun floor => PrefixFeasible (demand entries) 6 12 floor (selectedMinimum entries)
    entries = [(1, 4, 5), (4, 6, 1)] ∧
      select 3 entries = some (1, 4, 5) ∧
      selectedMinimum finalBook.root.erase.entries 6 = 4 ∧ selectedMinimum entries 6 = 6 ∧
      feasible 4 3 ∧ (∀ j, feasible 4 j → j ≤ 3) ∧
      feasible 6 2 ∧ (∀ j, feasible 6 j → j ≤ 2) ∧ 2 ≤ 3 := by
  obtain ⟨low, high, lowPreview, highPreview, lowFeasible, lowGreatest, highFeasible, highGreatest, order⟩ :=
    represented_preview_floor_order terms finalHistory finalRep (snapshotTerms 4) (by decide)
      6 4 6 138 rfl (by decide) (by decide) (by decide) rfl rfl (by decide) (by decide) (by decide)
  change some ⟨4, 3, 9, 12, false⟩ = some low at lowPreview
  change some ⟨6, 2, 6, 12, false⟩ = some high at highPreview
  cases lowPreview
  cases highPreview
  exact ⟨rfl, rfl, rfl, rfl, lowFeasible, lowGreatest, highFeasible, highGreatest, order⟩

-- The zero-cap close remains greatest even when eligible demand is positive.
example :
    let entries := finalBook.root.erase.entries.filter (fun bid => !(refunds.map Prod.fst).contains bid.1)
    let feasible := PrefixFeasible (demand entries) 0 12 0 (selectedMinimum entries)
    feasible 0 ∧ ∀ j, feasible j → j ≤ 0 := by
  exact (represented_final terms finalHistory finalRep (by decide) 0 0 (by decide)).2

end Example
end Inv18.Eligible

#print axioms Inv18.Eligible.represented_final
#print axioms Inv18.Eligible.represented_preview
#print axioms Inv18.Eligible.represented_preview_floor_order
