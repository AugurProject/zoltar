import Inv08MainInitializeShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainInitialize
open MainExpiry MainPreview

private structure Snapshot where
  purchase : Nat
  resolution : Nat
  through : Nat
  purchaseHeader : Nat
  resolutionHeader : Nat
  deriving DecidableEq
private inductive Observation where
  | initialized : Snapshot → Observation
  | panic : Nat → Observation
  | reason : String → Observation
  | empty : Observation
  deriving DecidableEq
private def ctx (wall sender sent : Nat) (code : List Nat) : Context :=
  {model.core.context with
    self:=2
    sender:=sender
    value:=sent
    accountCodes:=[(2,code)]
    blockEnv:={model.core.context.blockEnv with timestamp:=wall}}
private def observe (tree : Option (SolI CallResult)) : Option Observation := do
  let some tree := tree | none
  match SolI.runWith [] tree with
  | .ok (.returned after []) =>
    return .initialized ⟨durationAt after 1,durationAt after 5,throughAt after,
      after.loadSlot 1,after.loadSlot 5⟩
  | .ok (.reverted _ (.panic code)) => return .panic code
  | .ok (.reverted _ (.error reason)) => return .reason reason
  | .ok (.reverted _ .empty) => return .empty
  | _ => none
private def sampleWith (sender sent : Nat) (code : List Nat) (state : State) (wall dp dr : Nat) :=
  observe (model.callTargetWithContextTree 5000 (.selector 3214721827) (ctx wall sender sent code)
    state [.word dp,.word dr])
private def sample := sampleWith 1 0 (List.replicate 76 0++[1]) State.empty

theorem boundaries :
    sample 0 3 7=some (.initialized ⟨3,7,0,3,7⟩) ∧
    sample 42 3 7=some (.initialized ⟨3,7,42,3,7⟩) ∧
    sample (2^48-1) 3 7=some (.initialized ⟨3,7,2^48-1,3,7⟩) ∧
    sample 0 (2^48-1) (2^48-1)=some (.initialized ⟨2^48-1,2^48-1,0,2^48-1,2^48-1⟩) ∧
    sample (2^48) 3 7=some (.reason "Timestamp exceeds uint48") ∧
    sample 0 0 7=some (.reason "Invalid fee duration") ∧
    sample 0 3 0=some (.reason "Invalid fee duration") ∧
    sampleWith 1 0 (List.replicate 76 0++[1]) (State.empty.storeSlot 1 3) 0 3 7=
      some (.reason "Fee streams initialized") ∧
    sampleWith 2 0 (List.replicate 76 0++[1]) State.empty 0 3 7=
      some (.reason "Only capital ledger") ∧
    sampleWith 1 0 (List.replicate 64 0++[1]) State.empty 0 3 7=
      some (.reason "Module requires a clone") ∧
    sampleWith 1 1 (List.replicate 76 0++[1]) State.empty 0 3 7=some .empty ∧
    sample 0 (2^48+3) (2^48+7)=some (.panic 17) ∧
    sampleWith 1 0 (List.replicate 45 0++[128]++List.replicate 30 0++[1])
      ((State.empty.storeSlot 1 (2^48)).storeSlot 5 (2^96)) 0 3 7=
      some (.initialized ⟨3,7,0,2^48+3,2^96+7⟩) := by native_decide

/-- The name adapter retains the exact checked narrowing failure. -/
theorem noncanonicalNamePanic :
    observe (model.callTargetWithContextTree 5000 (.name "initialize")
      (ctx 0 1 0 (List.replicate 76 0++[1])) State.empty [.word (2^48+3),.word (2^48+7)])=some (.panic 17) := by native_decide

end Inv08.MainInitialize
