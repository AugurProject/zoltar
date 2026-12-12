import ClaimHistory

namespace Inv10.TreeClock.CohortClock
open Comparison CommittedClaim

private def low : Key := ⟨10, 1⟩
private def mid : Key := ⟨20, 2⟩
private def cohort : Key := ⟨20, 3⟩
private def high : Key := ⟨30, 4⟩
private def lower : Tree := .branch 0 (.leaf low 0) (.leaf mid 0)
private def upper : Tree := .branch 0 (.leaf cohort 0) (.leaf high 0)
private def imported : Tree := .branch 0 lower upper

-- Boundary report stamps the upper subtree lazily, including an equal
-- threshold and an equal-price leaf in the other subtree.
example : suffix 20 1 imported =
    .branch 0 (.branch 0 (.leaf low 0) (.leaf mid 1)) (.branch 1 (.leaf cohort 0) (.leaf high 0)) := by
  rfl

example : readPath 0 [true, false] (sealRoot 20 5 6 imported) = some (cohort, 1) := by
  decide +kernel

example : readPath 0 [true, false] (sealRoot 20 6 6 imported) = some (cohort, 0) := by
  decide +kernel

-- Descent into the right subtree with an adverse cohort, then a report
-- above the whole root; neither advances the cohort epoch.
example : suffix 31 3 (suffix 25 2 (suffix 20 1 imported)) =
    .branch 0 (.branch 0 (.leaf low 0) (.leaf mid 1)) (.branch 1 (.leaf cohort 0) (.leaf high 2)) := by
  rfl

private def first : Quote := ⟨25, 10, 8⟩
private def recovery : Quote := ⟨20, 20, 18⟩
private def relapse : Quote := ⟨25, 30, 28⟩
private def sealed : Report := sealReport 20 5 5
private def opening := accepted sealed first
private def recoveredReport := accepted opening recovery
private def latest := accepted recoveredReport relapse

-- The cohort installs as the right child. Removing its left sibling after
-- equality recovery moves it to the root. Partial claim then reinserts it at
-- that same key, and the same adverse price opens a new episode.
private def pair : Tree := insert (cohort, 0) (some (.leaf low 0))
private def firstRoot : Tree := suffix first.price opening.epoch pair
private def recoveryRoot : Tree := suffix recovery.price recoveredReport.epoch firstRoot
private def moved : Tree := .leaf cohort 2
private def finalRoot : Tree := suffix relapse.price latest.epoch moved

theorem relapse_sequence_fixture :
    Steps cohort sealed (sealRoot 20 5 5 pair) [first, recovery, relapse] latest finalRoot := by
  apply Steps.accept first
  · exact ⟨trivial, trivial, by decide +kernel⟩
  apply Steps.accept recovery
  · exact ⟨trivial, trivial, by decide +kernel⟩
  apply Steps.edit (next := moved)
  · apply Edit.other (path := [false]) (taken := (low, 0)) (rest := some moved)
      (price := 10) (keep := false)
    · rfl
    · decide +kernel
    · rfl
  apply Steps.edit (next := moved)
  · apply Edit.partialClaim (path := []) (taken := (cohort, 2)) (rest := none)
    · rfl
    · rfl
  exact Steps.accept relapse (by trivial) Steps.done

private def emptySlot : Slot := ⟨0, 0, ⟨⟨0, 0⟩, 0, initialClock emptyReport, []⟩, false⟩

private def claimInputs : Context :=
  { auction := ⟨9, 1, ⟨1, 1⟩, fun _ => ⟨7, 0, 1⟩⟩
    cohortId := cohort.id
    remaining := 1
    cohort := ⟨⟨1, 1⟩, cohort.price, initialClock emptyReport, []⟩
    owners := fun _ => emptySlot
    lastId := 4
    report := latest
    cachedPrice := 25
    multiplier := 10000
    now := 35
    validUntil := 40 }

private def actual := atTouch claimInputs latest (cohort, 2)

private theorem final_unique : UniqueRows finalRoot := by
  intro a b ha hb _
  change a ∈ [(cohort, 2)] at ha
  change b ∈ [(cohort, 2)] at hb
  simp at ha hb
  exact ha.trans hb.symm

example :
    let obs := adverse latest (runClaim actual 1 11).receiver.clock (runClaim actual 1 11).receiver.threshold
    obs = 3 ∧ obs ≠ 0 ∧ obs ≤ latest.epoch := by
  exact standalone_from_trace (key := cohort) (ctx := claimInputs) (taken := (cohort, 2)) (path := []) (rest := none)
    (Imports.install (some (.leaf low 0))) (⟨trivial, trivial, by decide +kernel⟩)
    relapse_sequence_fixture ⟨by decide, by decide, by decide, trivial⟩
    final_unique rfl rfl 1 11 rfl (by decide)

example :
    let (r, c, _) := canonicalCohort cohort.price 20 5 5 [first, recovery, relapse]
    r.epoch = 3 ∧ readPath 0 [] finalRoot = some (cohort, c.observed) ∧
      adverse r c cohort.price = 3 ∧ elapsed r c 3 35 = 5 ∧ started r c 3 = 30 := by
  decide +kernel

example :
    let (r, c, _) := canonicalCohort cohort.price 20 5 5 [first, recovery, relapse]
    latest = r ∧ cohort = cohort ∧ { initialClock emptyReport with observed := 2 } = c := by
  apply detach_correspondence (key := cohort) (Imports.install (some (.leaf low 0)))
    (⟨trivial, trivial, by decide +kernel⟩) relapse_sequence_fixture (path := []) (taken := (cohort, 2)) (rest := none)
  · exact final_unique
  · rfl
  · rfl

example : (accepted opening ⟨25, 17, 18⟩).restart = 10 ∧
    (accepted opening ⟨25, 18, 18⟩).restart = 18 := by decide +kernel

private def receiver : Leaf := ⟨⟨1, 1⟩, low.price, initialClock emptyReport, []⟩
private def mergeCtx : Context := { claimInputs with
  owners := fun _ => ⟨low.id, 0, receiver, false⟩
  cachedPrice := 20 }

example :
    let root := sealRoot 20 5 6 pair
    let ctx := atTouch mergeCtx (sealReport 20 5 6) (cohort, 1)
    let claim := runClaim ctx 1 11
    let (_, clock) := finishMerge ctx low.id receiver 0 claim.receiver.threshold none
    readPath 0 [false] root = some (low, 0) ∧
    remove 0 [true] root = some ((cohort, 1), some (.leaf low 0)) ∧
    readPath 0 [] (.leaf low 0) = some (low, 0) ∧
    receiver.clock.observed = 0 ∧ effective clock = 1 := by
  have unique : UniqueRows (sealRoot 20 5 6 pair) := by
    intro a b ha hb ids
    change a ∈ [(low, 0), (cohort, 1)] at ha
    change b ∈ [(low, 0), (cohort, 1)] at hb
    simp only [List.mem_cons, List.not_mem_nil, or_false] at ha hb
    rcases ha with rfl | rfl <;> rcases hb with rfl | rfl <;> first | rfl | contradiction
  have result := merge_from_trace (ctx := mergeCtx) (bidId := 1) (caller := 11)
    (key := cohort) (price := 20) (time := 5) (deadline := 6)
    (taken := (cohort, 1)) (receiver := receiver) (receiverTaken := (low, 0))
    (sourcePath := [true]) (receiverPath := []) (rest := some (.leaf low 0))
    (rekeyed := .leaf low 0) (receiverRest := none)
    (Imports.install (some (.leaf low 0))) ⟨trivial, trivial, by decide +kernel⟩
    Steps.done unique rfl rfl rfl (by decide +kernel) (by decide +kernel) rfl rfl rfl
  exact ⟨rfl, rfl, rfl, result.2.1.symm, result.2.2.2.1 ▸ rfl⟩

#print axioms relapse_sequence_fixture
#print axioms final_unique

end Inv10.TreeClock.CohortClock
