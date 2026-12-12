import Inv39Frame
open SolidCore.Solidity SolidCore.Solidity.Source EvmCompiler.Simulation
namespace Rep039.Rollback

def unchangedOnRevert (s : State) : CallResult → Prop
  | .reverted post _ => post=s
  | _ => True

theorem body (f : FunctionDef) (s : State) (result : Result) : unchangedOnRevert s (f.callBodyResult s result) := by
  cases result with
  | normal r =>
    dsimp only [FunctionDef.callBodyResult]
    cases f.collectReturns r <;> simp [unchangedOnRevert]
  | returned r values =>
    dsimp only [FunctionDef.callBodyResult]
    split
    · cases f.collectReturns r <;> simp [unchangedOnRevert]
    · cases f.coerceReturnValues r values <;> simp [unchangedOnRevert]
  | constructorReturned _ _ => trivial
  | rawReturned _ _ => trivial
  | selfdestructed _ => trivial
  | reverted _ _ => rfl
  | broke _ => rfl
  | continued _ => rfl

theorem mapped {α β : Type} (tree : SolI α) (f : α → β) (P : β → Prop) (holds : ∀ a,P (f a)) :
    Inv39.Frame.Ensures (Functor.map f tree) P := by
  induction tree with
  | done result =>
    cases result with
    | ok a => exact .done (holds a)
    | error _ => exact .done trivial
  | request _ _ ih => exact .request ih

/-- Reverted complete checked-contract calls restore the full initial state, for any context and target. -/
theorem call (m : TypeCheck.CheckedContract) (fuel : Nat) (target : CallTarget) (c : Context)
    (s post : State) (args : List Source.Value) (err : RevertData)
    (actual : TypeCheck.CheckedContract.callTargetWithContext? fuel m target c s args=some (.reverted post err)) : post=s := by
  unfold TypeCheck.CheckedContract.callTargetWithContext? at actual
  cases found : m.core.resolveCallFunction? target args with
  | none => simp [found] at actual
  | some f =>
    simp only [found] at actual
    unfold FunctionDef.call? FunctionDef.call at actual
    cases entry : f.evalBodyEntry fuel m.core.table c s args with
    | none => simp [entry] at actual
    | some tree =>
      simp only [entry,Option.map_some,Option.bind_some] at actual
      cases run : SolI.runWith [] (Functor.map (f.callBodyResult s) tree) with
      | error _ => simp [run] at actual
      | ok outcome =>
        simp only [run,Option.some.injEq] at actual
        subst outcome
        exact Inv39.Frame.selected (mapped tree (f.callBodyResult s) (unchangedOnRevert s) (body f s)) [] _ run
end Rep039.Rollback
