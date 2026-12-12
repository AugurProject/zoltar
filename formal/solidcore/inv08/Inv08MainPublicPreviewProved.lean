import Inv08MainPublicPreviewSelector
import Inv08MainPublicPreviewCall
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPublicPreview
open MainExpiry MainPreview

private structure FixtureSchedule where
  duration : Nat
  latest : Nat
  settled : Nat
  cursor : Nat
  records : List (Nat × Nat × Nat × Nat)
private inductive Observation where
  | quote : Nat → Observation
  | panic : Nat → Observation
  | reason : String → Observation
  | empty
  deriving DecidableEq
private def install (state : State) (base : Nat) (fixture : FixtureSchedule) :=
  fixture.records.foldl (fun state item =>
    ((state.storeSlot (memberSlot (recordSlot base item.1) 0) item.2.1).storeSlot
      (memberSlot (recordSlot base item.1) 1) item.2.2.1).storeSlot
      (memberSlot (recordSlot base item.1) 2) item.2.2.2)
    ((state.storeSlot (memberSlot base 0) (fixture.duration+fixture.latest*2^48+fixture.settled*2^96)).storeSlot
      (memberSlot base 2) fixture.cursor)
private def fixtureState (through : Nat) (purchase resolution : FixtureSchedule) :=
  install (install (State.empty.storeSlot 0 through) 1 purchase) 5 resolution
private def observe (tree : Option (SolI CallResult)) : Option Observation := do
  let some tree := tree | none
  match SolI.runWith [] tree with
  | .ok (.returned _ [.word amount]) => return .quote amount
  | .ok (.reverted _ (.panic code)) => return .panic code
  | .ok (.reverted _ (.error message)) => return .reason message
  | .ok (.reverted _ .empty) => return .empty
  | _ => none
private def sample (through tm : Nat) (purchase resolution : FixtureSchedule) :=
  observe (Inv08.model.callTree 5000 (.selector 3274989370) (fixtureState through purchase resolution) [.word tm])
private def sampleValue (amount through tm : Nat) (purchase resolution : FixtureSchedule) :=
  observe (Inv08.model.callTargetWithContextTree 5000 (.selector 3274989370)
    {Inv08.model.core.context with value:=amount} (fixtureState through purchase resolution) [.word tm])
private def purchase : FixtureSchedule := ⟨3,1,0,0,[(1,3,10,30)]⟩
private def resolution : FixtureSchedule := ⟨7,1,0,0,[(1,7,11,77)]⟩

/-- Actual selector calls with independently rounded schedules and entry-level rejection. -/
theorem boundaries :
    sample 0 0 ⟨3,0,0,0,[]⟩ ⟨7,0,0,0,[]⟩=some (.quote 0) ∧
    sample 0 1 purchase resolution=some (.quote 4) ∧
    sample 0 3 purchase resolution=some (.quote 14) ∧
    sample 0 7 purchase resolution=some (.quote 21) ∧
    sample 0 (2^48-1) purchase resolution=some (.quote 21) ∧
    sample 0 2 purchase ⟨7,0,0,0,[]⟩=some (.quote 6) ∧
    sample 0 2 ⟨3,0,0,0,[]⟩ resolution=some (.quote 3) ∧
    sample 1 2 ⟨3,1,0,9,[(1,3,10,30)]⟩ ⟨7,1,0,7,[(1,7,11,77)]⟩=some (.quote 5) ∧
    sample 6 5 purchase resolution=some (.reason "Fee time moved backwards") ∧
    sample 0 0 ⟨0,0,0,0,[]⟩ ⟨7,0,0,0,[]⟩=some (.panic 18) ∧
    sample 0 1 ⟨1,1,0,0,[(1,1,R/2,R/2)]⟩ ⟨1,1,0,0,[(1,1,R/2,R/2)]⟩=some (.panic 17) ∧
    sampleValue 1 0 1 purchase resolution=some .empty := by native_decide

end Inv08.MainPublicPreview

private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv08.MainPublicPreview.selectorCall, ``Inv08.MainPublicPreview.selectorCallWithContext,
      ``Inv08.MainPublicPreview.call, ``Inv08.MainPublicPreview.storagePreserved,
      ``Inv08.MainPublicPreview.boundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current INV-08 public preview axiom {dep}"

#print axioms Inv08.MainPublicPreview.selectorCall
#print axioms Inv08.MainPublicPreview.boundaries
