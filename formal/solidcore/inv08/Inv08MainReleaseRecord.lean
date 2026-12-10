import Inv08MainReleaseCompounds
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainRelease
open MainExpiry MainPreview

theorem recordRuns (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (base id : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (localId : r.lookupLocal? "expiredId"=some (.word id)) (fit : id<2^48) :
    record.value.eval (n+1) t c r=pure (.normal {r with state:=settledState r.state base id}) := by
  have noMem : (LValue.index (.var "schedule") (.word 2)).wantsMemoryRefRhs r=false := by
    simp [LValue.wantsMemoryRefRhs,LValue.toExpr,Expr.hasStorageRoot,Expr.hasStorageRefRoot,
      Runtime.lookupStorageBase?,pointer,scheduleRef]
  have resolve : (LValue.index (.var "schedule") (.word 2)).resolveWithRuntime c r=
      pure (.storageSlotPath base scheduleLayout [.word 2],r) :=
    RefResolution.member c r "schedule" base scheduleLayout 2 (by decide) pointer 4 (by decide)
  have rhs := MainExpiry.local48 c r "expiredId" id fit localId _ (Nat.le_succ _)
  change Expr.eval c r (.castOp .uintCleanup 48 (.var "expiredId"))=pure (.word id,r) at rhs
  change Stmt.eval _ _ _ _ (.assign (.index (.var "schedule") (.word 2)) (.castOp .uintCleanup 48 (.var "expiredId")))=_
  rw [Stmt.eval]
  dsimp only
  rw [noMem]
  simp only [Bool.false_eq_true,ite_false,rhs]
  change (do match ← ((LValue.index (.var "schedule") (.word 2)).resolveWithRuntime c r).caught with
             | .ok (target,r') => match target.write c r' (.word id) with
               | .ok updated => pure (Result.normal updated)
               | .error err => pure (Result.reverted r err)
             | .error err => pure (Result.reverted r err)) = _
  rw [resolve]
  change (match (ResolvedLValue.storageSlotPath base scheduleLayout [.word 2]).write c r (.word id) with
    | .ok updated => (pure (Result.normal updated) : SolI Result)
    | .error err => pure (.reverted r err)) = _
  rw [writeSettled c r base id fit]

#print axioms recordRuns
end Inv08.MainRelease
