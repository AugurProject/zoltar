import OrderExamples
import Lean.Elab.Command
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let env ← getEnv
  let allowed : List Name := [`propext, `Classical.choice, `Quot.sound]
  let entries := env.constants.toList.filter fun (name, _) =>
    name.toString.startsWith "Inv09.OrderHistory." ||
    (privateToUserName name).toString.startsWith "Inv09.OrderHistory."
  -- Lean 4.36 exports only `collectAxioms`; take the union over every audited declaration.
  let mut found : NameSet := {}
  for (name, _) in entries do
    for ax in (← collectAxioms name) do
      found := found.insert ax
  for ax in found.toList do
    unless allowed.contains ax do
      throwError "Unexpected axiom: {ax}"
  logInfo m!"Audited {entries.length} order history declarations. Axioms: {found.toList}"

#print axioms Inv09.OrderHistory.OpenHistory.import_assignment
#print axioms Inv09.OrderHistory.SealedHistory.committed
#print axioms Inv09.OrderHistory.SealedHistory.ahead
