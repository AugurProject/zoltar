import Completion
import Lean.Elab.Command
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let env ← getEnv
  let allowed : List Name := [`propext, `Classical.choice, `Quot.sound]
  let entries := env.constants.toList.filter fun (name, _) =>
    let s := name.toString
    s.startsWith "Inv09." ||
      (s.startsWith "_private." && (s.splitOn ".Inv09.").length > 1)
  -- Lean 4.36 exports only `collectAxioms`; take the union over every INV-09 declaration.
  let mut found : NameSet := {}
  for (name, _) in entries do
    for ax in (← collectAxioms name) do
      found := found.insert ax
  for ax in found.toList do
    unless allowed.contains ax do
      throwError "Unexpected axiom: {ax}"
  logInfo m!"Audited {entries.length} INV-09 declarations. Axioms: {found.toList}"

#print axioms Inv09.Tree.eligibleAmount_eq_sum
#print axioms Inv09.stored_query_eq_sum
#print axioms Inv09.root_query_value
#print axioms Inv09.checked_cohort_total
#print axioms Inv09.full_query_eq_sum
#print axioms Inv09.request_transition
#print axioms Inv09.admission_fits
#print axioms Inv09.combinedEligible_eq_refreshPathDelta
#print axioms Inv09.completion_preserves_demand
#print axioms Inv09.boundary_price_monotone

open Inv09

private def moved : Leaf := ⟨2, 5, 11, 0⟩
private def queued : Leaf := ⟨3, 6, 48, 7⟩
private def afterNext (r : Nat) : Option Tree :=
  some (.branch (.leaf {moved with retainedCommitment := r}) (.leaf queued))

example : combinedEligible 5 (some (.leaf moved)) (some (.leaf queued)) = 18 := by decide
example : combinedEligible 5 none (afterNext 3) = 10 := by decide
example : combinedEligible 5 none (afterNext 0) = 7 := by decide
example : combinedEligible 6 (some (.leaf moved)) (some (.leaf queued)) =
    combinedEligible 6 none (afterNext 3) := by decide

-- Concrete Node-word projection exercising right-subtree accumulation.
private def words (id offset : Nat) : Nat :=
  if id = 1 then
    if offset = Source.leftOffset then 2
    else if offset = Source.rightOffset then 3
    else if offset = Source.priceOffset then 5
    else if offset = Source.maximumPriceOffset then 6
    else if offset = Source.retainedCommitmentOffset then 10
    else 0
  else if id = 2 then
    if offset = Source.priceOffset || offset = Source.maximumPriceOffset then 5
    else if offset = Source.retainedCommitmentOffset then 3
    else 0
  else if id = 3 then
    if offset = Source.priceOffset || offset = Source.maximumPriceOffset then 6
    else if offset = Source.retainedCommitmentOffset then 7
    else 0
  else 0

example : refreshAt words 1 = some 10 := by decide
example : cursorQuery words 6 true 3 1 0 = some 7 := by decide
example : cursorQuery words 7 true 3 1 0 = some 0 := by decide
example : cursorQuery words 5 true 3 1 0 = some 10 := by decide
example : cursorQuery words 5 true 3 1 (Word.limit - 1) = none := by decide
example : Source.reductionBlocked 5 5 (10 - 6 - 1) (11 - 3) := by unfold Source.reductionBlocked; decide
example : ¬ Source.reductionBlocked 4 5 (10 - 6 - 1) (11 - 3) := by unfold Source.reductionBlocked; decide
