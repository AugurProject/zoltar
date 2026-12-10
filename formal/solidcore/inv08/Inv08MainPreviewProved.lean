import Inv08MainPreviewCall
import Inv08MainSearchProved
import Inv08MainIntegralProved
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPreview
open MainExpiry

private inductive Observation where
  | quote : Nat → Nat → Observation
  | panic : Nat → Observation
  | reason : String → Observation
  deriving DecidableEq

/-- Observe the actual generated preview through its storage-reference ABI. -/
private def sample (base duration through latest settled cursor timestamp : Nat)
    (records : List (Nat × Nat × Nat × Nat)) : Option Observation := do
  let initial := ((State.empty.storeSlot 0 through).storeSlot (memberSlot base 0)
    (duration+latest*2^48+settled*2^96)).storeSlot (memberSlot base 2) cursor
  let state := records.foldl (fun state item =>
    ((state.storeSlot (memberSlot (recordSlot base item.1) 0) item.2.1).storeSlot
      (memberSlot (recordSlot base item.1) 1) item.2.2.1).storeSlot
      (memberSlot (recordSlot base item.1) 2) item.2.2.2) initial
  let runtime : Runtime := {state:=state,locals:=[[ ("scheduleArg",scheduleRef base),
    ("timeArg",.word timestamp),("out",.word 0),("selected",.word 0) ]]}
  let execution := Stmt.eval 5000 model.core.table model.core.context runtime
    (.internalCall ["out","selected"] key [.var "scheduleArg",.var "timeArg"])
  match SolI.runWith [] execution with
  | .ok (.normal after) =>
    let some (.word amount) := after.lookupLocal? "out" | none
    let some (.word selected) := after.lookupLocal? "selected" | none
    return .quote amount selected
  | .ok (.reverted _ (.panic code)) => return .panic code
  | .ok (.reverted _ (.error message)) => return .reason message
  | _ => none

theorem boundaries :
    sample 1 10 0 0 0 0 0 []=some (.quote 0 0) ∧
    sample 1 10 0 1 0 0 5 [(1,10,10,100)]=some (.quote 5 0) ∧
    sample 1 10 0 1 0 0 10 [(1,10,10,100)]=some (.quote 10 1) ∧
    sample 1 10 4 1 0 40 9 [(1,10,10,100)]=some (.quote 5 0) ∧
    sample 1 3 0 1 0 0 1 [(1,3,10,30)]=some (.quote 3 0) ∧
    sample 1 10 10 2 1 100 15 [(1,10,10,100),(2,20,20,300)]=some (.quote 15 1) ∧
    sample 5 10 0 1 0 0 5 [(1,10,10,100)]=some (.quote 5 0) ∧
    sample 1 10 6 1 0 0 5 [(1,10,10,100)]=some (.reason "Fee time moved backwards") ∧
    sample 1 0 0 0 0 0 0 []=some (.panic 18) ∧
    sample 1 10 0 1 0 51 5 [(1,10,10,100)]=some (.panic 17) ∧
    sample 1 10 0 1 0 0 2 [(1,10,R-1,0)]=some (.panic 17) := by native_decide

end Inv08.MainPreview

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
  for name in #[``Inv08.MainPreview.call, ``Inv08.MainPreview.execute,
      ``Inv08.MainPreview.boundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current INV-08 preview axiom {dep}"

#print axioms Inv08.MainPreview.call
#print axioms Inv08.MainPreview.boundaries
