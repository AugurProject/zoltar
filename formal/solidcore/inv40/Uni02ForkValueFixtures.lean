import Uni02ForkSelector
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni02
private inductive ForkValueObservation where
  | empty : Nat → Nat → ForkValueObservation
  | error : String → Nat → Nat → ForkValueObservation
  deriving DecidableEq
private def valueBoundary (value : Nat) : Option ForkValueObservation := do
  let state := (State.empty.storeSlot 999 123).storeSlot (universeSlot 123456) 77
  let context : Context := {Uni04.model.core.context with sender:=9,self:=4,value:=value,blockEnv:={Uni04.model.core.context.blockEnv with timestamp:=100}}
  let some tree := Uni04.model.callTargetWithContextTree 5000 (.selector selector) context state
    [.word 123456,.word 22,.word (R-1)] | none
  match SolI.runWith [] tree with
  | .ok (.reverted post .empty) => some (.empty (post.loadSlot 999) (post.loadSlot (universeSlot 123456)))
  | .ok (.reverted post (.error reason)) => some (.error reason (post.loadSlot 999) (post.loadSlot (universeSlot 123456)))
  | _ => none
/-- The nonpayable branch takes precedence, while zero value reaches the stored fork guard. -/
theorem forkValueBoundaries :
    valueBoundary 1=some (.empty 123 77) ∧
    valueBoundary 0=some (.error "Universe already forked" 123 77) := by native_decide
end Uni02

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
  for name in #[``Uni02.forkSelectorFound,``Uni02.publicForkSelectorDenied,
      ``Uni02.publicForkSelectorDeniedAnyValue,``Uni02.forkValueBoundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current fork-selector/value axiom {dep}"
#print axioms Uni02.publicForkSelectorDenied
#print axioms Uni02.publicForkSelectorDeniedAnyValue
