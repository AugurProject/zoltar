import Inv45MainFormatterCall

open SolidCore.Solidity.Source
namespace Inv45.MainFormat

/-- Execute the actual current generated formatter with no external responder. -/
private def sample (value : Int) : Option (List Nat) := do
  let initial : Runtime := { state:=State.empty,locals:=[] }
  let execution := Stmt.eval 50000 model.core.table model.core.context
    (entry initial value (.bytes [])) fn.body
  let .ok (.returned after [out]) := SolI.runWith [] execution | none
  let .ok (.bytes bytes) := after.derefMemoryValue out | none
  return bytes

theorem boundaries : sample 0=some [48] ∧ sample 1000000000000000000=some [49] ∧
    sample 12000000000000000=some [48,46,48,49,50] ∧
    sample 100000000000000000=some [48,46,49] ∧
    sample (-1000000000000000000)=some [45,49] ∧
    sample (-1)=some (45::48::46::(List.replicate 17 48++[49])) := by native_decide

end Inv45.MainFormat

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
  for name in #[``Inv45.MainFormat.execution, ``Inv45.MainFormat.call, ``Inv45.MainFormat.boundaries,
      ``Inv45.MainTrimFrames.generated_run, ``Inv45.MainFormat.trimMatches] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected INV-45 formatter axiom {dep}"

#print axioms Inv45.MainFormat.execution
#print axioms Inv45.MainFormat.call
#print axioms Inv45.MainFormat.boundaries
