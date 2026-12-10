import Inv40MainBindings

set_option autoImplicit false

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division

namespace Inv40.Main

theorem forkGetter (n : Nat) (c : Context) (r after : Runtime) (i s d : Nat)
    (hi : i < 2^248) (hs : s < R) (hd : d < R) (positive : 0 < d)
    (events : Trace) (supply : providerReturns (n+3) model.core.table c r after i s events)
    (divisor : after.loadImmutableField c "forkThresholdDivisor" = pure (.word d)) :
    ∃ fn, model.core.findFunctionByName? "getForkThresholdAttoRep" = some fn ∧
      Yields (Stmt.eval (n+9) model.core.table c (entry r i) fn.body) events
        (.returned (entry after i) [.word (fork s d)]) := by
  obtain ⟨fn, found, _, _, body⟩ := publicSignature
  exact ⟨fn, found, body.symm ▸ getter_run n model.core.table helperLinked c r after
    i s d hi hs hd positive events supply divisor⟩

/-- The non-decision operation is the current library helper, applied to the
    fork getter's result. The effective divisor `2*d` is only mathematical. -/
theorem nonDecisionHelper (n : Nat) (c : Context) (r : Runtime) (s d : Nat)
    (hs : s < R) (positive : 0 < d) :
    ∃ fn, utils.core.table.lookup? halfKey = some fn ∧
      Stmt.eval (n+3) utils.core.table c (arithmeticFrame .nonDecisionThreshold r (fork s d)) fn.body =
        pure (.returned (arithmeticFrame .nonDecisionThreshold r (fork s d)) [.word (fork s (2*d))]) := by
  obtain ⟨fn, found, _, _, body⟩ := halfLinked
  refine ⟨fn, found, ?_⟩
  rw [body, ← nonDecision_eq s d positive]
  exact half_helper_run n utils.core.table c r (fork s d) (fork_fits s d hs positive)

/-- Execute the actual public fork selector and the actual current library body
    under a fail-closed empty responder, on the same frozen-genesis boundaries. -/
private def frozenGenesis (s d : Nat) : Option (Nat × Nat) := do
  let context := model.core.context
  let universes ← context.storageField? "universes"
  let frozen ← context.storageField? "frozenGenesisTheoreticalSupply"
  let state := ((State.empty.storeSlot (mappingStorageSlot universes.slot 0) 1).storeFieldWord
    frozen s).storeImmutable "forkThresholdDivisor" (.word d)
  let .returned _ [.word threshold] ← TypeCheck.CheckedContract.call? 50000 model
    (.name "getForkThresholdAttoRep") state [.word 0] | none
  let fn ← utils.core.table.lookup? halfKey
  let initial : Runtime := { state := State.empty, locals := [] }
  let result := Stmt.eval 50000 utils.core.table utils.core.context
    (arithmeticFrame .nonDecisionThreshold initial threshold) fn.body
  let .ok (.returned _ [.word half]) := SolI.runWith [] result | none
  return (threshold, half)

theorem publicBoundary : frozenGenesis 11 5 = some (3, 2) ∧ frozenGenesis 10 5 = some (2, 1) ∧
    frozenGenesis 1 5 = some (1, 1) ∧ frozenGenesis 0 5 = some (0, 0) := by native_decide

end Inv40.Main

/-- Lean 4.36 names each native evaluator fact separately. Keep the existing
    recursive allowlist and require every native fact to assert a Bool is true. -/
private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv40.Main.forkGetter, ``Inv40.Main.nonDecisionHelper, ``Inv40.fork_le,
      ``Inv40.bothSteps, ``Inv40.nonDecision_eq, ``Inv40.Main.publicBoundary] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected INV-40 axiom {dep}"
