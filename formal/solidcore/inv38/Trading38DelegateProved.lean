import Trading38DelegatedHistory
import Trading38TransferSuccess

private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Trading38.Transfer.actualPublicTransfer,``Trading38.Allowance.actualTransferFrom,
      ``Trading38.Allowance.publicDelegateBooks,``Trading38.Allowance.DelegatedHistory.preserves,
      ``Trading38.Allowance.DelegatedHistory.physicalLocked] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current LP delegated-history axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Trading38.Allowance.motionAllowanceBooks,``Trading38.Allowance.framed] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure LP framing axiom {dep}"

#print axioms Trading38.Transfer.actualPublicTransfer
#print axioms Trading38.Allowance.actualTransferFrom
#print axioms Trading38.Allowance.DelegatedHistory.preserves
#print axioms Trading38.Allowance.DelegatedHistory.physicalLocked
