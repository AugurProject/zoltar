import Trading38LiquidityHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
private structure LiquiditySnapshot where
  locked : Nat
  owner : Nat
  supply : Nat
  allowance : Nat
  entered : Nat
  deriving DecidableEq
private inductive LiquidityObservation where
  | normal : LiquiditySnapshot → LiquidityObservation
  | returned : Nat → LiquiditySnapshot → LiquidityObservation
  | error : String → LiquiditySnapshot → LiquidityObservation
  | panic : Nat → LiquiditySnapshot → LiquidityObservation
  deriving DecidableEq
private def snapshot (s : State) : LiquiditySnapshot :=
  ⟨s.loadSlot (balanceSlot 1),s.loadSlot (balanceSlot 2),s.loadSlot 2,
    s.loadSlot (Allowance.slot 2 3),s.loadSlot 6⟩
private def context := {pairModel.core.context with sender:=2,self:=4}
private def seed := ((State.empty.storeSlot 2 1001).storeSlot (balanceSlot 1) 1000).storeSlot (balanceSlot 2) 1
private def wrapper (k : Motion.Kind) (s : State) (account amount : Nat) :=
  Source.Stmt.eval 5000 pairModel.core.table context
    {state:=s,locals:=[[("accountArg",.word account),("amountArg",.word amount)]]}
    (.internalCall [] (Motion.key k) (Motion.exprs k "accountArg" "accountArg" "amountArg"))
private def normalState (tree : SolI Source.Result) : Option State :=
  match SolI.runWith [] tree with
  | .ok (.normal r) => some r.state
  | _ => none
private def publicState (call : Option (SolI CallResult)) : Option State := do
  let some tree := call | none
  match SolI.runWith [] tree with
  | .ok (.returned s _) => some s
  | _ => none
private def observe (tree : SolI Source.Result) : Option LiquidityObservation :=
  match SolI.runWith [] tree with
  | .ok (.normal r) => some (.normal (snapshot r.state))
  | .ok (.reverted r (.error reason)) => some (.error reason (snapshot r.state))
  | .ok (.reverted r (.panic code)) => some (.panic code (snapshot r.state))
  | _ => none
private def observePublic (call : Option (SolI CallResult)) : Option LiquidityObservation := do
  let some tree := call | none
  match SolI.runWith [] tree with
  | .ok (.returned s [.word value]) => some (.returned value (snapshot s))
  | .ok (.reverted s (.error reason)) => some (.error reason (snapshot s))
  | .ok (.reverted s (.panic code)) => some (.panic code (snapshot s))
  | _ => none
private def mixedCall : Option (SolI CallResult) := do
  let approved ← publicState (pairModel.callTargetWithContextTree 50000 (.name "approve") context seed [.word 3,.word 7])
  let minted ← normalState (wrapper .mint approved 2 1)
  let burned ← normalState (wrapper .burn minted 2 1)
  pairModel.callTargetWithContextTree 50000 (.name "transferFrom") {context with sender:=3} burned [.word 2,.word 1,.word 1]
private def mixedReinitialize : Option LiquidityObservation := do
  let afterCalls ← publicState mixedCall
  observePublic (pairModel.callTargetWithContextTree 50000 (.selector 3359183162) context afterCalls
    [.word 2000,.word 3000,.word 0,.word 2,.word (R-1)])
private def donationThenBurn : Option LiquidityObservation := do
  let minted ← normalState (wrapper .mint seed 1 1)
  observe (wrapper .burn minted 2 1)
-- The last witness is outside the unchanged ordinary-burn domain: the private
-- wrapper permits account1. No contract guard against that account is invented.
set_option maxHeartbeats 3000000 in
theorem liquidityBoundaries :
    observePublic mixedCall=some (.returned 1 ⟨1001,0,1001,6,0⟩) ∧
    mixedReinitialize=some (.error "Already initialized" ⟨1001,0,1001,6,0⟩) ∧
    donationThenBurn=some (.normal ⟨1001,0,1001,0,0⟩) ∧
    observe (wrapper .burn seed 1 1000)=some (.normal ⟨0,1,1,0,0⟩) := by native_decide
end Trading38
