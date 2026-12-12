import ServiceFrame
import Lean.Elab.Command
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let env ← getEnv
  let allowed : List Name := [`propext, `Classical.choice, `Quot.sound]
  let entries := env.constants.toList.filter fun (name, _) =>
    name.toString.startsWith "Inv09.ServiceFrame."
  -- Lean 4.36 exports only `collectAxioms`; take the union over every audited declaration.
  let mut found : NameSet := {}
  for (name, _) in entries do
    for ax in (← collectAxioms name) do
      found := found.insert ax
  for ax in found.toList do
    unless allowed.contains ax do
      throwError "Unexpected axiom: {ax}"
  logInfo m!"Audited {entries.length} ServiceFrame declarations. Axioms: {found.toList}"

open Inv09 Inv09.ServiceFrame

example (a n : Option Tree) : promote ⟨a, none, n⟩ = ⟨a, n, none⟩ := rfl
example (a n : Option Tree) (c : Tree) :
    promote ⟨a, some c, n⟩ = ⟨a, some c, n⟩ := rfl
