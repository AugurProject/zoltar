import ChildSlots
import FullAllocation
import Proof

namespace Inv12.Journal

set_option autoImplicit false

open Inv11.GrossShare (Seal OwnerChoice)
open Inv11.ChildSlots (Request Key Counters)
open FullAllocation (Liability weight owned unchosen Materialized)

abbrev Slots := Inv11.ChildSlots.Storage

/-- An outstanding allocation in the closed auction at the freeze checkpoint. -/
structure Lot where
  bid : Nat
  bidder : Nat
  filled : Nat
  commitmentPerLot : Nat

def Lot.piece (lot : Lot) : Liability :=
  ⟨lot.bidder, lot.filled * lot.commitmentPerLot, some lot.bid⟩

inductive Root where
  | empty
  | ordinary (owner commitment : Nat)
  | cohort (storedCommitment : Nat) (lots : List Lot)
  | branch (left right : Root)

def Root.inventory : Root → FullAllocation.Root
  | .empty => .empty
  | .ordinary owner commitment => .position [⟨owner, commitment, none⟩]
  | .cohort _ lots => .position (lots.map Lot.piece)
  | .branch l r => .branch l.inventory r.inventory

def Root.stored : Root → Nat
  | .empty => 0
  | .ordinary _ commitment | .cohort commitment _ => commitment
  | .branch l r => l.stored + r.stored

def Root.Represented : Root → Prop
  | .empty | .ordinary .. => True
  | .cohort commitment lots =>
      commitment = weight (lots.map Lot.piece) ∧
        ∀ lot ∈ lots, 0 < lot.filled ∧ 0 < lot.commitmentPerLot
  | .branch l r => l.Represented ∧ r.Represented

theorem Root.stored_eq (root : Root) (represented : root.Represented) :
    root.stored = root.inventory.commitment := by
  induction root with
  | empty | ordinary => rfl
  | cohort => exact represented.1
  | branch l r il ir =>
    exact congrArg₂ Nat.add (il represented.1) (ir represented.2)

structure Cut where
  cash : Nat
  active : Root
  current : Option Root
  next : Root

def Cut.currentRoot (cut : Cut) : Root := cut.current.getD .empty

def Cut.inventory (cut : Cut) : FullAllocation.Inventory :=
  ⟨cut.active.inventory, cut.currentRoot.inventory, cut.next.inventory⟩

def Cut.seal (cut : Cut) : Seal :=
  ⟨cut.cash, cut.active.stored, cut.currentRoot.stored, cut.next.stored⟩

def Cut.Represented (cut : Cut) : Prop :=
  cut.active.Represented ∧ cut.currentRoot.Represented ∧ cut.next.Represented ∧
    (cut.inventory.pieces.filterMap Liability.bid).Nodup

/-- The canonical bid ID and engine path are sampled at the same materialization.
The adapter's pre/post scalars come from Delivery's committed backing step. -/
structure Win where
  bid : Nat
  reads : Delivery.Reads
  book : ClaimOrder.Snapshot
  receipt : ClaimOrder.Credit
  after : ClaimOrder.State
  cut : Nat
  bookRead : reads.engine = ClaimOrder.project cut book
  backing : Delivery.Backing
  position : Nat → Delivery.PositionRead
  committed : ClaimOrder.Step book reads.order after (some receipt)
  wellFormed : Inv22.WellFormed reads.cohort
  lots : backing.remainingLots = Inv61.weight reads.engine
  rep : backing.cohortRep = backing.remainingLots * backing.repPerLot
  commitment : backing.cohortCommitment = backing.remainingLots * backing.commitmentPerLot
  retirement : Delivery.retirementCovered backing.retirementCash
    (reads.accounts receipt.owner.val).positionId (position (reads.accounts receipt.owner.val).positionId)

def Win.piece (win : Win) : Liability :=
  ⟨win.receipt.owner.val,
    Inv61.liveLots win.reads.engine win.receipt.path * win.backing.commitmentPerLot, some win.bid⟩

theorem delivery_moves_piece (win : Win) :
    let slot := (win.reads.accounts win.receipt.owner.val).positionId
    let before := Delivery.settleBacking win.backing slot (win.position slot)
    let after := Delivery.winBacking win.reads win.receipt win.backing win.position
    Delivery.ownerOf win.book win.receipt.path = win.piece.owner ∧
    after.cohortCommitment + win.piece.commitment = before.cohortCommitment ∧
    after.ownerCommitment = before.ownerCommitment + win.piece.commitment := by
  have move := Delivery.committed_backing win.committed win.wellFormed win.lots win.rep
    win.retirement win.commitment
  exact ⟨(Delivery.committed_operands win.committed).1, move.2.2.1, move.2.2.2.2.1⟩

-- The physical parent leaf survives export. Only the residual accounting
-- inventory drops its owner. Materialization changes the location of a piece.
def landed (delivered : List Nat) (piece : Liability) : Bool :=
  match piece.bid with
  | none => true
  | some bid => delivered.contains bid

def live (pieces : List Liability) (delivered : List Nat) (owner : Nat) : Nat :=
  weight ((owned owner pieces).filter (landed delivered))

private theorem landed_iff (delivered : List Nat) (piece : Liability) :
    landed delivered piece = true ↔ Materialized (· ∈ delivered) piece := by
  cases h : piece.bid <;> simp [landed, Materialized, h]

private theorem live_cons (piece : Liability) (pieces : List Liability) (delivered : List Nat)
    (owner : Nat) :
    live (piece :: pieces) delivered owner =
      (if piece.owner = owner ∧ landed delivered piece = true then piece.commitment else 0) +
        live pieces delivered owner := by
  by_cases same : piece.owner = owner <;> cases h : landed delivered piece <;>
    simp [live, owned, weight, same, h]

private theorem unchanged_landed (pieces : List Liability) (bid : Nat) (delivered : List Nat)
    (absent : bid ∉ pieces.filterMap Liability.bid) (owner : Nat) :
    live pieces (bid :: delivered) owner = live pieces delivered owner := by
  induction pieces with
  | nil => rfl
  | cons p ps ih =>
    have tail : bid ∉ ps.filterMap Liability.bid := fun member =>
      absent (by cases h : p.bid <;> simp [h, member])
    rw [live_cons, live_cons, ih tail]
    cases h : p.bid with
    | none => simp [landed, h]
    | some id =>
      have different : id ≠ bid := fun same => absent (by simp [h, same])
      simp [landed, h, different]

theorem live_move {pieces : List Liability} {delivered : List Nat} {piece : Liability}
    {bid : Nat} (ids : (pieces.filterMap Liability.bid).Nodup)
    (member : piece ∈ pieces) (identified : piece.bid = some bid) (fresh : bid ∉ delivered)
    (owner : Nat) :
    live pieces (bid :: delivered) owner =
      live pieces delivered owner + (if piece.owner = owner then piece.commitment else 0) := by
  induction pieces with
  | nil => simp at member
  | cons p ps ih =>
    rw [live_cons, live_cons]
    rcases List.mem_cons.mp member with rfl | later
    · have absent : bid ∉ ps.filterMap Liability.bid := (List.nodup_cons.mp (by simpa [identified] using ids)).1
      rw [unchanged_landed ps bid delivered absent]
      simp [landed, identified, fresh, Nat.add_comm]
    · have tail : (ps.filterMap Liability.bid).Nodup := by
        cases h : p.bid with
        | none => simpa [h] using ids
        | some id =>
          exact (List.nodup_cons.mp (by simpa [h] using ids)).2
      have unchanged : landed (bid :: delivered) p = landed delivered p := by
        cases h : p.bid with
        | none => simp [landed, h]
        | some id =>
          have different : id ≠ bid := by
            intro eq
            subst id
            have seen : bid ∈ ps.filterMap Liability.bid := List.mem_filterMap.mpr ⟨piece, later, identified⟩
            exact (List.nodup_cons.mp (by simpa [h] using ids)).1 seen
          simp [landed, h, different]
      rw [unchanged, ih tail later, Nat.add_assoc]

/-- At the materialization cut the receiving slot after delivery equals
the inventory-derived live slot after marking this exact bid. -/
theorem materialization_frame (win : Win) (pieces : List Liability) (delivered : List Nat)
    (ids : (pieces.filterMap Liability.bid).Nodup) (inCohort : win.piece ∈ pieces)
    (fresh : win.bid ∉ delivered)
    (settled : (Delivery.settleBacking win.backing
      (win.reads.accounts win.piece.owner).positionId
      (win.position (win.reads.accounts win.piece.owner).positionId)).ownerCommitment =
        live pieces delivered win.piece.owner) :
    (Delivery.winBacking win.reads win.receipt win.backing win.position).ownerCommitment =
      live pieces (win.bid :: delivered) win.piece.owner := by
  rw [live_move ids inCohort rfl fresh, ite_eq_left rfl, ← settled]
  exact (delivery_moves_piece win).2.2

structure ExportRead where
  record : OwnerChoice
  pending : Nat
  adapter : Bool
  recorded : Bool

inductive Action where
  | materialize (win : Win)
  | choose (read : ExportRead)
  | foreignChoice (source : Nat) (record : OwnerChoice)
  | prepare (request : Request)
  | frame

structure Entry where
  time : Nat
  action : Action

def Entry.slots (source : Nat) (entry : Entry) : Inv11.ChildSlots.Event :=
  match entry.action with
  | .choose read => .choose source read.record
  | .foreignChoice other record => .choose other record
  | .prepare request => .prepare request
  | _ => .other

def Entry.recovery (entry : Entry) : RecoveryBoundary.Entry :=
  ⟨entry.time, match entry.action with
    | .choose read => .choose read.record
    | _ => .frame⟩

def records (entries : List Entry) : List OwnerChoice :=
  RecoveryBoundary.choices (entries.map Entry.recovery)

theorem same_choices (source : Nat) (entries : List Entry)
    (foreign : ∀ other record time, Entry.mk time (.foreignChoice other record) ∈ entries → other ≠ source) :
    ((entries.map (Entry.slots source)).filterMap (Inv11.ChildSlots.project source)) = records entries := by
  induction entries with
  | nil => rfl
  | cons entry rest ih =>
    have tail := ih (fun o r t h => foreign o r t (List.mem_cons_of_mem _ h))
    rcases entry with ⟨time, action⟩
    have tail' : List.filterMap (Inv11.ChildSlots.project source ∘ Entry.slots source) rest =
        List.filterMap (RecoveryBoundary.choiceAt ∘ Entry.recovery) rest := by
      simpa [records, RecoveryBoundary.choices] using tail
    cases action with
    | foreignChoice other record =>
      have different := foreign other record time List.mem_cons_self
      simp [Entry.slots, Entry.recovery, Inv11.ChildSlots.project, records,
        RecoveryBoundary.choices, RecoveryBoundary.choiceAt, tail', different, List.filterMap_cons,
        List.filterMap_map]
    | _ =>
      simp [Entry.slots, Entry.recovery, Inv11.ChildSlots.project, records,
        RecoveryBoundary.choices, RecoveryBoundary.choiceAt, tail', List.filterMap_cons, List.filterMap_map]

def validExport (pieces : List Liability) (delivered : List Nat) (read : ExportRead) : Prop :=
  read.pending = 0 ∧ read.adapter = false ∧ read.recorded = false ∧
  0 < read.record.rep ∧ 0 < read.record.commitment ∧
  read.record.commitment = live pieces delivered read.record.owner ∧
  ((owned read.record.owner pieces).filter (fun piece => !landed delivered piece)).length ≤ read.pending

private def toExport {pieces : List Liability} {delivered : List Nat} {read : ExportRead}
    (valid : validExport pieces delivered read) : FullAllocation.Export pieces read.record := by
  obtain ⟨pending, adapter, recorded, rep, commitment, sampled, outstanding⟩ := valid
  have allLanded : ∀ piece ∈ owned read.record.owner pieces, Materialized (· ∈ delivered) piece := by
    intro piece member
    apply (landed_iff _ _).mp
    cases h : landed delivered piece with
    | true => rfl
    | false =>
      have pendingPiece : piece ∈ (owned read.record.owner pieces).filter (fun p => !landed delivered p) :=
        List.mem_filter.mpr ⟨member, by simp [h]⟩
      have positive := List.length_pos_of_mem pendingPiece
      omega
  have all : (owned read.record.owner pieces).filter (landed delivered) = owned read.record.owner pieces :=
    List.filter_eq_self.mpr fun piece member => (landed_iff _ _).mpr (allLanded piece member)
  rw [live, all] at sampled
  refine ⟨⟨read.recorded, read.pending, read.adapter, .live read.record.rep (owned read.record.owner pieces)⟩,
    (· ∈ delivered), ⟨.refl _, allLanded⟩, ?_, rep, commitment⟩
  simp [FullAllocation.payload, pending, adapter, recorded, sampled]

/-- Every recognized mutation of target liability after the freeze is either
a backed winning move or an export mark. Zero-fill and replay claims can
change independent fields but do not move a piece. -/
inductive InventoryRun : List Liability → List Nat → List Entry → List Liability → Prop where
  | done {pieces delivered} : InventoryRun pieces delivered [] pieces
  | materialize {pieces delivered rest remainder time} (win : Win)
      (inCohort : win.piece ∈ pieces) (fresh : win.bid ∉ delivered)
      (settled : (Delivery.settleBacking win.backing
        (win.reads.accounts win.piece.owner).positionId
        (win.position (win.reads.accounts win.piece.owner).positionId)).ownerCommitment =
          live pieces delivered win.piece.owner)
      (tail : InventoryRun pieces (win.bid :: delivered) rest remainder) :
      InventoryRun pieces delivered (⟨time, .materialize win⟩ :: rest) remainder
  | choose {pieces delivered rest remainder time} (read : ExportRead)
      (valid : validExport pieces delivered read)
      (tail : InventoryRun (unchosen read.record.owner pieces) delivered rest remainder) :
      InventoryRun pieces delivered (⟨time, .choose read⟩ :: rest) remainder
  | frame {pieces delivered rest remainder} (entry : Entry)
      (frames : match entry.action with
        | .materialize _ | .choose _ => False
        | _ => True)
      (tail : InventoryRun pieces delivered rest remainder) :
      InventoryRun pieces delivered (entry :: rest) remainder

theorem inventory_projection {pieces delivered entries remainder}
    (run : InventoryRun pieces delivered entries remainder) :
    FullAllocation.Run pieces (records entries) remainder := by
  induction run with
  | done => exact .done _
  | materialize => assumption
  | choose read valid tail ih => exact .choose (toExport valid) ih
  | frame entry frames tail ih =>
    rcases entry with ⟨time, action⟩
    cases action <;> first | exact ih | contradiction



private theorem delivered_slot {pieces delivered entries remainder}
    (run : InventoryRun pieces delivered entries remainder)
    (ids : (pieces.filterMap Liability.bid).Nodup) {time : Nat} {win : Win}
    (member : Entry.mk time (.materialize win) ∈ entries) :
    ∃ prior marked, win.piece ∈ prior ∧ win.bid ∉ marked ∧
      (Delivery.winBacking win.reads win.receipt win.backing win.position).ownerCommitment =
        live prior (win.bid :: marked) win.piece.owner := by
  induction run with
  | done => simp at member
  | @materialize ps ds rest rem t actual inCohort fresh settled _ ih =>
    rcases List.mem_cons.mp member with equal | later
    · cases equal
      exact ⟨ps, ds, inCohort, fresh, materialization_frame _ _ _ ids inCohort fresh settled⟩
    · exact ih ids later
  | @choose ps _ _ _ _ read _ _ ih =>
    have tailIds : ((unchosen read.record.owner ps).filterMap Liability.bid).Nodup := (List.filter_sublist.filterMap Liability.bid).nodup ids
    rcases List.mem_cons.mp member with equal | later
    · cases equal
    · exact ih tailIds later
  | frame entry frames _ ih =>
    rcases List.mem_cons.mp member with rfl | later
    · exact False.elim frames
    · exact ih ids later

/-- The suffix after this cut is irrelevant to the initial funding write.
The prefix starts after the target's first freeze and admits no successful
target recovery. The terminal timestamp is that of the committed funding call. -/
structure Trace where
  source : Nat
  cut : Cut
  forkTime : Nat
  freezeTime : Nat
  fundingTime : Nat
  beforeFreeze : List Inv11.ChildSlots.Event
  entries : List Entry
  otherSeals : Nat → Seal
  bidAt : ClaimOrder.Path → Option Nat

def Trace.seals (trace : Trace) (source : Nat) : Seal :=
  if source = trace.source then trace.cut.seal else trace.otherSeals source

def Trace.events (trace : Trace) : List Inv11.ChildSlots.Event :=
  trace.beforeFreeze ++ trace.entries.map (Entry.slots trace.source)

def Trace.scope (trace : Trace) (domain : Request → Prop) (key : Key) (child : Nat) : Prop :=
  ∃ request, domain request ∧ request.source = trace.source ∧ key request = child

structure Valid (trace : Trace) (domain : Request → Prop) where
  represented : trace.cut.Represented
  forkExists : 0 < trace.forkTime
  forkBeforeFreeze : trace.forkTime ≤ trace.freezeTime
  timeOrder : (trace.freezeTime :: trace.entries.map Entry.time ++ [trace.fundingTime]).Pairwise (· ≤ ·)
  recovery : SourceGuard.recover trace.fundingTime (SourceGuard.deadline trace.forkTime)
  choicesOpen : ∀ time read, Entry.mk time (.choose read) ∈ trace.entries →
    SourceGuard.choose time (SourceGuard.deadline trace.forkTime)
  preFreeze : ∀ event ∈ trace.beforeFreeze, ∀ request, event.request = some request →
    request.source ≠ trace.source
  foreign : ∀ other record time, Entry.mk time (.foreignChoice other record) ∈ trace.entries →
    other ≠ trace.source
  sameBid : ∀ time win, Entry.mk time (.materialize win) ∈ trace.entries →
    trace.bidAt win.receipt.path = some win.bid
  covered : Inv11.ChildSlots.Covered domain trace.events

theorem same_bid_delivery {trace : Trace} {domain : Request → Prop} {remainder : List Liability}
    (valid : Valid trace domain)
    (run : InventoryRun trace.cut.inventory.pieces [] trace.entries remainder)
    {time : Nat} {win : Win} (member : Entry.mk time (.materialize win) ∈ trace.entries) :
    trace.bidAt win.receipt.path = some win.bid ∧
    win.piece.commitment = Delivery.rawFill win.cut 0 win.book win.receipt.path *
      win.backing.commitmentPerLot ∧
    ∃ prior marked, win.piece ∈ prior ∧ win.bid ∉ marked ∧
      (Delivery.winBacking win.reads win.receipt win.backing win.position).ownerCommitment =
        live prior (win.bid :: marked) win.piece.owner := by
  have positive := (Delivery.committed_operands win.committed).2.1
  have fill := Delivery.live_fill win.cut 0 win.book win.receipt.path (win.bookRead ▸ positive)
  rw [← win.bookRead] at fill
  exact ⟨valid.sameBid _ _ member, congrArg (· * win.backing.commitmentPerLot) fill,
    delivered_slot run valid.represented.2.2.2 member⟩

def Trace.sourceView (trace : Trace) (key : Key) : Inv11.GrossShare.Source :=
  Inv11.ChildSlots.grossSource key trace.seals trace.source

theorem at_freeze (trace : Trace) (key : Key) (represented : trace.cut.Represented) :
    FullAllocation.AtFreeze (trace.sourceView key) trace.cut.inventory := by
  constructor <;> simp only [Trace.sourceView, Inv11.ChildSlots.grossSource, Trace.seals]
  · exact Root.stored_eq _ represented.1
  · exact Root.stored_eq _ represented.2.1
  · exact Root.stored_eq _ represented.2.2.1

private theorem before_freeze_choices {trace : Trace} {domain : Request → Prop}
    (valid : Valid trace domain) :
    trace.beforeFreeze.filterMap (Inv11.ChildSlots.project trace.source) = [] := by
  apply List.filterMap_eq_nil_iff.mpr
  intro event member
  cases event with
  | choose other record =>
    simp [Inv11.ChildSlots.project, valid.preFreeze _ member _ rfl]
  | other | prepare => rfl

theorem freeze_frame {trace : Trace} {domain : Request → Prop} {key : Key}
    (valid : Valid trace domain) (separate : Inv11.ChildSlots.Separate key domain)
    (target : Request) (inDomain : domain target) (source : target.source = trace.source) :
    (Inv11.ChildSlots.run key trace.seals trace.beforeFreeze).counters (key target) = ⟨0, 0, 0⟩ ∧
    (Inv11.ChildSlots.run key trace.seals trace.beforeFreeze).assigned trace.source = 0 := by
  have covered : Inv11.ChildSlots.Covered domain trace.beforeFreeze :=
    fun e member r req => valid.covered e (List.mem_append_left _ member) r req
  have clean := Inv11.ChildSlots.clean_before_choices separate trace.seals covered inDomain
    (source.symm ▸ before_freeze_choices valid)
  simpa only [source] using clean

theorem global_choices {trace : Trace} {domain : Request → Prop} (valid : Valid trace domain) :
    trace.events.filterMap (Inv11.ChildSlots.project trace.source) = records trace.entries := by
  rw [Trace.events, List.filterMap_append, before_freeze_choices valid, List.nil_append, same_choices _ _ valid.foreign]

theorem accounting_frame {trace : Trace} {domain : Request → Prop} {key : Key}
    (valid : Valid trace domain) (separate : Inv11.ChildSlots.Separate key domain)
    (target : Request) (inDomain : domain target) (source : target.source = trace.source) :
    let localState := Inv11.GrossShare.state (trace.sourceView key) (records trace.entries)
    (Inv11.ChildSlots.run key trace.seals trace.events).counters (key target) =
      Inv11.ChildSlots.view localState (key target) ∧
    (Inv11.ChildSlots.run key trace.seals trace.events).assigned trace.source = localState.assigned := by
  have frame := Inv11.ChildSlots.projection separate trace.seals valid.covered target inDomain
  simpa only [source, global_choices valid, Trace.sourceView] using frame

theorem foreign_excluded {trace : Trace} {domain : Request → Prop} {key : Key}
    (valid : Valid trace domain) (separate : Inv11.ChildSlots.Separate key domain)
    {other : Nat} {record : OwnerChoice} {time : Nat}
    (member : Entry.mk time (.foreignChoice other record) ∈ trace.entries) :
    ¬ trace.scope domain key (key ⟨other, record.outcome⟩) := by
  rintro ⟨target, targetIn, source, equalKey⟩
  have foreignIn : domain ⟨other, record.outcome⟩ :=
    valid.covered _ (List.mem_append_right _ (List.mem_map_of_mem member)) _ rfl
  exact separate _ _ targetIn foreignIn (fun equal => valid.foreign _ _ _ member (equal.symm.trans source)) equalKey

theorem export_totals {trace : Trace} {domain : Request → Prop} {remainder : List Liability}
    (valid : Valid trace domain) (key : Key)
    (run : InventoryRun trace.cut.inventory.pieces [] trace.entries remainder) :
    RecoveryBoundary.frozen (trace.sourceView key) =
      RecoveryBoundary.exported (records trace.entries) + weight remainder := by
  rw [FullAllocation.denominator (at_freeze trace key valid.represented)]
  exact FullAllocation.conservation (inventory_projection run)

private theorem positive_exports {pieces remainder : List Liability} {choices : List OwnerChoice}
    (run : FullAllocation.Run pieces choices remainder) :
    ∀ choice ∈ choices, 0 < choice.rep ∧ 0 < choice.commitment := by
  induction run with
  | done => simp
  | choose entry _ ih =>
    intro choice member
    rcases List.mem_cons.mp member with rfl | later
    · exact ⟨entry.principal, entry.liability⟩
    · exact ih _ later

private theorem positive_total {pieces remainder : List Liability} {choices : List OwnerChoice}
    (run : FullAllocation.Run pieces choices remainder) (nonempty : choices ≠ []) :
    0 < RecoveryBoundary.exported choices := by
  cases run with
  | done => exact False.elim (nonempty rfl)
  | choose entry _ =>
    have pos := entry.liability
    simp only [RecoveryBoundary.exported, List.map_cons, List.sum_cons]
    omega

def boundary {trace : Trace} {domain : Request → Prop} {remainder : List Liability}
    (valid : Valid trace domain) (key : Key)
    (run : InventoryRun trace.cut.inventory.pieces [] trace.entries remainder) :
    RecoveryBoundary.Boundary (trace.sourceView key) (trace.scope domain key) where
  forkTime := trace.forkTime
  forkExists := valid.forkExists
  timestamp := trace.fundingTime
  recoveryGuard := valid.recovery
  initial := Choices.initial
  clean := ⟨rfl, rfl, fun _ _ => ⟨rfl, rfl, rfl⟩⟩
  journal := trace.entries.map Entry.recovery
  valid := by
    intro entry member
    obtain ⟨⟨time, action⟩, mem, rfl⟩ := List.mem_map.mp member
    cases action with
    | choose read =>
      refine ⟨valid.choicesOpen _ _ mem, ⟨⟨trace.source, read.record.outcome⟩, ?_, rfl, rfl⟩⟩
      exact valid.covered _ (List.mem_append_right _ (List.mem_map_of_mem mem)) _ rfl
    | _ => trivial
  uniqueOwners := FullAllocation.unique_exports (inventory_projection run)
  positiveExports := positive_exports (inventory_projection run)
  positiveFrozen := by
    intro nonempty
    have totals := export_totals valid key run
    have positive := positive_total (inventory_projection run) nonempty
    omega

/-- At the first successful funding write, the global parent assignment
agrees with the recovery fold. Each queried target slot has the same gross,
backing, and commitment as that fold. -/
theorem first_funding_frame {trace : Trace} {domain : Request → Prop} {key : Key}
    {remainder : List Liability}
    (valid : Valid trace domain) (separate : Inv11.ChildSlots.Separate key domain)
    (run : InventoryRun trace.cut.inventory.pieces [] trace.entries remainder)
    (target : Request) (inDomain : domain target) (source : target.source = trace.source) :
    let global := Inv11.ChildSlots.run key trace.seals trace.events
    let atFunding := RecoveryBoundary.beforeFunding (boundary valid key run)
    global.assigned trace.source = atFunding.assigned ∧
    global.counters (key target) = Inv11.ChildSlots.view atFunding (key target) := by
  have frame := accounting_frame valid separate target inDomain source
  have aligned := RecoveryBoundary.at_cutoff (boundary valid key run)
  have slot := aligned.slots (key target) ⟨target, inDomain, source, rfl⟩
  have sameRecords : RecoveryBoundary.choices (boundary valid key run).journal = records trace.entries := rfl
  rw [sameRecords] at slot
  exact ⟨frame.2.trans aligned.assigned.symm,
    frame.1.trans (by simp only [Inv11.ChildSlots.view, slot.1, slot.2.1, slot.2.2])⟩

theorem native_slot_ownership {trace : Trace} {domain : Request → Prop}
    (valid : Valid trace domain) (separate : Inv11.ChildSlots.Separate Inv11.ChildSlots.nativeKey domain)
    {target installed : Request} (targetIn : domain target)
    (prepared : (Inv11.ChildSlots.run Inv11.ChildSlots.nativeKey trace.seals trace.events).preparedBy
      (Inv11.ChildSlots.nativeKey target) = some installed) :
    installed.source = target.source :=
  Inv11.ChildSlots.prepared_owner separate (Inv11.ChildSlots.provenance trace.seals valid.covered)
    targetIn prepared

def fundingWrite (trace : Trace) (key : Key) : Nat :=
  Inv12.neutralCash trace.cut.cash ((Inv11.ChildSlots.run key trace.seals trace.events).assigned trace.source)

private theorem cash_at_freeze (trace : Trace) (key : Key) :
    RecoveryBoundary.cash (trace.sourceView key) = trace.cut.cash := by
  simp [RecoveryBoundary.cash, Trace.sourceView, Inv11.ChildSlots.grossSource, Trace.seals,
    Cut.seal, Inv11.GrossShare.snapshot, Inv11.freeze]

theorem funding_amount {trace : Trace} {domain : Request → Prop} {key : Key}
    {remainder : List Liability}
    (valid : Valid trace domain) (separate : Inv11.ChildSlots.Separate key domain)
    (run : InventoryRun trace.cut.inventory.pieces [] trace.entries remainder)
    (target : Request) (inDomain : domain target) (source : target.source = trace.source) :
    fundingWrite trace key = RecoveryBoundary.initialNeutral (boundary valid key run) := by
  rw [fundingWrite, RecoveryBoundary.initialNeutral, cash_at_freeze,
    (first_funding_frame valid separate run target inDomain source).1]

theorem cutoff_keys {trace : Trace} {domain : Request → Prop} {remainder : List Liability}
    (valid : Valid trace domain) (key : Key)
    (run : InventoryRun trace.cut.inventory.pieces [] trace.entries remainder) :
    let keys := (RecoveryBoundary.beforeFunding (boundary valid key run)).children
    keys.Nodup ∧ ∀ child, child ∈ keys ↔
      child ∈ (records trace.entries).map (fun c => key ⟨trace.source, c.outcome⟩) :=
  RecoveryBoundary.cutoff_keys (boundary valid key run)

theorem no_late_choice {trace : Trace} {domain : Request → Prop}
    (valid : Valid trace domain) {time : Nat} (later : trace.fundingTime ≤ time) :
    ¬ SourceGuard.choose time (SourceGuard.deadline trace.forkTime) := by
  exact Nat.not_lt_of_ge (Nat.le_trans valid.recovery later)

theorem residual_recovery {trace : Trace} {domain : Request → Prop} {key : Key}
    {remainder : List Liability}
    (valid : Valid trace domain) (separate : Inv11.ChildSlots.Separate key domain)
    (run : InventoryRun trace.cut.inventory.pieces [] trace.entries remainder)
    (target : Request) (inDomain : domain target) (source : target.source = trace.source)
    (positive : 0 < RecoveryBoundary.frozen (trace.sourceView key)) :
    let k := RecoveryBoundary.frozen (trace.sourceView key)
    let localState := Inv11.GrossShare.state (trace.sourceView key) (records trace.entries)
    k * fundingWrite trace key = trace.cut.cash * weight remainder +
      (localState.children.map (fun child => trace.cut.cash * localState.chosen child % k)).sum := by
  have totals := export_totals valid key run
  have bound : RecoveryBoundary.exported (records trace.entries) ≤
      RecoveryBoundary.frozen (trace.sourceView key) := by omega
  have residual : RecoveryBoundary.frozen (trace.sourceView key) -
      RecoveryBoundary.exported (records trace.entries) = weight remainder := by omega
  have result := (RecoveryBoundary.decomposition (boundary valid key run) positive bound).2
  rw [funding_amount valid separate run target inDomain source]
  have sameRecords : RecoveryBoundary.choices (boundary valid key run).journal = records trace.entries := rfl
  simpa only [sameRecords, cash_at_freeze, residual] using result

theorem full_recovery {trace : Trace} {domain : Request → Prop} {key : Key}
    {remainder : List Liability}
    (valid : Valid trace domain) (separate : Inv11.ChildSlots.Separate key domain)
    (run : InventoryRun trace.cut.inventory.pieces [] trace.entries remainder)
    (target : Request) (inDomain : domain target) (source : target.source = trace.source)
    (full : FullAllocation.Covers trace.cut.inventory.pieces (records trace.entries))
    (nonempty : 0 < (RecoveryBoundary.beforeFunding (boundary valid key run)).children.length) :
    let assigned := (Inv11.ChildSlots.run key trace.seals trace.events).assigned trace.source
    assigned ≤ trace.cut.cash ∧
    Inv12.neutralCash trace.cut.cash assigned ≤
      (RecoveryBoundary.beforeFunding (boundary valid key run)).children.length - 1 := by
  have assigned := (first_funding_frame valid separate run target inDomain source).1
  have result := FullAllocation.full_recovery (boundary valid key run)
    (at_freeze trace key valid.represented) (inventory_projection run) full nonempty
  simpa only [assigned, RecoveryBoundary.initialNeutral, cash_at_freeze] using result

#print axioms delivery_moves_piece
#print axioms live_move
#print axioms materialization_frame
#print axioms same_choices
#print axioms inventory_projection
#print axioms same_bid_delivery
#print axioms at_freeze
#print axioms freeze_frame
#print axioms global_choices
#print axioms accounting_frame
#print axioms foreign_excluded
#print axioms export_totals
#print axioms first_funding_frame
#print axioms native_slot_ownership
#print axioms funding_amount
#print axioms cutoff_keys
#print axioms no_late_choice
#print axioms residual_recovery
#print axioms full_recovery

end Inv12.Journal
