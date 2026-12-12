import Qst01GetterEarlySelectors
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Qst01
private def earlyContext (limited : Bool) : Context := {Inv45.model.core.context with sender:=2,self:=4,value:=0,memoryAllocationLimit? :=if limited then some 0 else none}
private def earlySnapshot (limited : Bool) (ticks answer : Nat) : Option (List Nat × Nat × Nat × Nat) := do
  let slot := Inv45.Public.questionMemberSlot 7 2
  let before := (State.empty.storeSlot slot (ticks <<< 96)).storeSlot 999 123
  let named ← Inv45.model.callTargetWithContextTree 50000 (.selector 2895153088) (earlyContext limited) before [.word 7,.word answer]
  let .ok (.returned post [.bytes bytes]) := SolI.runWith [] named | none
  let classified ← Inv45.model.callTargetWithContextTree 50000 (.selector 0x29d637e6) (earlyContext limited) before [.word 7,.word answer]
  let .ok (.returned _ [.word flag]) := SolI.runWith [] classified | none
  return (bytes,flag,post.loadSlot 999,wordBitRange 96 120 (post.loadSlot slot))
set_option maxHeartbeats 3000000 in
theorem earlyNameBoundaries :
    earlySnapshot false 0 0=some (Inv45.GetterEarly.invalidBytes,0,123,0) ∧
    earlySnapshot false 0 1=some (Inv45.GetterEarly.malformedBytes,1,123,0) ∧
    earlySnapshot false 0 (2^255)=some (Inv45.GetterEarly.malformedBytes,1,123,0) ∧
    earlySnapshot false 0 (2^256-1)=some (Inv45.GetterEarly.malformedBytes,1,123,0) ∧
    earlySnapshot false 3 0=some (Inv45.GetterEarly.invalidBytes,0,123,3) ∧
    earlySnapshot false 3 1=some (Inv45.GetterEarly.malformedBytes,1,123,3) ∧
    earlySnapshot false 3 (2^255+2^120+1)=some (Inv45.GetterEarly.malformedBytes,1,123,3) ∧
    earlySnapshot true 0 1=some (Inv45.GetterEarly.malformedBytes,1,123,0) := by
  refine ⟨?_,?_,?_,?_,?_,?_,?_,?_⟩ <;> native_decide
end Qst01
