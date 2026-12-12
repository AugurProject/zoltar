import Qst01CategoricalNameSelectors
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Qst01
private def categoricalContext : Context := {Inv45.model.core.context with sender:=2,self:=4,value:=0,blockEnv:={Inv45.model.core.context.blockEnv with timestamp:=1}}
private def categoricalQuestion : Value := .tuple [.bytes [],.bytes [],.word 0,.word 0,.word 0,.int 0,.int 0,.bytes []]
private def categoricalSnapshot (answer : Nat) : Option (List Nat × Nat × Nat × Nat) := do
  let create ← Inv45.model.callTargetWithContextTree 50000 (.name "createQuestion") categoricalContext State.empty
    [categoricalQuestion,.dynamicArray [.bytes [89,101,115],.bytes [78,111]]]
  let .ok (.returned before [.word q]) := SolI.runWith [] create | none
  let named ← Inv45.model.callTargetWithContextTree 50000 (.selector 2895153088) categoricalContext before [.word q,.word answer]
  let .ok (.returned post [.bytes label]) := SolI.runWith [] named | none
  let classified ← Inv45.model.callTargetWithContextTree 50000 (.selector 0x29d637e6) categoricalContext before [.word q,.word answer]
  let .ok (.returned _ [.word flag]) := SolI.runWith [] classified | none
  return (label,flag,post.loadSlot (Inv45.Public.labelsSlot q),post.loadSlot 3)
set_option maxHeartbeats 3000000 in
theorem categoricalNameBoundaries :
    categoricalSnapshot 0=some (Inv45.GetterEarly.invalidBytes,0,2,1) ∧
    categoricalSnapshot 1=some ([89,101,115],0,2,1) ∧
    categoricalSnapshot 2=some ([78,111],0,2,1) ∧
    categoricalSnapshot 3=some (Inv45.GetterEarly.malformedBytes,1,2,1) ∧
    categoricalSnapshot (2^256-1)=some (Inv45.GetterEarly.malformedBytes,1,2,1) := by
  refine ⟨?_,?_,?_,?_,?_⟩ <;> native_decide
end Qst01
