import Uni02Shape
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Uni02
abbrev selector := 36460815
private def metadataCheck (f : FunctionDef) : Bool :=
  f.name=="forkUniverse" && f.selector?==some selector && !f.payable &&
  match f.params,f.paramAbiCleanups,f.returns with
  | [⟨"universeId",.uint256,false⟩,⟨"questionId",.uint256,false⟩,⟨"maximumThresholdAttoRep",.uint256,false⟩],
      [.uint 248,.uint 256,.uint 256],[] => true
  | _,_,_ => false
theorem metadata : fn.name="forkUniverse" ∧ fn.selector?=some selector ∧ fn.payable=false ∧
    fn.params=[⟨"universeId",.uint256,false⟩,⟨"questionId",.uint256,false⟩,⟨"maximumThresholdAttoRep",.uint256,false⟩] ∧
    fn.paramAbiCleanups=[.uint 248,.uint 256,.uint 256] ∧ fn.returns=[] := by
  have h : metadataCheck fn=true := by native_decide
  unfold metadataCheck at h
  simp only [Bool.and_eq_true,beq_iff_eq,Bool.not_eq_true'] at h
  rcases h with ⟨⟨⟨hn,hs⟩,hp⟩,h⟩
  refine ⟨hn,hs,hp,?_⟩
  generalize fn.params=ps at *
  generalize fn.paramAbiCleanups=cs at *
  generalize fn.returns=rs at *
  split at h <;> simp_all
private def fixtureState := State.empty.storeSlot 999 123
private def observe (tree : Option (SolI CallResult)) : Option (String × Nat) := do
  let some tree := tree | none
  match SolI.runWith [] tree with
  | .ok (.reverted state (.error reason)) => return (reason,state.loadSlot 999)
  | _ => none
private def sampleState (state : State) (parent question timestamp : Nat) :=
  let c := {Uni04.model.core.context with sender := 9, value := 0, blockEnv := {Uni04.model.core.context.blockEnv with timestamp := timestamp}}
  observe (Uni04.model.callTargetWithContextTree 5000 (.selector selector) c state
    [.word parent,.word question,.word (2^256-1)])
private def sample := sampleState fixtureState
private def forked (parent : Nat) := fixtureState.storeSlot (mappingStorageSlot 0 parent) 77
/-- The current selector rejects an unregistered universe before any question-contract interaction.
    This preserves the registration counterexample rather than deleting its source guard. -/
theorem unknownUniverse : sample 123456 17 123456=some ("Unknown universe",123) ∧
    sample 999999 22 123456=some ("Unknown universe",123) := by native_decide
/-- A nonzero stored fork time rejects before the registration or question reads. -/
theorem alreadyForked :
    sampleState (forked 0) 0 17 123456=some ("Universe already forked",123) ∧
    sampleState (forked 123456) 123456 22 123456=some ("Universe already forked",123) := by native_decide
end Uni02
#print axioms Uni02.unknownUniverse
