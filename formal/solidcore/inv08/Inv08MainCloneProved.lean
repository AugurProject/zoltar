import Inv08MainCloneCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainClone

private inductive Observation where
  | word : Nat → Observation
  | reason : String → Observation
  | panic : Nat → Observation
  deriving DecidableEq
private def sample (code : List Nat) (index count : Nat) : Option Observation := do
  let context := {model.core.context with self:=2,accountCodes:=[(2,code)]}
  let runtime : Runtime := {state:=State.empty,locals:=[[("i",.word index),("c",.word count),("out",.word 0)]]}
  let tree := Stmt.eval 5000 model.core.table context runtime (.internalCall ["out"] wordKey [.var "i",.var "c"])
  match SolI.runWith [] tree with
  | .ok (.normal after) =>
    let some (.word word) := after.lookupLocal? "out" | none
    return .word word
  | .ok (.reverted _ (.error reason)) => return .reason reason
  | .ok (.reverted _ (.panic code)) => return .panic code
  | _ => none

/-- Actual current word-reader calls retain the complete ABI word and exact guard failures. -/
theorem boundaries :
    sample (List.replicate 77 0) 0 1=some (.word 0) ∧
    sample (List.replicate 76 0++[1]) 0 1=some (.word 1) ∧
    sample (List.replicate 45 0++List.replicate 32 255) 0 1=some (.word (R-1)) ∧
    sample (List.replicate 45 0++[128]++List.replicate 31 0) 0 1=some (.word (2^255)) ∧
    sample (List.replicate 65 0) 0 1=some (.reason "Module requires a clone") ∧
    sample (List.replicate 78 0) 0 1=some (.reason "Module requires a clone") ∧
    sample [] 0 1=some (.reason "Module requires a clone") ∧
    sample (List.replicate 77 0) 1 1=some (.reason "Module requires a clone") ∧
    sample (List.replicate 77 0) 0 0=some (.reason "Module requires a clone") ∧
    sample (List.replicate 77 0) 0 2=some (.reason "Module requires a clone") ∧
    sample (List.replicate 108 0++[9]) 1 2=some (.word 9) ∧
    sample (List.replicate 77 0) 0 (R-1)=some (.panic 17) := by native_decide

end Inv08.MainClone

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
  for name in #[``Inv08.MainClone.call,``Inv08.MainClone.decode,``Inv08.MainClone.boundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current INV-08 clone reader axiom {dep}"

#print axioms Inv08.MainClone.call
#print axioms Inv08.MainClone.boundaries
