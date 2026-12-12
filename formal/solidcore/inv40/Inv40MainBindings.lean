import Inv40MainPatterns
import Inv40MainModels

set_option autoImplicit false

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes

namespace Inv40.Main
open Patterns

abbrev halfKey := "__internal_nonDecisionThresholdAttoRep(uint256)#[SolidCore.Solidity.Ty.uint 256]"

private def selection := model.core.findFunctionByName? "getForkThresholdAttoRep"

private def publicOK : Bool :=
  match selection with
  | none => false
  | some fn => decide (Inv32Internal.decode fn.params = some ["universeId"] ∧
      Inv32Internal.decode fn.returns = some ["_ret0"]) && getterPattern.test fn.body

private def bindingsOK : Bool :=
  Inv32Internal.linked? model.core.table helperKey ["theoreticalSupplyAttoRep"] ["_ret0"]
    (arithmeticPattern .forkThreshold) &&
  Inv32Internal.linked? utils.core.table halfKey ["forkThresholdAttoRep"] ["_ret0"]
    (arithmeticPattern .nonDecisionThreshold) && publicOK

private theorem bindings : bindingsOK = true := by native_decide

private theorem checks :
    (Inv32Internal.linked? model.core.table helperKey ["theoreticalSupplyAttoRep"] ["_ret0"]
      (arithmeticPattern .forkThreshold) = true ∧
     Inv32Internal.linked? utils.core.table halfKey ["forkThresholdAttoRep"] ["_ret0"]
      (arithmeticPattern .nonDecisionThreshold) = true) ∧ publicOK = true := by
  have all := bindings
  simp only [bindingsOK, Bool.and_eq_true] at all
  exact all

theorem helperLinked : HelperLinked model.core.table := by
  simpa only [HelperLinked, arithmeticValue] using
    (Inv32Internal.linkedOfCheck _ _ _ _ (arithmeticPattern .forkThreshold) checks.1.1)

def HalfLinked (t : FunctionTable) : Prop :=
  ∃ fn, t.lookup? halfKey = some fn ∧
    fn.params = Inv32Internal.wordBindings ["forkThresholdAttoRep"] ∧
    fn.returns = Inv32Internal.wordBindings ["_ret0"] ∧ fn.body = arithmeticBody .nonDecisionThreshold

theorem halfLinked : HalfLinked utils.core.table := by
  simpa only [HalfLinked, arithmeticValue] using
    (Inv32Internal.linkedOfCheck _ _ _ _ (arithmeticPattern .nonDecisionThreshold) checks.1.2)

theorem publicSignature : ∃ fn,
    model.core.findFunctionByName? "getForkThresholdAttoRep" = some fn ∧
    fn.params = Inv32Internal.wordBindings ["universeId"] ∧
    fn.returns = Inv32Internal.wordBindings ["_ret0"] ∧ fn.body = getterBody := by
  have ok := checks.2
  cases found : selection with
  | none => simp [publicOK, found] at ok
  | some fn =>
    simp only [publicOK, found, Bool.and_eq_true, decide_eq_true_eq] at ok
    exact ⟨fn, found, Inv32Internal.wordBindingsOf _ _ ok.1.1,
      Inv32Internal.wordBindingsOf _ _ ok.1.2, (getterPattern.sound _ ok.2).trans getterValue⟩

end Inv40.Main
