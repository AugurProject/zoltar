import Inv08MainCheckpointSelector
import Inv08MainCheckpointCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainCheckpoint
open MainExpiry MainPreview

private structure FixtureSchedule where
  duration : Nat
  latest : Nat
  settled : Nat
  cursor : Nat
  outstanding : Nat
  records : List (Nat × Nat × Nat × Nat)
private structure Snapshot where
  amount : Nat
  purchaseCursor : Nat
  resolutionCursor : Nat
  purchaseOutstanding : Nat
  resolutionOutstanding : Nat
  purchaseSettled : Nat
  resolutionSettled : Nat
  through : Nat
  deriving DecidableEq
private inductive Observation where
  | released : Snapshot → Observation
  | panic : Nat → Nat → Observation
  | reason : String → Nat → Observation
  | empty : Nat → Observation
  deriving DecidableEq
private def install (state : State) (base : Nat) (fixture : FixtureSchedule) :=
  fixture.records.foldl (fun state item =>
    ((state.storeSlot (memberSlot (recordSlot base item.1) 0) item.2.1).storeSlot
      (memberSlot (recordSlot base item.1) 1) item.2.2.1).storeSlot
      (memberSlot (recordSlot base item.1) 2) item.2.2.2)
    (((state.storeSlot (memberSlot base 0) (fixture.duration+fixture.latest*2^48+fixture.settled*2^96)).storeSlot
      (memberSlot base 2) fixture.cursor).storeSlot (memberSlot base 1) fixture.outstanding)
private def fixtureState (through : Nat) (purchase resolution : FixtureSchedule) :=
  install (install (State.empty.storeSlot 0 through) 1 purchase) 5 resolution
private def context (wall sender sent : Nat) (code : List Nat) : Context :=
  {model.core.context with
    self:=2
    sender:=sender
    value:=sent
    accountCodes:=[(2,code)]
    blockEnv:={model.core.context.blockEnv with timestamp:=wall}}
private def snapshot (state : State) (amount : Nat) : Snapshot :=
  ⟨amount,cursorAt state 1,cursorAt state 5,MainRelease.outstandingAt state 1,MainRelease.outstandingAt state 5,
    settledAt state 1,settledAt state 5,throughAt state⟩
private def observe (tree : Option (SolI CallResult)) : Option Observation := do
  let some tree := tree | none
  match SolI.runWith [] tree with
  | .ok (.returned after [.word amount]) => return .released (snapshot after amount)
  | .ok (.reverted after (.panic code)) => return .panic code (throughAt after)
  | .ok (.reverted after (.error reason)) => return .reason reason (throughAt after)
  | .ok (.reverted after .empty) => return .empty (throughAt after)
  | _ => none
private def sampleWith (sender sent : Nat) (code : List Nat) (through wall : Nat)
    (purchase resolution : FixtureSchedule) :=
  observe (model.callTargetWithContextTree 5000 (.selector 3267675585) (context wall sender sent code)
    (fixtureState through purchase resolution) [])
private def sample := sampleWith 1 0 (List.replicate 76 0++[1])
private def purchase : FixtureSchedule := ⟨3,1,0,0,10,[(1,3,10,30)]⟩
private def resolution : FixtureSchedule := ⟨7,1,0,0,11,[(1,7,11,77)]⟩

/-- Actual checkpoint calls preserve no-advance behavior and exact checked failures. -/
theorem boundaries :
    sample 0 0 ⟨3,0,0,0,0,[]⟩ ⟨7,0,0,0,0,[]⟩=some (.released ⟨0,0,0,0,0,0,0,0⟩) ∧
    sample 0 0 purchase resolution=some (.released ⟨0,0,0,10,11,0,0,0⟩) ∧
    sample 0 1 purchase resolution=some (.released ⟨4,9,7,7,10,0,0,1⟩) ∧
    sample 0 3 purchase resolution=some (.released ⟨14,30,28,0,7,1,0,3⟩) ∧
    sample 0 7 purchase resolution=some (.released ⟨21,30,77,0,0,1,1,7⟩) ∧
    sample 0 (2^48-1) purchase resolution=some (.released ⟨21,30,77,0,0,1,1,2^48-1⟩) ∧
    sample 1 2 ⟨3,1,0,9,7,[(1,3,10,30)]⟩ ⟨7,1,0,7,10,[(1,7,11,77)]⟩=
      some (.released ⟨5,18,21,4,8,0,0,2⟩) ∧
    sample 1 1 ⟨3,1,0,9,7,[(1,3,10,30)]⟩ ⟨7,1,0,7,10,[(1,7,11,77)]⟩=
      some (.released ⟨0,9,7,7,10,0,0,1⟩) ∧
    sample 1 0 ⟨3,1,0,9,7,[(1,3,10,30)]⟩ ⟨7,1,0,7,10,[(1,7,11,77)]⟩=
      some (.released ⟨0,9,7,7,10,0,0,1⟩) ∧
    sample 0 0 ⟨0,0,0,0,0,[]⟩ ⟨0,0,0,0,0,[]⟩=some (.released ⟨0,0,0,0,0,0,0,0⟩) ∧
    sample 0 (2^48) purchase resolution=some (.reason "Timestamp exceeds uint48" 0) ∧
    sample 0 1 purchase ⟨0,0,0,0,0,[]⟩=some (.panic 18 0) ∧
    sample 0 1 purchase ⟨7,1,0,0,0,[(1,7,11,77)]⟩=some (.panic 17 0) ∧
    sample 0 1 ⟨1,1,0,0,R/2,[(1,1,R/2,R/2)]⟩ ⟨1,1,0,0,R/2,[(1,1,R/2,R/2)]⟩=some (.panic 17 0) ∧
    sampleWith 2 0 (List.replicate 76 0++[1]) 0 0 purchase resolution=
      some (.reason "Only capital ledger" 0) ∧
    sampleWith 1 0 (List.replicate 64 0++[1]) 0 0 purchase resolution=
      some (.reason "Module requires a clone" 0) ∧
    sampleWith 1 1 (List.replicate 76 0++[1]) 0 1 purchase resolution=some (.empty 0) ∧
    sampleWith 1 0 (List.replicate 45 0++[128]++List.replicate 30 0++[1]) 0 1 purchase resolution=
      some (.released ⟨4,9,7,7,10,0,0,1⟩) := by native_decide

private def sampleSequence (times : List Nat) : Option Snapshot := do
  let (state,total) ← times.foldlM (fun (state,total) tm => do
    let some tree := model.callTargetWithContextTree 5000 (.selector 3267675585)
      (context tm 1 0 (List.replicate 76 0++[1])) state [] | none
    match SolI.runWith [] tree with
    | .ok (.returned next [.word amount]) => some (next,total+amount)
    | _ => none) (fixtureState 0 purchase resolution,0)
  return snapshot state total

/-- Actual checkpoint sequences carry fractions and ignore duplicate or older clocks. -/
theorem repeatedBoundaries :
    sampleSequence [7]=some ⟨21,30,77,0,0,1,1,7⟩ ∧
    sampleSequence [1,2,7]=some ⟨21,30,77,0,0,1,1,7⟩ ∧
    sampleSequence [1,1,2,7]=some ⟨21,30,77,0,0,1,1,7⟩ ∧
    sampleSequence [2,1,7]=some ⟨21,30,77,0,0,1,1,7⟩ := by native_decide

end Inv08.MainCheckpoint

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
  for name in #[``Inv08.MainCheckpoint.execute,``Inv08.MainCheckpoint.call,
      ``Inv08.MainCheckpoint.selectorCallWithContext,``Inv08.MainCheckpoint.noAdvanceBranch,
      ``Inv08.MainCheckpoint.castCall,``Inv08.MainCheckpoint.boundaries,``Inv08.MainCheckpoint.repeatedBoundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current INV-08 checkpoint axiom {dep}"

#print axioms Inv08.MainCheckpoint.selectorCallWithContext
#print axioms Inv08.MainCheckpoint.boundaries
#print axioms Inv08.MainCheckpoint.repeatedBoundaries
