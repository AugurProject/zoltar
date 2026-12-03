import FreezeInventory

namespace Inv12.FreezeInventory.Examples

open Inv09 (Leaf Tree)
open Journal (Lot)

private def book : List Bid := [⟨31, 101, 2⟩, ⟨37, 102, 5⟩, ⟨49, 103, 1⟩]
private def full : Lot := ⟨31, 101, 2, 7⟩
private def marginal : Lot := ⟨37, 102, 3, 7⟩

theorem fills_at_boundary :
    fills 5 7 0 book = [full, marginal, ⟨49, 103, 0, 7⟩] ∧
    winners 5 7 book = [full, marginal] := ⟨rfl, rfl⟩

private theorem initialized : Run 7 5 book [full, marginal] 5 35 :=
  Run.install ⟨[⟨31, 101, 2⟩], ⟨37, 102, 5⟩, [⟨49, 103, 1⟩], rfl, by decide, by decide⟩ (by decide)

private theorem partialRun : Run 7 5 book [marginal] 3 21 :=
  Run.remove (before := []) (after := [marginal]) initialized rfl rfl

private theorem drained : Run 7 5 book [] 0 0 :=
  Run.remove (before := []) (after := []) partialRun rfl rfl

private def entry (node k : Nat) : Leaf := ⟨node, k, k, 0⟩
private def position (id : Nat) : Position :=
  match id with
  | 11 => ⟨1, 101, 0⟩
  | 12 => ⟨2, 900, 0⟩
  | 13 => ⟨3, 201, 2⟩
  | 14 => ⟨4, 202, 3⟩
  | 15 => ⟨5, 203, 0⟩
  | 17 => ⟨7, 102, 0⟩
  | _ => ⟨0, 0, 0⟩

-- Node 5 still carries retirement data but is detached. With no current
-- batch the active root at roots[0] must not be read a second time.
private def index (emptyCurrent allClaimed : Bool) : Index where
  nodes node offset :=
    if offset = Inv09.Source.commitmentOffset then
      match node with
      | 1 => 31
      | 2 => if allClaimed then 0 else 21
      | 3 => 13
      | 4 => 17
      | 5 => 99
      | 6 => 52
      | 7 => 21
      | 8 => 52
      | _ => 0
    else if node = 6 ∧ offset = Inv09.Source.leftOffset then 1
    else if node = 6 ∧ offset = Inv09.Source.rightOffset then 2
    else if node = 8 ∧ offset = Inv09.Source.leftOffset then 1
    else if node = 8 ∧ offset = Inv09.Source.rightOffset then 7
    else 0
  roots batch :=
    match batch with
    | 0 => if allClaimed then 8 else 6
    | 2 => if emptyCurrent then 0 else 3
    | 3 => 4
    | _ => 0
  currentBatch := if emptyCurrent then 0 else 2
  nextBatch := 3
  positionId node := if (1 ≤ node ∧ node ≤ 5) ∨ node = 7 then node + 10 else 0
  positions := position
  retired node := node == 5

example : (index false false).currentBatch ≠ 0 ∧
    (index false false).nextBatch = (index false false).currentBatch + 1 := by decide

private def active : Tree := .branch (.leaf (entry 1 31)) (.leaf (entry 2 21))

private theorem activeRead : Checked (index false false) 0 6 active := by
  refine .branch (leftId := 1) (rightId := 2) (by decide) rfl rfl rfl ?_ ?_
  · exact .leaf (entry := entry 1 31) (by decide) rfl rfl (by decide) rfl rfl (by decide) rfl (by decide) rfl
  · exact .leaf (entry := entry 2 21) (by decide) rfl rfl (by decide) rfl rfl (by decide) rfl (by decide) rfl

private theorem nextRead (current claimed : Bool) :
    Checked (index current claimed) 3 4 (.leaf (entry 4 17)) := by
  cases current <;> cases claimed <;>
    refine .leaf (entry := entry 4 17) ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ <;> first | rfl | decide

private def threeRoots : Roots (index false false) where
  active := some active
  current := some (.leaf (entry 3 13))
  next := some (.leaf (entry 4 17))
  activeRead := activeRead
  currentRead := by
    change Checked (index false false) 2 3 (.leaf (entry 3 13))
    refine .leaf (entry := entry 3 13) ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ <;> first | rfl | decide
  nextRead := nextRead false false
  zeroWord := rfl
  distinctNodes := by decide

private def installed (remaining : Nat) : Install := ⟨12, 900, 7, remaining, 5, book⟩

private theorem partialRead : CohortRead (index false false) (some (installed 3)) [marginal] :=
  .installed (by decide) (by decide) (by decide) rfl rfl (by decide) partialRun

private theorem partialCoverage :
    ∀ i, some (installed 3) = some i → 0 < i.remaining →
      i.id ∈ (leaves threeRoots.active).map (index false false).id := by
  intro i same _
  cases same
  decide

private def threeReads : Reads (index false false) := ⟨82, 1000, 1000, 82, rfl, rfl, rfl⟩

theorem three_root_partial :
    let frozen := cut threeRoots (some (installed 3)) [marginal] 1000
    frozen.Represented ∧ FullAllocation.weight frozen.inventory.pieces = 82 ∧
    frozen.inventory.pieces.map FullAllocation.Liability.owner = [101, 102, 201, 202] ∧
    frozen.inventory.pieces.filterMap FullAllocation.Liability.bid = [37] := by
  refine ⟨(freeze_inventory threeRoots partialRead threeReads).1,
    (freeze_inventory threeRoots partialRead threeReads).2.2.2.symm, rfl, ?_⟩
  exact outstanding_bid_ids threeRoots partialRead 1000 partialCoverage

private def noCurrent : Roots (index true true) where
  active := some (.branch (.leaf (entry 1 31)) (.leaf (entry 7 21)))
  current := none
  next := some (.leaf (entry 4 17))
  activeRead := by
    change Checked (index true true) 0 8 (.branch (.leaf (entry 1 31)) (.leaf (entry 7 21)))
    refine .branch (leftId := 1) (rightId := 7) (by decide) rfl rfl rfl ?_ ?_
    · exact .leaf (entry := entry 1 31) (by decide) rfl rfl (by decide) rfl rfl (by decide) rfl (by decide) rfl
    · exact .leaf (entry := entry 7 21) (by decide) rfl rfl (by decide) rfl rfl (by decide) rfl (by decide) rfl
  currentRead := rfl
  nextRead := nextRead true true
  zeroWord := rfl
  distinctNodes := by decide

private theorem drainedRead : CohortRead (index true true) (some (installed 0)) [] :=
  .installed (by decide) (by decide) (by decide) rfl rfl (by decide) drained

theorem sentinel_and_last_removal :
    let frozen := cut noCurrent (some (installed 0)) [] 800
    frozen.current = none ∧ (installed 0).id ∉ noCurrent.entries.map (index true true).id ∧
    frozen.Represented ∧ FullAllocation.weight frozen.inventory.pieces = 69 ∧
    frozen.inventory.pieces.map FullAllocation.Liability.owner = [101, 102, 202] := by
  refine ⟨rfl, drainedRead.exhausted noCurrent rfl, ?_, ?_, rfl⟩
  · exact (freeze_inventory noCurrent drainedRead ⟨69, 800, 800, 69, rfl, rfl, rfl⟩).1
  · exact (freeze_inventory noCurrent drainedRead ⟨69, 800, 800, 69, rfl, rfl, rfl⟩).2.2.2.symm

private def sourceTrace : Journal.Trace where
  source := 5
  cut := cut threeRoots (some (installed 3)) [marginal] 1000
  forkTime := 1
  freezeTime := 2
  fundingTime := 2000000
  beforeFreeze := []
  entries := []
  otherSeals := fun _ => ⟨0, 0, 0, 0⟩
  bidAt := fun _ => none

theorem first_funding_bridge :
    FullAllocation.AtFreeze (sourceTrace.sourceView (fun _ => 0)) sourceTrace.cut.inventory ∧
    (FirstFunding.freeze sourceTrace 2 FirstFunding.constructed).cash = 1000 ∧
    (FirstFunding.freeze sourceTrace 2 FirstFunding.constructed).commitment = 82 ∧
    sourceTrace.cut.inventory.pieces.filterMap FullAllocation.Liability.bid = [37] :=
  (first_funding_freeze threeRoots partialRead threeReads sourceTrace rfl partialCoverage
    (fun _ => 0) 2 FirstFunding.constructed rfl).2

#print axioms fills_at_boundary
#print axioms three_root_partial
#print axioms sentinel_and_last_removal
#print axioms first_funding_bridge

end Inv12.FreezeInventory.Examples
