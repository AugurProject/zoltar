import Frame
import Lean.Elab.Command
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let env ← getEnv
  let entries := env.constants.toList.filter fun (name, _) =>
    let s := name.toString
    s.startsWith "Inv09.Mutation." ||
      (s.startsWith "_private." && (s.splitOn ".Inv09.Mutation.").length > 1)
  -- Lean 4.36 exports only `collectAxioms`; take the union over every audited declaration.
  let mut found : NameSet := {}
  for (name, _) in entries do
    for ax in (← collectAxioms name) do
      found := found.insert ax
  for ax in found.toList do
    unless ax ∈ [`propext, `Classical.choice, `Quot.sound] do
      throwError "Unexpected axiom: {ax}"
  logInfo m!"Audited {entries.length} mutation declarations. Axioms: {found.toList}"
