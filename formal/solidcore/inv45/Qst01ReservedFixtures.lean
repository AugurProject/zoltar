import Qst01ReservedSelector
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Qst01
private def reservedContext : Context := {Inv45.model.core.context with sender:=2,self:=4,value:=0}
private def reservedState : State := State.empty.storeSlot 999 123
private def reservedResult (name : String) (answer : Nat) : Option (State × List Value) := do
  let tree ← Inv45.model.callTargetWithContextTree 50000 (.name name) reservedContext reservedState [.word 7,.word answer]
  let .ok (.returned post values) := SolI.runWith [] tree | none
  return (post,values)
private def reservedSnapshot (answer : Nat) : Option (List Nat × Nat × Nat × Nat) := do
  let (named,[.bytes labels]) ← reservedResult "getAnswerOptionName" answer | none
  let (classified,[.word flags]) ← reservedResult "isMalformedAnswerOption" answer | none
  return (labels,flags,named.loadSlot 999,classified.loadSlot 999)
set_option maxHeartbeats 3000000 in
theorem reservedPublicBoundaries :
    reservedSnapshot (2^240)=some (Inv45.ReservedGetter.malformedBytes,1,123,123) ∧
    reservedSnapshot (2^255+2^240)=some (Inv45.ReservedGetter.malformedBytes,1,123,123) ∧
    reservedSnapshot (2^254)=some (Inv45.ReservedGetter.malformedBytes,1,123,123) ∧
    reservedSnapshot (2^256-1)=some (Inv45.ReservedGetter.malformedBytes,1,123,123) := by native_decide
end Qst01
