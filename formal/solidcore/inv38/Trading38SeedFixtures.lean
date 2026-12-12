import Trading38SeedHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
private structure SeedSnapshot where
  locked : Nat
  owner : Nat
  supply : Nat
  allowance : Nat
  deriving DecidableEq
private def snapshot (s : State) : SeedSnapshot :=
  ⟨s.loadSlot (balanceSlot 1),s.loadSlot (balanceSlot 2),s.loadSlot 2,s.loadSlot (Allowance.slot 2 3)⟩
private def context := {pairModel.core.context with sender:=2,self:=4}
private def normalState (tree : SolI Source.Result) : Option State :=
  match SolI.runWith [] tree with
  | .ok (.normal r) => some r.state
  | _ => none
private def mintCall (s : State) (recipient amount : Nat) :=
  Source.Stmt.eval 5000 pairModel.core.table context
    {state:=s,locals:=[[("accountArg",.word recipient),("amountArg",.word amount)]]}
    (.internalCall [] (Motion.key .mint) (Motion.exprs .mint "accountArg" "accountArg" "amountArg"))
private def seeded (recipient : Nat) : Option SeedSnapshot := do
  let some tree := pairModel.callTargetWithContextTree 50000 (.name "approve") context State.empty [.word 3,.word 7] | none
  let approved ← match SolI.runWith [] tree with
    | .ok (.returned s _) => some s
    | _ => none
  let locked ← normalState (mintCall approved 1 1000)
  let post ← normalState (mintCall locked recipient 1)
  return snapshot post
-- Actual pre-seed approval and both private mint calls, with distinct or coincident recipients.
-- These are the seed phase, not complete public initializer executions.
set_option maxHeartbeats 3000000 in
theorem actualSeedBoundaries :
    seeded 2=some ⟨1000,1,1001,7⟩ ∧ seeded 1=some ⟨1001,0,1001,7⟩ := by native_decide
end Trading38
