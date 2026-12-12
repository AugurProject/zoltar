import Qst01MalformedSelectors
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Qst01
private def classifierContext : Context := {Inv45.model.core.context with sender:=2,self:=4,value:=0}
private def classifierSnapshot (ticks answer : Nat) : Option (Nat × Nat × Nat) := do
  let slot := Inv45.Public.questionMemberSlot 7 2
  let before := (State.empty.storeSlot slot (ticks <<< 96)).storeSlot 999 123
  let tree ← Inv45.model.callTargetWithContextTree 50000 (.selector 0x29d637e6) classifierContext before [.word 7,.word answer]
  let .ok (.returned post [.word value]) := SolI.runWith [] tree | none
  return (value,post.loadSlot 999,wordBitRange 96 120 (post.loadSlot slot))
set_option maxHeartbeats 3000000 in
theorem scalarClassifierBoundaries :
    classifierSnapshot 0 (2^255)=some (1,123,0) ∧
    classifierSnapshot 3 (2^255+2*2^120+1)=some (0,123,3) ∧
    classifierSnapshot 3 (2^255+2^120+1)=some (1,123,3) ∧
    classifierSnapshot (2^120-1) (2^255+2^120-1)=some (0,123,2^120-1) ∧
    classifierSnapshot 3 0=some (0,123,3) ∧
    classifierSnapshot 3 1=some (1,123,3) ∧
    classifierSnapshot 3 (2^240)=some (1,123,3) := by native_decide
end Qst01
