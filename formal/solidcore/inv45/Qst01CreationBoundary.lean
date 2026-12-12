import Inv45Model
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Qst01
private def question : Value := .tuple [.bytes [],.bytes [],.word 0,.word 0,.word 1,.int 0,.int 1,.bytes []]
private def context (timestamp : Nat) := {Inv45.model.core.context with
  sender:=2,self:=4,blockEnv:={Inv45.model.core.context.blockEnv with timestamp}}
private def created (timestamp : Nat) (s : State) :=
  Inv45.model.callTargetWithContextTree 50000 (.name "createQuestion") (context timestamp) s [question,.dynamicArray []]
private def result (call : Option (SolI CallResult)) : Option CallResult := do
  let tree ← call
  match SolI.runWith [] tree with
  | .ok r => some r
  | .error _ => none
private def count (timestamp : Nat) (s : State) : Option Nat := do
  let .returned _ [.word size] ← result (Inv45.model.callTargetWithContextTree 50000 (.name "getQuestionCount") (context timestamp) s []) | none
  return size
private def repeated (timestamp : Nat) : Option (String × Nat × Nat × Bool) := do
  let .returned first [.word q] ← result (created timestamp State.empty) | none
  match ← result (created timestamp first) with
  | .returned post [.word again] =>
    return ("returned",← count timestamp post,post.loadSlot (mappingStorageSlot 0 q),q==again)
  | .reverted post (.error reason) => return (reason,← count timestamp post,post.loadSlot (mappingStorageSlot 0 q),true)
  | _ => none
-- At the source-interpreter zero-clock boundary, duplicate creation appends
-- the same ID twice; the positive-clock control retains the original guard.
set_option maxHeartbeats 3000000 in
theorem creationClockBoundaries :
    repeated 0=some ("returned",2,0,true) ∧
    repeated 1=some ("Question already exists and cannot be created twice",1,1,true) := by native_decide
end Qst01

private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false
open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for dep in ← collectAxioms ``Qst01.creationClockBoundaries do
    unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
      throwError "Unexpected current question-creation boundary axiom {dep}"
#print axioms Qst01.creationClockBoundaries
