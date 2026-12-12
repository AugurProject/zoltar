import Qst01ClassifierDecoded
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Qst01
private def completeContext : Context := {Inv45.model.core.context with sender:=2,self:=4,value:=0}
private def completeSnapshot (labels answer : Nat) : Option (Nat × Nat × Nat) := do
  let slot := Inv45.Public.labelsSlot 7
  let before := (State.empty.storeSlot slot labels).storeSlot 999 123
  let tree ← Inv45.model.callTargetWithContextTree 50000 (.selector 0x29d637e6) completeContext before [.word 7,.word answer]
  let .ok (.returned post [.word value]) := SolI.runWith [] tree | none
  return (value,post.loadSlot slot,post.loadSlot 999)
set_option maxHeartbeats 3000000 in
theorem completeClassifierBoundaries :
    completeSnapshot 2 0=some (0,2,123) ∧
    completeSnapshot 2 1=some (0,2,123) ∧
    completeSnapshot 2 2=some (0,2,123) ∧
    completeSnapshot 2 3=some (1,2,123) ∧
    completeSnapshot 2 (2^256-1)=some (1,2,123) ∧
    completeSnapshot (2^256-1) (2^256-1)=some (0,2^256-1,123) ∧
    completeSnapshot 0 0=some (0,0,123) ∧
    completeSnapshot 0 1=some (1,0,123) := by native_decide
end Qst01
