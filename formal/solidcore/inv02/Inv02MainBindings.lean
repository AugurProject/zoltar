import Inv02MainPatterns
import Inv02MainModel
import Inv02MainRun
import Inv02Call

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes

namespace Inv02.Main
open Patterns

private def selection := model.core.findFunctionByName? "maximumHealthyPrice"

private def publicOK : Bool :=
  match selection with
  | none => false
  | some fn => decide (Inv32Internal.decode fn.params = some ["rep", "commitment", "multiplier"] ∧
      Inv32Internal.decode fn.returns = some ["_ret0"]) && harnessPattern.test fn.body &&
      fn.acceptsValue (Call.ctx model).value

private def bindingsOK : Bool :=
  Inv32Internal.linked? model.core.table Inv32Bodies.Mul512.key ["a", "b"] ["high", "low"] Inv32Bodies.Mul512.shape &&
  Inv32Internal.linked? model.core.table Inv32Bodies.Floor.key ["x", "y", "denominator"] ["result"] Inv32Bodies.Floor.shape &&
  Inv32Internal.linked? model.core.table backedKey ["rep", "multiplier", "divisor"] ["_ret0"] backedPattern &&
  Inv32Internal.linked? model.core.table inverseKey ["rep", "commitment", "multiplier"] ["_ret0"] inversePattern && publicOK

private theorem bindings : bindingsOK = true := by native_decide

private theorem checks :
    (((Inv32Internal.linked? model.core.table Inv32Bodies.Mul512.key ["a", "b"] ["high", "low"] Inv32Bodies.Mul512.shape = true ∧
       Inv32Internal.linked? model.core.table Inv32Bodies.Floor.key ["x", "y", "denominator"] ["result"] Inv32Bodies.Floor.shape = true) ∧
      Inv32Internal.linked? model.core.table backedKey ["rep", "multiplier", "divisor"] ["_ret0"] backedPattern = true) ∧
     Inv32Internal.linked? model.core.table inverseKey ["rep", "commitment", "multiplier"] ["_ret0"] inversePattern = true) ∧
    publicOK = true := by
  have all := bindings
  simp only [bindingsOK, Bool.and_eq_true] at all
  exact all

theorem productLinked : Inv32Internal.ProductLinked model.core.table :=
  Inv32Internal.linkedOfCheck _ _ _ _ Inv32Bodies.Mul512.shape checks.1.1.1.1

theorem floorLinked : Inv32FloorCall.FloorLinked model.core.table :=
  Inv32Internal.linkedOfCheck _ _ _ _ Inv32Bodies.Floor.shape checks.1.1.1.2

theorem backedLinked : BackedLinked model.core.table := by
  simpa only [BackedLinked, backedValue] using
    (Inv32Internal.linkedOfCheck _ _ _ _ backedPattern checks.1.1.2)

theorem inverseLinked : InverseLinked model.core.table := by
  simpa only [InverseLinked, inverseValue] using
    (Inv32Internal.linkedOfCheck _ _ _ _ inversePattern checks.1.2)

private theorem publicSignature : ∃ fn,
    model.core.findFunctionByName? "maximumHealthyPrice" = some fn ∧
    fn.params = Inv32Internal.wordBindings ["rep", "commitment", "multiplier"] ∧
    fn.returns = Inv32Internal.wordBindings ["_ret0"] ∧ fn.body = harnessBody ∧
    fn.acceptsValue (Call.ctx model).value = true := by
  have ok := checks.2
  cases found : selection with
  | none => simp [publicOK, found] at ok
  | some fn =>
    simp only [publicOK, found, Bool.and_eq_true, decide_eq_true_eq] at ok
    exact ⟨fn, found, Inv32Internal.wordBindingsOf _ _ ok.1.1.1,
      Inv32Internal.wordBindingsOf _ _ ok.1.1.2,
      (harnessPattern.sound _ ok.1.2).trans harnessValue, ok.2⟩

/-- The current generated harness executes the actual two-helper chain, returning
    the two-floor inverse for every representable successful input. -/
theorem publicPrice (s : State) (rep k m : Nat) (hr : rep < Inv32Division.R)
    (hk : k < Inv32Division.R) (hm : m < Inv32Division.R) (kp : 0 < k) (mp : 0 < m)
    (baseFits : rep * 10000 / m < Inv32Division.R) (priceFits : price rep k m < Inv32Division.R) :
    Call.maximumHealthyPrice model s rep k m = some (price rep k m) := by
  obtain ⟨fn, found, params, returns, body, accepts⟩ := publicSignature
  have frameOk : fn.initialFrame? [.word rep, .word k, .word m] =
      some [("rep", .word rep), ("commitment", .word k), ("multiplier", .word m), ("_ret0", .word 0)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [params, returns]
    simp [Inv32Internal.wordBindings, BindingDecl.bindArgs?, BindingDecl.bindArg?,
      BindingDecl.defaultBinding, Ty.coerceValue?, Ty.defaultValue]
  have ev := harness_run 49973 model.core.table productLinked floorLinked backedLinked inverseLinked
    (Call.ctx model) (CheckedWordCall.initial (Call.ctx model) s) rep k m hr hk hm kp mp baseFits priceFits
  rw [← body] at ev
  exact CheckedWordCall.returnsWord model fn _ s _ _ _ found frameOk returns accepts ev

end Inv02.Main
