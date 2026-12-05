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
  let (_, collected) := (((entries.map (·.1)).forM CollectAxioms.collect).run env).run {}
  for ax in collected.axioms do
    unless ax ∈ [`propext, `Classical.choice, `Quot.sound] do
      throwError "Unexpected axiom: {ax}"
  logInfo m!"Audited {entries.length} mutation declarations. Axioms: {collected.axioms}"
