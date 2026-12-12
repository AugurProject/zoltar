import Inv45MainScalarCall
import Inv45MainFormatterProved

open SolidCore.Solidity.Source
namespace Inv45.MainScalar

/-- Run the actual generated scalar helper, including opaque unit bytes. -/
private def sample (k n : Nat) (lo hi : Int) (unit : List Nat) : Option (List Nat) := do
  let empty : Runtime := { state:=State.empty,locals:=[] }
  let initial := Bytes.allocate empty unit
  let execution := Stmt.eval 50000 model.core.table model.core.context
    (entry initial k empty.nextMemory n lo hi (.bytes [])) fn.body
  let .ok (.returned after [out]) := SolI.runWith [] execution | none
  let .ok (.bytes bytes) := after.derefMemoryValue out | none
  return bytes

theorem boundaries :
    sample 0 1 (-1000000000000000000) 1000000000000000000 []=some [45,49] ∧
    sample 1 1 (-1000000000000000000) 1000000000000000000 []=some [49] ∧
    sample 1 100 0 1 []=some [48,32,40,116,105,99,107,32,49,32,111,102,32,49,48,48,41] ∧
    sample 2 100 0 1 []=some [48,32,40,116,105,99,107,32,50,32,111,102,32,49,48,48,41] ∧
    sample 1 100 0 1 [255,0,32]=some ([48,32,255,0,32]++[32,40,116,105,99,107,32,49,32,111,102,32,49,48,48,41]) := by
  native_decide

end Inv45.MainScalar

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
  for name in #[``Inv45.MainScalar.execution, ``Inv45.MainScalar.call, ``Inv45.MainScalar.boundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected INV-45 scalar helper axiom {dep}"

#print axioms Inv45.MainScalar.execution
#print axioms Inv45.MainScalar.call
#print axioms Inv45.MainScalar.boundaries
