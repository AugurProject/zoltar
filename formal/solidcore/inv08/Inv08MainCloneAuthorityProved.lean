import Inv08MainCloneAuthority
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainCloneAuthority
open MainClone

private inductive Observation where
  | accepted : Nat → Nat → Nat → Observation
  | ledger : Nat → Observation
  | reason : String → Observation
  deriving DecidableEq
private def sampleGuard (code : List Nat) (sender : Nat) : Option Observation := do
  let context := {model.core.context with self:=2,sender:=sender,accountCodes:=[(2,code)]}
  let runtime : Runtime := {state:=State.empty.storeSlot 0 7,locals:=[[("mark",.word 9)]]}
  let tree := Stmt.eval 5000 model.core.table context runtime callerGuard.value
  match SolI.runWith [] tree with
  | .ok (.normal after) =>
    let some (.word mark) := after.lookupLocal? "mark" | none
    return .accepted (after.state.loadSlot 0) mark after.nextMemory
  | .ok (.reverted _ (.error reason)) => return .reason reason
  | _ => none
private def sampleLedger (code : List Nat) : Option Observation := do
  let context := {model.core.context with self:=2,accountCodes:=[(2,code)]}
  let runtime : Runtime := {state:=State.empty,locals:=[[("out",.word 0)]]}
  let tree := Stmt.eval 5000 model.core.table context runtime (.internalCall ["out"] ledgerKey [])
  match SolI.runWith [] tree with
  | .ok (.normal after) =>
    let some (.word ledger) := after.lookupLocal? "out" | none
    return .ledger ledger
  | .ok (.reverted _ (.error reason)) => return .reason reason
  | _ => none
private def one := List.replicate 76 0++[1]
private def high := List.replicate 45 0++[128]++List.replicate 30 0++[1]

/-- Actual current modifier and ledger calls, including high ABI padding and exact rejections. -/
theorem boundaries :
    sampleGuard one 1=some (.accepted 7 9 1) ∧
    sampleGuard one 2=some (.reason "Only capital ledger") ∧
    sampleGuard high 1=some (.accepted 7 9 1) ∧
    sampleGuard high 2=some (.reason "Only capital ledger") ∧
    sampleGuard (List.replicate 45 0++List.replicate 32 255) (2^160-1)=some (.accepted 7 9 1) ∧
    sampleGuard (List.replicate 77 0) 0=some (.accepted 7 9 1) ∧
    sampleGuard (List.replicate 77 0) 1=some (.reason "Only capital ledger") ∧
    sampleGuard (List.replicate 64 0++[1]) 1=some (.reason "Module requires a clone") ∧
    sampleGuard (List.replicate 78 0) 0=some (.reason "Module requires a clone") ∧
    sampleGuard [] 0=some (.reason "Module requires a clone") ∧
    sampleLedger one=some (.ledger 1) ∧
    sampleLedger high=some (.ledger 1) ∧
    sampleLedger (List.replicate 45 0++List.replicate 32 255)=some (.ledger (2^160-1)) ∧
    sampleLedger (List.replicate 64 0++[1])=some (.reason "Module requires a clone") := by native_decide

end Inv08.MainCloneAuthority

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
  for name in #[``Inv08.MainCloneAuthority.authorized,``Inv08.MainCloneAuthority.releaseGuard,
      ``Inv08.MainCloneAuthority.checkpointGuard,``Inv08.MainCloneAuthority.fundingGuard,
      ``Inv08.MainCloneAuthority.postState,``Inv08.MainCloneAuthority.postLocals,
      ``Inv08.MainCloneAddress.call,``Inv08.MainCloneLedger.call,``Inv08.MainCloneAuthority.boundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current INV-08 authority axiom {dep}"

#print axioms Inv08.MainCloneAuthority.authorized
#print axioms Inv08.MainCloneAuthority.boundaries
