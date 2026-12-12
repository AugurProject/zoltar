import Inv08MainIntegralCall
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainIntegral
open MainExpiry

/-- Observe the actual generated helper, including checked-arithmetic failures. -/
private def sample (base latest timestamp id : Nat) (records : List (Nat × Nat × Nat)) : Option (Except Nat Nat) := do
  let initial := State.empty.storeSlot (memberSlot base 0) (latest*2^48)
  let state := records.foldl (fun state item =>
    (state.storeSlot (memberSlot (recordSlot base item.1) 1) item.2.1).storeSlot
      (memberSlot (recordSlot base item.1) 2) item.2.2) initial
  let runtime : Runtime := {state:=state,locals:=[[ ("scheduleArg",scheduleRef base),
    ("timeArg",.word timestamp),("idArg",.word id),("out",.word 0) ]]}
  let execution := Stmt.eval 5000 model.core.table model.core.context runtime
    (.internalCall ["out"] key [.var "scheduleArg",.var "timeArg",.var "idArg"])
  match SolI.runWith [] execution with
  | .ok (.normal after) =>
    let some (.word result) := after.lookupLocal? "out" | none
    return .ok result
  | .ok (.reverted _ (.panic code)) => return .error code
  | _ => none

theorem boundaries :
    sample 1 0 0 0 []=some (.ok 0) ∧
    sample 1 2 5 1 [(1,1,7),(2,3,13)]=some (.ok 17) ∧
    sample 1 2 10 2 [(1,1,7),(2,3,13)]=some (.ok 13) ∧
    sample 5 2 5 1 [(1,1,7),(2,3,13)]=some (.ok 17) ∧
    sample 1 1 (2^48-1) 0 [(1,2^176-1,0)]=some (.ok ((2^176-1)*(2^48-1))) ∧
    sample 1 2 5 1 [(1,4,7),(2,3,13)]=some (.error 17) ∧
    sample 1 1 2 0 [(1,R-1,0)]=some (.error 17) := by native_decide

end Inv08.MainIntegral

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
  for name in #[``Inv08.MainIntegral.call, ``Inv08.MainIntegral.execute,
      ``Inv08.MainIntegral.boundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current INV-08 integral axiom {dep}"

#print axioms Inv08.MainIntegral.call
#print axioms Inv08.MainIntegral.boundaries
