import Journal

namespace Inv12.Journal.Examples

open Inv11.GrossShare (OwnerChoice)
open Inv11.ChildSlots (Request)

private def book : ClaimOrder.Snapshot := .bid .empty .empty 1 1 false 0 0
private def reads : Delivery.Reads :=
  ⟨[], fun owner => ⟨owner, 0, 0⟩, 99, ClaimOrder.project 1 book, fun _ => False, 0, 0, fun _ => 0⟩

private def win : Win where
  bid := 7
  reads := reads
  book := book
  receipt := ⟨[], 1, (ClaimOrder.removeFees (ClaimOrder.effective reads.order) []).1⟩
  after := ClaimOrder.winnerState reads.order []
  cut := 1
  bookRead := rfl
  backing := ⟨1, 4, 2, 4, 2, 3, 1, 0, 0, 7⟩
  position := fun _ => ⟨3, 1, false, false⟩
  committed := .winner rfl (by simp [reads, Delivery.Reads.order]) (by decide)
  wellFormed := by
    simp [Inv22.WellFormed, Delivery.Reads.cohort, reads, book, ClaimOrder.project,
      ClaimOrder.rawWeight, ClaimOrder.accepted, Inv61.FeeInvariant, Inv61.weight]
  lots := rfl
  rep := rfl
  commitment := rfl
  retirement := by unfold Delivery.retirementCovered; decide

private def cut : Cut :=
  ⟨5, .cohort 2 [⟨7, 1, 1, 2⟩], some (.ordinary 1 1),
    .branch (.ordinary 2 1) (.ordinary 3 2)⟩

private def choose (owner outcome rep commitment : Nat) : Action :=
  .choose ⟨⟨owner, outcome, rep, commitment⟩, 0, false, false⟩

private def entries : List Entry :=
  [⟨10, .prepare ⟨0, 1⟩⟩, ⟨11, choose 2 1 4 1⟩, ⟨12, .materialize win⟩,
   ⟨12, .foreignChoice 4 ⟨8, 0, 7, 3⟩⟩, ⟨13, choose 1 0 7 3⟩, ⟨14, choose 3 2 5 2⟩]

private def trace : Trace :=
  ⟨0, cut, 1, 10, SourceGuard.deadline 1, [.prepare ⟨4, 0⟩], entries,
    fun _ => ⟨9, 3, 0, 0⟩, fun path => if path = [] then some 7 else none⟩

-- A small key function intentionally aliases outcomes 0 and 2 for one parent.
private def key (r : Request) : Nat := r.source * 2 + r.outcome % 2

private theorem separate : Inv11.ChildSlots.Separate key (fun _ => True) := by
  intro a b _ _ unequal same
  unfold key at same
  omega

private theorem valid : Valid trace (fun _ => True) where
  represented := by
    simp [trace, cut, Cut.Represented, Cut.currentRoot, Root.Represented, Cut.inventory,
      Root.inventory, FullAllocation.Inventory.pieces, FullAllocation.Root.inventory,
      FullAllocation.weight, Lot.piece]
  forkExists := by decide
  forkBeforeFreeze := by decide
  timeOrder := by decide
  recovery := Nat.le_refl _
  choicesOpen := by
    intro time read member
    change { time := time, action := .choose read } ∈ entries at member
    simp [entries, choose] at member
    rcases member with ⟨rfl, _⟩ | ⟨rfl, _⟩ | ⟨rfl, _⟩ <;> (unfold SourceGuard.choose; decide)
  preFreeze := by
    intro event member request req
    have same : event = .prepare ⟨4, 0⟩ := List.mem_singleton.mp member
    subst event
    have r := Option.some.inj req
    subst request
    decide
  foreign := by
    intro other record time member
    change { time := time, action := .foreignChoice other record } ∈ entries at member
    simp [entries, choose] at member
    obtain ⟨_, rfl, _⟩ := member
    decide
  sameBid := by
    intro time a member
    change { time := time, action := .materialize a } ∈ entries at member
    simp [entries, choose] at member
    obtain ⟨_, rfl⟩ := member
    rfl
  covered := fun _ _ _ _ => trivial

private theorem inventory : InventoryRun trace.cut.inventory.pieces [] trace.entries [] := by
  apply InventoryRun.frame _ trivial
  apply InventoryRun.choose _ (by unfold validExport; decide)
  apply InventoryRun.materialize win (List.Mem.head _) (by decide) rfl
  apply InventoryRun.frame _ trivial
  apply InventoryRun.choose _ (by unfold validExport; decide)
  apply InventoryRun.choose _ (by unfold validExport; decide)
  exact .done

private theorem full : FullAllocation.Covers trace.cut.inventory.pieces (records trace.entries) := by
  intro piece member
  change piece ∈ [Lot.piece ⟨7, 1, 1, 2⟩, ⟨1, 1, none⟩, ⟨2, 1, none⟩, ⟨3, 2, none⟩] at member
  simp only [List.mem_cons, List.not_mem_nil, or_false] at member
  rcases member with rfl | rfl | rfl | rfl <;> decide

theorem complete_at_deadline :
    fundingWrite trace key = 1 ∧
    (RecoveryBoundary.beforeFunding (boundary valid key inventory)).children.length = 2 ∧
    (Inv11.ChildSlots.run key trace.seals trace.events).counters 1 = ⟨4, 1, 0⟩ ∧
    fundingWrite trace key ≤ (RecoveryBoundary.beforeFunding (boundary valid key inventory)).children.length - 1 := by
  refine ⟨by decide, by decide, by decide, ?_⟩
  exact (full_recovery valid separate inventory ⟨0, 0⟩ trivial rfl full (by decide)).2

theorem same_bid_merge :
    (Delivery.winBacking win.reads win.receipt win.backing win.position).ownerCommitment = 3 ∧
    win.piece.commitment = 2 := by
  obtain ⟨_, _, before, marked, _, _, after⟩ := same_bid_delivery valid inventory
    (time := 12) (win := win) (by simp [trace, entries])
  have merged : live before (win.bid :: marked) win.piece.owner = 3 := after.symm.trans (by decide)
  exact ⟨after.trans merged, by decide⟩

-- The projected commitment agrees even when the fill and rate disagree.
example : (Lot.mk 7 1 2 1).piece = win.piece ∧
    (Lot.mk 7 1 2 1).filled ≠ Inv61.liveLots win.reads.engine win.receipt.path ∧
    (Lot.mk 7 1 2 1).commitmentPerLot ≠ win.backing.commitmentPerLot := ⟨rfl, by decide, by decide⟩

theorem pending_blocks_existing_position :
    ¬ validExport trace.cut.inventory.pieces [] ⟨⟨1, 0, 3, 1⟩, 0, false, false⟩ := by
  unfold validExport
  decide

theorem same_block_closed :
    ¬ SourceGuard.choose trace.fundingTime (SourceGuard.deadline trace.forkTime) :=
  no_late_choice valid (Nat.le_refl _)

theorem native_abi_key :
    Inv11.ChildSlots.nativeKey ⟨2^247 + 1, 2^255 + 2⟩ =
      0x2ed584549e2fcfa354091123042c5487c468cb10969a069fd0d9f5bed4d836 :=
  Inv11.ChildSlots.native_key_example

#print axioms complete_at_deadline
#print axioms same_bid_merge
#print axioms pending_blocks_existing_position
#print axioms same_block_closed
#print axioms native_abi_key

end Inv12.Journal.Examples
