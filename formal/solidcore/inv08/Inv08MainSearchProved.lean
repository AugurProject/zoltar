import Inv08MainSearchCall

open SolidCore.Solidity.Source
namespace Inv08.MainExpiry

/-- Execute the actual current helper through its storage-reference ABI. -/
private def sample (base latest settled timestamp : Nat) (records : List (Nat × Nat)) : Option Nat := do
  let initial := State.empty.storeSlot (memberSlot base 0) (latest*2^48+settled*2^96)
  let state := records.foldl (fun state item => state.storeSlot (memberSlot (recordSlot base item.1) 0) item.2) initial
  let runtime : Runtime := { state:=state,locals:=[[ ("scheduleArg",scheduleRef base),("timeArg",.word timestamp),("out",.word 0) ]] }
  let execution := Stmt.eval 5000 model.core.table model.core.context runtime
    (.internalCall ["out"] key [.var "scheduleArg",.var "timeArg"])
  let .ok (.normal after) := SolI.runWith [] execution | none
  let some (.word selected) := after.lookupLocal? "out" | none
  return selected

theorem boundaries :
    sample 1 0 0 0 []=some 0 ∧
    sample 1 3 0 5 [(1,10),(2,20),(3,30)]=some 0 ∧
    sample 1 3 0 10 [(1,10),(2,20),(3,30)]=some 1 ∧
    sample 1 3 0 20 [(1,10),(2,20),(3,30)]=some 2 ∧
    sample 1 3 0 29 [(1,10),(2,20),(3,30)]=some 2 ∧
    sample 1 3 0 30 [(1,10),(2,20),(3,30)]=some 3 ∧
    sample 1 3 1 12 [(1,10),(2,20),(3,30)]=some 1 ∧
    sample 5 3 0 20 [(1,10),(2,20),(3,30)]=some 2 := by native_decide

end Inv08.MainExpiry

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
  for name in #[``Inv08.MainExpiry.correct, ``Inv08.MainExpiry.midpointEvaluates,
      ``Inv08.MainExpiry.schedulesRegistered, ``Inv08.MainExpiry.scheduleSpan, ``Inv08.MainExpiry.boundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current INV-08 search axiom {dep}"

#print axioms Inv08.MainExpiry.correct
#print axioms Inv08.MainExpiry.boundaries
