import BirthWrites
namespace Inv10.BirthWrites
open TreeClock TreeClock.CohortClock FirstObservation Comparison

private theorem leaf_endpoint {id stamp : Nat} {key : Key} {prior final : Report} {qs : List Quote}
    (endpoint : Endpoint id key prior final qs (.leaf key stamp)) :
    FirstResult key prior final qs (key, stamp) := by
  obtain ⟨path, row, read, _, result⟩ := endpoint
  cases path with
  | nil =>
    have eq : (key, stamp) = row := by simpa [readPath] using read
    exact eq ▸ result
  | cons => simp [readPath] at read

private def ordinaryCaller : Caller := ⟨7, 7, 9⟩
private def ordinaryInitial : Storage :=
  ⟨4, 17, fun who => if who = 9 then ⟨4, 1⟩ else ⟨0, 0⟩,
    fun _ => none, fun _ => none, fun _ => none, emptyReport⟩

private def ordinaryArrivals : List Arrival := [⟨3, 15, 35⟩, ⟨8, 20, 40⟩]
private def ordinaryKey : Key := ⟨3, 5⟩
private def ordinaryRoot : Tree := .leaf ordinaryKey 0
private def ordinaryHealthy := accepted emptyReport ⟨3, 15, 30⟩
private def ordinaryFinal := accepted ordinaryHealthy ⟨8, 20, 35⟩
private def ordinaryEnd : Tree := .leaf ordinaryKey 1
private def ordinaryClock : Clock := { initialClock emptyReport with observed := 1 }

theorem settled_sponsor_birth :
    let settled := { ordinaryInitial with
      owners := write ordinaryInitial.owners 9 ⟨0, 3⟩ }
    BirthRead (ordinaryWrites settled 9 (10^18) 10000) 9 5 18 0 ordinaryKey ⟨3, 10^18⟩
      emptyReport ordinaryRoot ∧
    FirstResult ordinaryKey emptyReport ordinaryFinal (operating 30 ordinaryArrivals) (ordinaryKey, 1) ∧
    adverse ordinaryFinal ordinaryClock 3 = 2 ∧
    auctionStart ordinaryFinal ordinaryClock 2 = 20 := by
  have steps : PositionSteps ordinaryKey 0 emptyReport ordinaryRoot (operating 30 ordinaryArrivals)
      0 ordinaryFinal ordinaryEnd :=
    .accept ⟨3, 15, 30⟩ 1 2 .active (by decide) trivial
      (.accept ⟨8, 20, 35⟩ 1 2 .active (by decide) trivial .done)
  have unique : UniqueRows ordinaryEnd := by simp [UniqueRows, ordinaryEnd, rows]
  have result := ordinary_first ordinaryInitial ordinaryCaller 2 0 (10^18) 10000 10 30
    ordinaryArrivals (root := ordinaryEnd) (final := ordinaryFinal) (finalBatch := 0) rfl
    (by simpa [ordinaryCaller, ordinaryInitial, capitalOwner, settle, ordinaryKey, ordinaryRoot,
      birthKey, maxPrice, bps, pricePrecision, install, TreeClock.insert] using steps) unique
  exact ⟨result.1, leaf_endpoint result.2, rfl, rfl⟩

private def target : Position := ⟨13, 1, 21, 0, false⟩
private def targetLeaf : Leaf := ⟨4, ⟨4, 2 * 10^18⟩, 2, 15 * 10^17, 0, false⟩
private def targetKey : Key := ⟨2, 4⟩
private def splitPrior := record emptyReport 3 10
private def splitInitial : Storage :=
  ⟨4, 21, fun who => if who = 13 then ⟨4, 0⟩ else if who = 15 then ⟨0, 4⟩ else ⟨0, 0⟩,
    fun i => if i = 4 then some target else none,
    fun n => if n = 21 then some targetLeaf else none,
    fun b => if b = 1 then some (.leaf targetKey 0) else
      if b = 0 then some (.leaf ⟨7, 1⟩ 0) else none, splitPrior⟩

private def split : Split where
  caller := ⟨15, 7, 13⟩
  targetId := 4
  debit := 1
  commitment := 10^18
  reward := 1
  multiplier := 10000
  minimum := 1
  current := 1
  next := 2
  place := .current
  liquidationPrice := 3
  returnedRep := 0
  remaining := 0

private def splitKey : Key := ⟨5, 5⟩
private def splitRow : Row := (splitKey, 0)
private def splitRoot : Tree := .leaf splitKey 0
private def splitArrivals : List Arrival := [⟨8, 30, 50⟩]
private def splitFinal := accepted splitPrior ⟨8, 30, 40⟩
private def prepared := split.prepared splitInitial target targetLeaf (targetKey, 0) none

-- Raw price 4, uncertainty 1%, and the default owner health target.
private def ceilQuot (n d : Nat) := (n + d - 1) / d
private def oracleDenominator : Nat := 10^7
private def uncertainty : Nat := 100000
private def conservative : Nat := ceilQuot (4 * oracleDenominator) (oracleDenominator - uncertainty)
private def ownerPrice (floorEpoch floor : Nat) : Nat :=
  if floorEpoch = splitPrior.epoch then max conservative floor else conservative

private def requiredPrincipal (price : Nat) : Nat :=
  ceilQuot (ceilQuot (ceilQuot (split.commitment * price) (10^18) * split.multiplier) 10000
    * 10000) 10000

theorem distinct_receiver_in_captured_batch :
    let after := split.completed splitInitial prepared targetLeaf splitRow none
    split.liquidationPrice = 4 * oracleDenominator / (oracleDenominator + uncertainty) ∧
    ownerPrice splitPrior.epoch 0 = 5 ∧
    requiredPrincipal (ownerPrice splitPrior.epoch 0) = (split.capital splitInitial).rep ∧
    (split.capital splitInitial).rep < requiredPrincipal (ownerPrice splitPrior.epoch 6) ∧
    split.commitment < targetLeaf.capital.commitment ∧ split.debit = split.reward ∧
    (after.owners 13).positionId = 4 ∧
    after.positions 4 = some { target with batch := 0 } ∧
    BirthRead after 15 5 23 1 splitKey ⟨5, 10^18⟩ splitPrior splitRoot ∧
    FirstResult splitKey splitPrior splitFinal (operating 40 splitArrivals) splitRow ∧
    adverse splitFinal (initialClock splitPrior) 5 = 2 ∧
    auctionStart splitFinal (initialClock splitPrior) 2 = 30 := by
  have unique : UniqueRows splitRoot := by simp [UniqueRows, splitRoot, rows]
  have steps (rest : Option Tree)
      (detach : remove 0 [] splitRoot = some (splitRow, rest)) :
      PositionSteps splitKey 1 splitPrior (insert splitRow rest) (operating 40 splitArrivals)
        1 splitFinal splitRoot := by
    have eq : rest = none := (congrArg Prod.snd (Option.some.inj detach)).symm
    subst rest
    exact .accept ⟨8, 30, 40⟩ 1 2 .current (by decide) trivial .done
  have result := split_first splitInitial split target targetLeaf
    (sourcePath := []) (replacementPath := []) (sourceRest := none)
    (sourceRow := (targetKey, 0)) (receiverRow := splitRow)
    rfl rfl rfl rfl (by decide) rfl rfl rfl rfl rfl 15 40 splitArrivals
    (by intro tree eq; change none = some tree at eq; contradiction)
    (by intro row mem; change row ∈ [] at mem; simp at mem)
    rfl rfl steps unique
  obtain ⟨rest, detach, preserved, birth, endpoint⟩ := result.2
  have eq : rest = none := (congrArg Prod.snd (Option.some.inj detach)).symm
  subst rest
  exact ⟨rfl, rfl, rfl, by decide, by decide, rfl, preserved, rfl, birth, leaf_endpoint endpoint, rfl, rfl⟩

-- Model-only clock readback for an adverse, underfunded replacement.
theorem uncleared_receiver_keeps_nonzero_mutation :
    let adverseSplit := { split with liquidationPrice := 6 }
    let after := adverseSplit.completed splitInitial prepared targetLeaf splitRow none
    maxPrice (adverseSplit.capital splitInitial) adverseSplit.multiplier < adverseSplit.liquidationPrice ∧
    after.positions 5 = some ⟨15, 1, 23, 1, false⟩ := by
  refine ⟨by decide, ?_⟩
  simp [Split.completed, replaceReceiver, Split.allocated, allocateReceiver, allocate, linkOwner,
    prepared, Split.prepared, sourceWrites, Split.settled, Split.receiver, capitalOwner,
    Split.batch, batchId, Split.destination, destinationAfterReplace, Split.retained,
    retainedTransfer, split, splitInitial, write, settle, splitPrior, record, emptyReport,
    insertCounter, reinsertBatch, targetLeaf, target, Split.capital, maxPrice, bps, pricePrecision]

#print axioms leaf_endpoint
#print axioms settled_sponsor_birth
#print axioms distinct_receiver_in_captured_batch
#print axioms uncleared_receiver_keeps_nonzero_mutation

end Inv10.BirthWrites
