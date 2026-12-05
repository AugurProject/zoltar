import First

namespace Inv10.FirstObservation
open TreeClock TreeClock.CohortClock Comparison CommittedClaim

private def adverseCache : List Arrival := [⟨1, 4, 10⟩, ⟨7, 6, 12⟩]
private def postSeal : List Arrival := [⟨8, 15, 20⟩]

theorem fresh_cache_uses_seal_time :
    (quoteAt 0 1 (importedQuotes adverseCache 11 postSeal)).map (fun q => (q.price, q.time)) =
      some (7, 11) := rfl

theorem deadline_equality_uses_next_acceptance :
    (quoteAt 0 1 (importedQuotes adverseCache 12 postSeal)).map (fun q => (q.price, q.time)) =
      some (8, 15) := rfl

theorem fresh_healthy_seal_advances_cutoff :
    cutoff 7 0 0 (importedQuotes adverseCache 11 postSeal) = 1 ∧
      (quoteAt 0 2 (importedQuotes adverseCache 11 postSeal)).map (·.time) = some 15 :=
  ⟨rfl, rfl⟩

theorem same_block_recovery_and_relapse :
    let prior := record emptyReport 8 9
    let history := operating 20 [⟨8, 9, 20⟩, ⟨3, 9, 20⟩, ⟨8, 9, 20⟩]
    let (report, clock, _) := cohortReports 3 history prior (initialClock prior) 9
    adverse report clock 3 = 4 ∧ report.time 4 = 9 := ⟨rfl, rfl⟩

theorem new_leaf_does_not_inherit_pending_root_tag :
    let old := Tree.branch 8 (.leaf ⟨3, 1⟩ 0) (.leaf ⟨6, 2⟩ 0)
    (⟨5, 3⟩, 0) ∈ rows 0 (install ⟨5, 3⟩ (some old)) ∧
      (⟨6, 2⟩, 8) ∈ rows 0 (install ⟨5, 3⟩ (some old)) := by decide

theorem distinct_owners_can_open_at_different_epochs :
    let first := record emptyReport 8 10
    let next := accepted first ⟨8, 20, 30⟩
    adverse next (initialClock emptyReport) 3 = 1 ∧
      adverse next (initialClock first) 3 = 2 := ⟨rfl, rfl⟩

private def OpensAt (prior final : Report) (row : Row) (epoch time : Nat) : Prop :=
  let clock := { initialClock prior with observed := row.2 }
  adverse final clock row.1.price = epoch ∧ auctionStart final clock epoch = time

theorem opening_at {key : Key} {prior final : Report} {qs : List Quote} {row : Row}
    {epoch time : Nat} (result : FirstResult key prior final qs row)
    (observed : adverse final { initialClock prior with observed := row.2 } row.1.price = epoch)
    (positive : epoch ≠ 0) (lookup : (quoteAt prior.epoch epoch qs).map (·.time) = some time) :
    OpensAt prior final row epoch time := by
  refine ⟨observed, ?_⟩
  have opens := result.2.2.2.2 (observed ▸ positive)
  rw [observed] at opens
  obtain ⟨_, _, opening, found, _, start, _⟩ := opens
  simpa [found, start] using lookup

private def creationCapital : Capital := ⟨3, 10^18⟩
private def creationKey := birthKey 2 creationCapital 10000
private def creationPrior := record emptyReport 2 9
private def creationArrivals : List Arrival := [⟨3, 10, 30⟩, ⟨3, 15, 35⟩, ⟨8, 20, 40⟩]
private def creationQuotes := operating 25 creationArrivals
private def creationRoots : Nat → Option Tree
  | 0 => some (.leaf ⟨6, 1⟩ 0)
  | 2 => some (.leaf ⟨2, 2⟩ 0)
  | _ => none

private def creationActive := install creationKey (creationRoots 0)
private def creationHealthy := accepted creationPrior ⟨3, 10, 25⟩
private def creationTagged := suffix 3 creationHealthy.epoch creationActive

private def creationRequest : RetirementRequest creationKey creationTagged 2 where
  path := [false]
  taken := (creationKey, 2)
  remainingActive := some (.leaf ⟨6, 1⟩ 2)
  previousNext := creationRoots 2
  distinctBatch := by decide
  uniqueActive := by decide
  detach := rfl
  tracked := rfl

private def destinationHealthy := accepted creationHealthy ⟨3, 15, 30⟩
private def creationFinal := accepted destinationHealthy ⟨8, 20, 35⟩
private def creationDestination := insert creationRequest.taken creationRequest.previousNext
private def destinationTagged := suffix 3 destinationHealthy.epoch creationDestination
private def creationEnd := suffix 8 creationFinal.epoch destinationTagged
private def creationRow : Row := (creationKey, 3)

private theorem creationSteps :
    PositionSteps creationKey 0 creationPrior creationActive creationQuotes 2 creationFinal creationEnd :=
  .accept ⟨3, 10, 25⟩ 1 2 .active (by decide) ⟨trivial, trivial, by decide⟩
    (.request creationRequest
      (.accept ⟨3, 15, 30⟩ 1 2 .next (by decide) ⟨trivial, trivial, by decide⟩
        (.accept ⟨8, 20, 35⟩ 1 2 .next (by decide) ⟨trivial, trivial, by decide⟩ .done)))

private theorem creationUnique : UniqueRows creationEnd := by
  change UniqueRows (.branch 0 (.leaf ⟨2, 2⟩ 0) (.leaf ⟨3, 3⟩ 3))
  simp [UniqueRows, rows]
  grind

theorem creation_requests_retirement :
    FirstResult creationKey creationPrior creationFinal creationQuotes creationRow ∧
      effective { initialClock creationPrior with observed := creationRow.2 } = 3 ∧
      OpensAt creationPrior creationFinal creationRow 4 20 ∧
      (∀ row ∈ contents creationRequest.remainingActive, row.1.id ≠ creationKey.id) ∧
      ∃ path row, readPath 0 path creationEnd = some row ∧
        FirstResult creationKey creationPrior creationFinal creationQuotes row := by
  have result := ordinary_creation (path := [true]) (row := creationRow) creationRoots
    2 creationCapital 10000 9 25 creationArrivals creationSteps creationUnique rfl rfl
  exact ⟨result, result.2.1, opening_at result rfl (by decide) rfl,
    (retirement_move creationRequest (stamp := 2) (by decide)).2.1,
    first_observation_readback 9 (installed_row _ _) creationSteps creationUnique⟩

private def splitKey : Key := ⟨3, 3⟩
private def splitPrior := record emptyReport 3 9
private def splitArrivals : List Arrival := [⟨8, 14, 25⟩]
private def splitQuotes := operating 20 splitArrivals
private def splitFinal := accepted splitPrior ⟨8, 14, 20⟩
private def splitRoots : Nat → Option Tree
  | 1 => some (.leaf ⟨2, 1⟩ 0)
  | _ => none
private def splitTree := install splitKey (splitRoots 1)
private def splitRow : Row := (splitKey, 0)

private theorem splitUnique : UniqueRows splitTree := by
  change UniqueRows (.branch 0 (.leaf ⟨2, 1⟩ 0) (.leaf ⟨3, 3⟩ 0))
  simp [UniqueRows, rows]
  grind

theorem retiring_takeover_receiver :
    FirstResult splitKey splitPrior splitFinal splitQuotes splitRow ∧
      OpensAt splitPrior splitFinal splitRow 2 14 := by
  have steps : PositionSteps splitKey 1 splitPrior splitTree splitQuotes 1 splitFinal splitTree :=
    .accept ⟨8, 14, 20⟩ 1 2 .current (by decide) ⟨trivial, trivial, by decide⟩ .done
  have result := ordinary_split (path := [true]) (splitPath := [true]) (row := splitRow)
    (taken := splitRow) (rest := splitRoots 1) splitRoots 1 2 .current 2 3 splitKey 9 20 splitArrivals
    splitUnique rfl rfl steps splitUnique rfl rfl
  exact ⟨result, opening_at result rfl (by decide) rfl⟩

private def importKey : Key := ⟨3, 1⟩
private def importRow : Row := (importKey, 0)
private def importTree := install importKey none
private def freshFinal := accepted (accepted emptyReport ⟨7, 11, 12⟩) ⟨8, 15, 12⟩
private def expiredFinal := accepted emptyReport ⟨8, 15, 12⟩

private theorem importUnique : UniqueRows importTree := by
  simp [UniqueRows, importTree, install, TreeClock.insert, rows]

theorem fresh_import_endpoint :
    FirstResult importKey emptyReport freshFinal (importedQuotes adverseCache 11 postSeal) importRow ∧
      OpensAt emptyReport freshFinal importRow 1 11 := by
  have steps : PositionSteps importKey 2 emptyReport importTree (importedQuotes adverseCache 11 postSeal)
      2 freshFinal importTree :=
    .accept ⟨7, 11, 12⟩ 1 2 .next (by decide) trivial
      (.accept ⟨8, 15, 12⟩ 1 2 .next (by decide) trivial .done)
  have result := imported_position (path := []) (row := importRow) .next adverseCache 11 postSeal
    (.install none) steps importUnique rfl rfl
  exact ⟨result, opening_at result rfl (by decide) rfl⟩

theorem expired_import_endpoint (sealTime : Nat) (expired : 12 ≤ sealTime) :
    FirstResult importKey emptyReport expiredFinal (importedQuotes adverseCache sealTime postSeal) importRow ∧
      OpensAt emptyReport expiredFinal importRow 1 15 := by
  have quotes : importedQuotes adverseCache sealTime postSeal = [⟨8, 15, 12⟩] := by
    have h : ¬ sealTime < (importCache adverseCache).validUntil := Nat.not_lt.mpr expired
    simp [importedQuotes, activation, h]
    rfl
  have steps : PositionSteps importKey 2 emptyReport importTree (importedQuotes adverseCache sealTime postSeal)
      2 expiredFinal importTree := by
    rw [quotes]
    exact .accept ⟨8, 15, 12⟩ 1 2 .next (by decide) trivial .done
  have result := imported_position (path := []) (row := importRow) .next adverseCache sealTime postSeal
    (.install none) steps importUnique rfl rfl
  exact ⟨result, opening_at result rfl (by decide) (by rw [quotes]; rfl)⟩

theorem import_deadline_endpoints :
    (FirstResult importKey emptyReport expiredFinal (importedQuotes adverseCache 12 postSeal) importRow ∧
      OpensAt emptyReport expiredFinal importRow 1 15) ∧
    (FirstResult importKey emptyReport expiredFinal (importedQuotes adverseCache 13 postSeal) importRow ∧
      OpensAt emptyReport expiredFinal importRow 1 15) :=
  ⟨expired_import_endpoint 12 (by decide), expired_import_endpoint 13 (by decide)⟩

#print axioms opening_at
#print axioms creationSteps
#print axioms creationUnique
#print axioms creation_requests_retirement
#print axioms splitUnique
#print axioms retiring_takeover_receiver
#print axioms importUnique
#print axioms fresh_import_endpoint
#print axioms expired_import_endpoint
#print axioms import_deadline_endpoints

#print axioms fresh_cache_uses_seal_time
#print axioms deadline_equality_uses_next_acceptance
#print axioms fresh_healthy_seal_advances_cutoff
#print axioms same_block_recovery_and_relapse
#print axioms new_leaf_does_not_inherit_pending_root_tag

#print axioms distinct_owners_can_open_at_different_epochs

end Inv10.FirstObservation
