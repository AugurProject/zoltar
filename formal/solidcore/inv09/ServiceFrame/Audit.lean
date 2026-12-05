import ServiceFrame
import Lean.Elab.Command
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let env ← getEnv
  let allowed : List Name := [`propext, `Classical.choice, `Quot.sound]
  let entries := env.constants.toList.filter fun (name, _) =>
    name.toString.startsWith "Inv09.ServiceFrame."
  let (_, collected) := (((entries.map (·.1)).forM CollectAxioms.collect).run env).run {}
  for ax in collected.axioms do
    unless allowed.contains ax do
      throwError "Unexpected axiom: {ax}"
  logInfo m!"Audited {entries.length} ServiceFrame declarations. Axioms: {collected.axioms}"

open Inv09 Inv09.ServiceFrame

example (a n : Option Tree) : promote ⟨a, none, n⟩ = ⟨a, n, none⟩ := rfl
example (a n : Option Tree) (c : Tree) :
    promote ⟨a, some c, n⟩ = ⟨a, some c, n⟩ := rfl
