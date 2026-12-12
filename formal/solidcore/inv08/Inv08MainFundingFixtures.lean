import Inv08MainFundingShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview

private structure Snapshot where
  through : Nat
  duration : Nat
  last : Nat
  settled : Nat
  outstanding : Nat
  cursor : Nat
  ending : Nat
  rate : Nat
  weight : Nat
  otherOutstanding : Nat
  otherCursor : Nat
  deriving DecidableEq
private inductive Observation where
  | funded : Snapshot → Observation
  | panic : Nat → Nat → Observation
  | reason : String → Nat → Observation
  | empty : Nat → Observation
  deriving DecidableEq
private def ctx (wall sender sent : Nat) (code : List Nat) : Context :=
  {model.core.context with
    self:=2
    sender:=sender
    value:=sent
    accountCodes:=[(2,code)]
    blockEnv:={model.core.context.blockEnv with timestamp:=wall}}
private def base (kind : Nat) := 1+kind*4
private def snap (state : State) (kind : Nat) : Snapshot :=
  let slot := base kind
  let other := if kind=0 then 5 else 1
  let id := latestAt state slot
  ⟨throughAt state,durationAt state slot,id,settledAt state slot,MainRelease.outstandingAt state slot,
    cursorAt state slot,endAt state slot id,recordRate state slot id,recordWeight state slot id,
    MainRelease.outstandingAt state other,cursorAt state other⟩
private def observe (kind : Nat) (tree : Option (SolI CallResult)) : Option Observation := do
  let some tree := tree | none
  match SolI.runWith [] tree with
  | .ok (.returned after []) => return .funded (snap after kind)
  | .ok (.reverted after (.panic code)) => return .panic code (MainRelease.outstandingAt after (base kind))
  | .ok (.reverted after (.error reason)) => return .reason reason (MainRelease.outstandingAt after (base kind))
  | .ok (.reverted after .empty) => return .empty (MainRelease.outstandingAt after (base kind))
  | _ => none
private def sampleWith (sender sent : Nat) (code : List Nat) (state : State) (wall kind amount : Nat) :=
  observe kind (model.callTargetWithContextTree 5000 (.selector 2102794451) (ctx wall sender sent code)
    state [.word kind,.word amount])
private def sample := sampleWith 1 0 (List.replicate 76 0++[1])
private def initialized := (State.empty.storeSlot 1 3).storeSlot 5 7
private def record (state : State) (slot id finish rate weight : Nat) :=
  ((state.storeSlot (memberSlot (recordSlot slot id) 0) finish).storeSlot
    (memberSlot (recordSlot slot id) 1) rate).storeSlot (memberSlot (recordSlot slot id) 2) weight
private def merging := record ((initialized.storeSlot 1 (3+2^48)).storeSlot 2 10) 1 1 3 10 30
private def rateLimit := record (initialized.storeSlot 1 (1+2^48)) 1 1 1 (R-1) 0
private def weightLimit := record (initialized.storeSlot 1 (1+2^48)) 1 1 1 0 (R-1)

/-- Actual source funding includes append, merge, rollback and uninitialized behavior. -/
theorem boundaries :
    sample initialized 0 0 10=some (.funded ⟨0,3,1,0,10,0,3,10,30,0,0⟩) ∧
    sample initialized 0 1 11=some (.funded ⟨0,7,1,0,11,0,7,11,77,0,0⟩) ∧
    sample merging 0 0 5=some (.funded ⟨0,3,1,0,15,0,3,15,45,0,0⟩) ∧
    sample (initialized.storeSlot 0 1) 1 0 10=some (.funded ⟨1,3,1,0,10,10,4,10,40,0,0⟩) ∧
    sample State.empty 0 0 1=some (.funded ⟨0,0,0,0,1,0,0,1,0,0,0⟩) ∧
    sample initialized 1 0 10=some (.reason "Checkpoint fees before funding" 0) ∧
    sample initialized 1 0 0=some (.reason "Checkpoint fees before funding" 0) ∧
    sample initialized 0 0 0=some (.reason "Empty fee stream" 0) ∧
    sample ((initialized.storeSlot 0 (2^48-1)).storeSlot 1 1) (2^48-1) 0 1=
      some (.reason "Invalid fee duration" 0) ∧
    sample (initialized.storeSlot 2 (2^128-1)) 0 0 1=
      some (.reason "Fee budget exceeds token domain" (2^128-1)) ∧
    sample (initialized.storeSlot 2 (R-1)) 0 0 1=some (.panic 17 (R-1)) ∧
    sample rateLimit 0 0 1=some (.panic 17 0) ∧
    sample weightLimit 0 0 1=some (.panic 17 0) ∧
    sample ((initialized.storeSlot 0 1).storeSlot 3 (R-1)) 1 0 1=some (.panic 17 0) ∧
    sample (initialized.storeSlot 1 (1+(2^48-1)*2^48)) 0 0 1=some (.panic 17 0) ∧
    sample initialized 0 2 1=some (.panic 50 0) ∧
    sample initialized 0 256 1=some (.panic 17 0) ∧
    sampleWith 2 0 (List.replicate 76 0++[1]) initialized 0 0 1=some (.reason "Only capital ledger" 0) ∧
    sampleWith 1 0 (List.replicate 64 0++[1]) initialized 0 0 1=some (.reason "Module requires a clone" 0) ∧
    sampleWith 1 1 (List.replicate 76 0++[1]) initialized 0 0 1=some (.empty 0) := by native_decide

end Inv08.MainFunding
