import ServiceCompletion
import Lean.Elab.Command
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let env ← getEnv
  let allowed : List Name := [`propext, `Classical.choice, `Quot.sound]
  let entries := env.constants.toList.filter fun (name, _) => name.toString.startsWith "Inv09.Service."
  -- Lean 4.36 exports only `collectAxioms`; take the union over every audited declaration.
  let mut found : NameSet := {}
  for (name, _) in entries do
    for ax in (← collectAxioms name) do
      found := found.insert ax
  for ax in found.toList do
    unless allowed.contains ax do
      throwError "Unexpected axiom: {ax}"
  logInfo m!"Audited {entries.length} Service declarations. Axioms: {found.toList}"

open Inv09.Service

example : previewStatus false 1 11 20 9 3 5 5 8 = .ready := by decide
example : previewStatus false 1 11 19 9 3 5 5 8 = .insufficientSpare := by decide
example : previewStatus false 1 11 19 9 3 4 5 8 = .ready := by decide
example : previewStatus false 1 11 8 9 0 4 5 8 = .demandExceedsHealthy := by decide

example : checkedBoundaryPrice 3 2 0 = none := by decide
example : checkedBoundaryPrice 3 0 10000 = none := by decide
example : checkedBoundaryPrice (Inv09.Word.limit - 1) 1 10000 = none := by decide
example : boundaryPrice 3 1 10000 > boundaryPrice 3 2 10000 := by decide
example : boundaryPrice 6 9 20000 = boundaryPrice 2 3 20000 := by decide
example : boundaryPrice 2 2 20000 ≠ boundaryPrice 1 1 20000 := by decide
