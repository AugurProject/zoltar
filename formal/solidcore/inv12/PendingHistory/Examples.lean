import PendingHistory

namespace Inv12.PendingHistory.Examples

open Inv09 (Leaf)
open ExportInventory (ChoiceCall FreezeSlots Move Execution)

open FreezeInventory (Index Roots)
open Journal (Lot Win Entry InventoryRun)
open FullAllocation (Liability)

private def index : Index where
  nodes n offset := if offset = Inv09.Source.commitmentOffset then
    match n with | 11 => 1 | 12 => 2 | 13 => 9 | 19 => 99 | _ => 0
    else 0
  roots batch := match batch with | 0 => 12 | 2 => 11 | 3 => 13 | _ => 0
  currentBatch := 2
  nextBatch := 3
  positionId n := match n with | 11 => 1 | 12 => 9 | 13 => 2 | 19 => 3 | _ => 0
  positions id := match id with
    | 1 => ⟨11, 1, 2⟩
    | 9 => ⟨12, 99, 0⟩
    | 2 => ⟨13, 2, 3⟩
    | 3 => ⟨19, 3, 0⟩
    | _ => ⟨0, 0, 0⟩
  retired n := n == 19

private def storage (delivered : Bool) : ExportInventory.Storage where
  slot owner := if owner ∈ [1, 2, 3] then owner else 0
  node id := (index.positions id).node
  leaf n := ⟨if n = 11 then (if delivered then 7 else 3) else 5,
    if delivered ∧ n = 11 then 3
    else if delivered ∧ n = 12 then 0 else index.k n, index.retired n, false⟩
  batch id := (index.positions id).batch
  remaining n := if n = 11 then (if delivered then 3 else 1) else 0
  order id := id + 10
  currentBatch := index.currentBatch

private def roots : Roots index where
  active := some (.leaf (⟨12, 4, 2, 0⟩ : Leaf))
  current := some (.leaf (⟨11, 3, 1, 1⟩ : Leaf))
  next := some (.leaf (⟨13, 5, 9, 0⟩ : Leaf))
  activeRead := by
    change FreezeInventory.Checked index 0 12 (.leaf ⟨12, 4, 2, 0⟩)
    refine .leaf (entry := ⟨12, 4, 2, 0⟩) ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ <;> first | rfl | decide
  currentRead := by
    change FreezeInventory.Checked index 2 11 (.leaf ⟨11, 3, 1, 1⟩)
    refine .leaf (entry := ⟨11, 3, 1, 1⟩) ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ <;> first | rfl | decide
  nextRead := by
    change FreezeInventory.Checked index 3 13 (.leaf ⟨13, 5, 9, 0⟩)
    refine .leaf (entry := ⟨13, 5, 9, 0⟩) ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ <;> first | rfl | decide
  zeroWord := rfl
  distinctNodes := by decide

private def installed : FreezeInventory.Install := ⟨9, 99, 2, 1, 1, [⟨1, 1, 1⟩]⟩

private def lot : Lot := ⟨1, 1, 1, 2⟩

private theorem cohort : FreezeInventory.CohortRead index (some installed) [lot] :=
  .installed (by decide) (by decide) (by decide) rfl rfl (by decide)
    (.install ⟨[], ⟨1, 1, 1⟩, [], rfl, by decide, by decide⟩ (by decide))

private def frozen : Journal.Cut := FreezeInventory.cut roots (some installed) [lot] 5

private theorem slots : FreezeSlots roots (FreezeInventory.installedId (some installed)) (storage false) where
  node := fun _ => rfl
  leaf := fun _ => ⟨rfl, rfl⟩
  backlink := by
    intro e mem nonspecial
    change e ∈ [⟨12, 4, 2, 0⟩, ⟨11, 3, 1, 1⟩, ⟨13, 5, 9, 0⟩] at mem
    simp only [List.mem_cons, List.not_mem_nil, or_false] at mem
    rcases mem with rfl | rfl | rfl
    · exact (nonspecial rfl).elim
    · rfl
    · rfl
  reachable := by
    intro owner pos
    by_cases one : owner = 1
    · subst owner
      exact ⟨⟨11, 3, 1, 1⟩, by simp [Roots.entries, roots, FreezeInventory.leaves, Inv09.Tree.leaves], by decide, rfl, rfl⟩
    by_cases two : owner = 2
    · subst owner
      exact ⟨⟨13, 5, 9, 0⟩, by simp [Roots.entries, roots, FreezeInventory.leaves, Inv09.Tree.leaves], by decide, rfl, rfl⟩
    have zero : (storage false).k owner = 0 := by
      by_cases three : owner = 3
      · subst owner
        rfl
      · simp [ExportInventory.Storage.k, storage, one, two, three]
    omega

private def book : ClaimOrder.Snapshot := .bid .empty .empty 1 1 false 0 0
private def reads : Delivery.Reads :=
  ⟨[], fun owner => ⟨owner, 0, 0⟩, 99, ClaimOrder.project 1 book, fun _ => False, 0, 0, fun _ => 0⟩

private def win : Win where
  bid := 1
  reads := reads
  book := book
  receipt := ⟨[], 1, (ClaimOrder.removeFees (ClaimOrder.effective reads.order) []).1⟩
  after := ClaimOrder.winnerState reads.order []
  cut := 1
  bookRead := rfl
  backing := ⟨1, 4, 2, 4, 2, 3, 1, 0, 0, 7⟩
  position := fun id => (storage false).deliveryPosition id
  committed := .winner rfl (by simp [reads, Delivery.Reads.order]) (by decide)
  wellFormed := by
    simp [Inv22.WellFormed, Delivery.Reads.cohort, reads, book, ClaimOrder.project,
      ClaimOrder.rawWeight, ClaimOrder.accepted, Inv61.FeeInvariant, Inv61.weight]
  lots := rfl
  rep := rfl
  commitment := rfl
  retirement := by unfold Delivery.retirementCovered; decide

private theorem delivery : Move (storage false) (storage true) win where
  slot := rfl
  leaf := rfl
  write := rfl
  frame := by
    intro owner other
    by_cases two : owner = 2
    · subst owner
      rfl
    by_cases three : owner = 3
    · subst owner
      rfl
    change owner ≠ 1 at other
    simp [ExportInventory.Storage.k, storage, other, two, three]

private def call : ChoiceCall (storage true) where
  owner := 1
  outcome := 6
  adapter := 99
  pending := 0
  frozen := true
  exported := false
  recorded := false
  claimCommitment := 3
  settledSlot := 1
  returned := ⟨7, 3, 1, 3, 11⟩
  frozenOk := rfl
  freshExport := rfl
  pendingOk := rfl
  ordinaryOwner := by decide
  freshChoice := rfl
  claimRead := fun _ => rfl
  settledRead := rfl
  payloadRead := rfl
  coordinatorRep := by decide
  importCommitment := by decide

private def scope : Scope := ⟨100, 101, 102⟩

private def clearing : Clearing scope where
  fill id := if id = 1 then 1 else 0
  piece id := if id = 1 then some lot.piece else none

private def submit (s : Storage scope) (id bidder : Nat) : Storage scope :=
  ⟨id, update s.bidder id (some bidder), update s.counter bidder (s.counter bidder + 1), s.claimed⟩

private def claim (s : Storage scope) (id bidder : Nat) : Storage scope :=
  { s with counter := update s.counter bidder (s.counter bidder - 1), claimed := update s.claimed id true }

private def first := submit (initial scope) 1 1
private def second := submit first 2 1
private def registered := submit second 3 2
private def afterZero := claim registered 2 1
private def afterWin := claim afterZero 1 1
private def wins : List Journal.Win := [win]
private def catalogue : List (Nat × Nat) := [(3, 2), (2, 1), (1, 1)]

private theorem history : History clearing afterWin catalogue wins := by
  have one : History clearing first [(1, 1)] [] :=
    .register .start ⟨by decide, rfl, rfl, by decide, by decide, rfl, rfl, rfl, rfl⟩
  have two : History clearing second [(2, 1), (1, 1)] [] :=
    .register one ⟨by decide, rfl, rfl, by decide, by decide, rfl, rfl, rfl, rfl⟩
  have three : History clearing registered catalogue [] :=
    .register two ⟨by decide, rfl, rfl, by decide, by decide, rfl, rfl, rfl, rfl⟩
  have zero : History clearing afterZero catalogue [] :=
    .zero (id := 2) (owner := 1) (filled := 0) three
      ⟨⟨rfl, by decide⟩, rfl, by decide, rfl, rfl, rfl, rfl⟩ ⟨rfl, rfl⟩
  have positive : History clearing afterWin catalogue wins :=
    .win win (id := 1) (owner := 1) (filled := 1) (.rollback zero)
      ⟨⟨rfl, by decide⟩, rfl, by decide, rfl, rfl, rfl, rfl⟩
      ⟨rfl, rfl, rfl, by decide, rfl, rfl⟩
  exact .duplicate (id := 1) (owner := 1) positive ⟨rfl, by decide⟩ rfl

private theorem readback : ExportRead clearing afterWin call frozen.inventory.pieces [1] wins where
  guard := rfl
  piece := by
    intro p mem same id bid
    change p ∈ [lot.piece, ⟨1, 1, none⟩, ⟨2, 9, none⟩] at mem
    simp only [List.mem_cons, List.not_mem_nil, or_false] at mem
    rcases mem with rfl | rfl | rfl
    · change some 1 = some id at bid
      obtain rfl := Option.some.inj bid
      exact ⟨rfl, rfl, by decide⟩
    · contradiction
    · contradiction
  suffix := by
    intro delivery recorded _
    have same : delivery = win := List.mem_singleton.mp recorded
    subst delivery
    exact List.Mem.head _

theorem two_owners_at_export :
    outstanding afterWin.claimed 1 catalogue = call.pending ∧
    outstanding afterWin.claimed 2 catalogue = 1 ∧
    afterWin.claimed 1 = true ∧ afterWin.claimed 2 = true ∧ afterWin.claimed 3 = false ∧
    InventoryRun frozen.inventory.pieces [] [⟨2, .materialize win⟩, ⟨3, .choose call.read⟩]
      [⟨2, 9, none⟩] ∧ call.read.record = ⟨1, 6, 7, 3⟩ := by
  let pending := pendingAtExport call history readback
  refine ⟨pending.count, history.account.count 2, rfl, rfl, rfl, ?_, rfl⟩
  apply ExportInventory.from_freeze roots cohort 5 slots
  apply Execution.move win delivery (by simp) (List.Mem.head _) (by simp)
  exact .choose call pending (by simp) (fun _ _ => rfl) .done

#print axioms two_owners_at_export

end Inv12.PendingHistory.Examples
