import Observed

namespace Inv31.Dispatch.Example

set_option maxRecDepth 4096

def calls : Calls Nat where
  price := fun _ => 1
  blocked := fun _ => false
  returned := fun call balance =>
    if call.wrapperSender = env.feed ∧ call.target = env.ledger ∧
        call.selfSender = env.ledger ∧ call.owner = request.caller ∧
        call.callGasOperand = 100000 then
      if call.payload = first.data ∧ balance = initialBalance then some intermediateBalance
      else if call.payload = last.data ∧ balance = intermediateBalance then some finalBalance
      else none
    else none

def attempted (index : Nat) (success : Bool) : Attempt :=
  ⟨request.reportId, request.caller, index, true, success⟩

def observedAttempts : List Attempt := List.zipWith attempted [0, 1, 2] returnedFlags

theorem example_registration : register request = some saved := by
  simp [register, request, saved, admitted, requiredGas, ops, first, refused, last,
    Source.baseCallback, Source.maxCallback, Source.overhead, Source.maxData]

theorem example_completion :
    complete (context saved env) saved.batch (ledger env calls) env.settler true initialBalance =
      some (observedAttempts, finalBalance) := by
  decide

theorem example_failure_preserves_next_dispatch :
    remaining.afterReturn > remaining.spent + gasThreshold last ∧
    ∃ event later nextWorld,
      step (context saved env) saved.batch (ledger env calls) 2 last intermediateBalance =
        some (event, nextWorld) ∧ event.dispatched = true ∧
      run (context saved env) saved.batch (ledger env calls) [] 3 nextWorld =
        some (later, finalBalance) ∧
      observedAttempts = [attempted 0 true, attempted 1 false, event] ++ later := by
  exact adjacent_after_failure request saved env calls [first] [] refused last
    initialBalance intermediateBalance finalBalance [attempted 0 true] observedAttempts
    example_registration rfl rfl rfl (by decide) (by decide) (by decide) (by decide)
    (by decide) remaining example_completion

theorem example_exact_next_call :
    step (context saved env) saved.batch (ledger env calls) 2 last intermediateBalance =
      some (attempted 2 true, finalBalance) :=
  next_dispatch saved env calls 2 last intermediateBalance remaining
    example_failure_preserves_next_dispatch.1 (by decide) rfl rfl (by decide)

/-- Actual guard samples and the gas remaining at the outer return satisfy
the forward theorem, independently of the observed call return flags. -/
theorem example_forward_reserve :
    ∃ events final, complete (context saved env) saved.batch (ledger env calls)
        env.settler true initialBalance = some (events, final) ∧
      1588 < env.guardGas saved.batch.operations.length ∧
      events.map (fun event => (event.index, event.reportId, event.sponsor)) =
        (List.range saved.batch.operations.length).map (fun i => (i, saved.reportId, saved.sponsor)) := by
  apply dispatch_from_entry request saved env calls initialBalance
    (env.entryGas - env.guardGas 0) 1588 example_registration (by decide)
    (by decide) (by decide) _ (by decide)
  intro op mem
  simp only [saved, request, ops, List.mem_cons, List.not_mem_nil, or_false] at mem
  rcases mem with rfl | rfl | rfl <;> decide

/-- Hold the observed cumulative cost and returned call semantics fixed.
At the exact threshold the final slot dispatches. One less fails its guard. -/
theorem example_suffix_budget :
    let ctx := context saved env
    let spent := fun i => env.entryGas - env.guardGas i
    let need := dispatchBudget ctx saved.batch (ledger env calls) spent [last] 2 intermediateBalance
    let atOpening := fun gas => { ctx with callGas := fun i => gas - spent i }
    need = spent 2 + gasThreshold last + 1 ∧ need ≤ env.entryGas ∧
      run (atOpening need) saved.batch (ledger env calls) [last] 2 intermediateBalance =
        some ([attempted 2 true], finalBalance) ∧
      run (atOpening (need - 1)) saved.batch (ledger env calls) [last] 2 intermediateBalance = none := by
  decide

#print axioms example_suffix_budget
#print axioms example_forward_reserve
#print axioms example_registration
#print axioms example_completion
#print axioms example_failure_preserves_next_dispatch
#print axioms example_exact_next_call

end Inv31.Dispatch.Example
