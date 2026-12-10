import Inv08MainReleaseCorrect
import Inv08MainPreviewProved
import Inv08MainCloneAuthorityProved
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainRelease
open MainExpiry MainPreview

private structure Snapshot where
  amount : Nat
  cursor : Nat
  outstanding : Nat
  settled : Nat
  latest : Nat
  duration : Nat
  through : Nat
  padding : Nat
  deriving DecidableEq
private inductive Observation where
  | success : Snapshot → Observation
  | panic : Nat → Observation
  | reason : String → Observation
  deriving DecidableEq

/-- Observe the actual generated release helper, including every accounting field. -/
private def sampleWithPadding (padding base duration through latest settled cursor outstanding timestamp : Nat)
    (records : List (Nat × Nat × Nat × Nat)) : Option Observation := do
  let initial := (((State.empty.storeSlot 0 through).storeSlot (memberSlot base 0)
    (duration+latest*2^48+settled*2^96+padding*2^144)).storeSlot (memberSlot base 2) cursor).storeSlot
      (memberSlot base 1) outstanding
  let state := records.foldl (fun state item =>
    ((state.storeSlot (memberSlot (recordSlot base item.1) 0) item.2.1).storeSlot
      (memberSlot (recordSlot base item.1) 1) item.2.2.1).storeSlot
      (memberSlot (recordSlot base item.1) 2) item.2.2.2) initial
  let runtime : Runtime := {state:=state,locals:=[[ ("scheduleArg",scheduleRef base),
    ("timeArg",.word timestamp),("out",.word 0) ]]}
  let execution := Stmt.eval 5000 model.core.table model.core.context runtime
    (.internalCall ["out"] key [.var "scheduleArg",.var "timeArg"])
  match SolI.runWith [] execution with
  | .ok (.normal after) =>
    let some (.word amount) := after.lookupLocal? "out" | none
    return .success ⟨amount,cursorAt after.state base,outstandingAt after.state base,settledAt after.state base,
      latestAt after.state base,durationAt after.state base,throughAt after.state,
      after.state.loadSlot (memberSlot base 0)/2^144⟩
  | .ok (.reverted _ (.panic code)) => return .panic code
  | .ok (.reverted _ (.error message)) => return .reason message
  | _ => none
private def sample := sampleWithPadding 0

theorem boundaries :
    sample 1 10 0 0 0 0 0 0 []=some (.success ⟨0,0,0,0,0,10,0,0⟩) ∧
    sample 1 10 0 1 0 0 10 5 [(1,10,10,100)]=some (.success ⟨5,50,5,0,1,10,0,0⟩) ∧
    sample 1 10 0 1 0 0 10 10 [(1,10,10,100)]=some (.success ⟨10,100,0,1,1,10,0,0⟩) ∧
    sample 1 3 0 1 0 0 10 1 [(1,3,10,30)]=some (.success ⟨3,9,7,0,1,3,0,0⟩) ∧
    sample 1 3 1 1 0 9 7 2 [(1,3,10,30)]=some (.success ⟨3,18,4,0,1,3,1,0⟩) ∧
    sample 1 10 10 2 1 200 10 15 [(1,10,10,100),(2,20,20,300)]=some (.success ⟨5,250,5,1,2,10,10,0⟩) ∧
    sample 1 10 10 2 1 200 10 20 [(1,10,10,100),(2,20,20,300)]=some (.success ⟨10,300,0,2,2,10,10,0⟩) ∧
    sample 5 10 0 1 0 0 10 5 [(1,10,10,100)]=some (.success ⟨5,50,5,0,1,10,0,0⟩) ∧
    sampleWithPadding 7 1 10 0 1 0 0 10 10 [(1,10,10,100)]=some (.success ⟨10,100,0,1,1,10,0,7⟩) ∧
    sample 1 10 6 1 0 0 10 5 [(1,10,10,100)]=some (.reason "Fee time moved backwards") ∧
    sample 1 0 0 0 0 0 0 0 []=some (.panic 18) ∧
    sample 1 10 0 1 0 0 4 5 [(1,10,10,100)]=some (.panic 17) ∧
    sample 1 10 0 1 0 0 (R-1) 2 [(1,10,R-1,0)]=some (.panic 17) := by native_decide

end Inv08.MainRelease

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
  for name in #[``Inv08.MainRelease.correct, ``Inv08.MainRelease.call, ``Inv08.MainRelease.execute,
      ``Inv08.MainRelease.accounting, ``Inv08.MainRelease.settledHeader, ``Inv08.MainRelease.boundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current INV-08 release axiom {dep}"

#print axioms Inv08.MainRelease.correct
#print axioms Inv08.MainRelease.boundaries
