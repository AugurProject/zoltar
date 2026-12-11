import Trading38ReinitWrite
import Inv32Revert
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Reinit
def entryCondition : SolidCore.Solidity.Source.Expr := .unary .logicalNot (.storageRead .ref "entered" [])
def entryGuard : SolidCore.Solidity.Source.Stmt := .requireStmt entryCondition (some "Reentrant call")

theorem notFlagExpr (n : Nat) (c : Context) (r : Runtime) (layout : FlagLayout c) :
    SolidCore.Solidity.Source.Expr.evalFuel (n+2) c r entryCondition=
      pure (.word (if flagValue r.state=0 then 1 else 0),r) := by
  unfold entryCondition
  rw [SolidCore.Solidity.Source.Expr.evalFuel,flagExpr n c r layout]
  rcases flagIsBoolean r.state with zero|one
  · rw [zero]
    rfl
  · rw [one]
    rfl

theorem entryGuardRun (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (layout : FlagLayout c) :
    SolidCore.Solidity.Source.Stmt.eval (n+1) t c r entryGuard=
      pure (if flagValue r.state=0 then .normal r else .reverted r (.error "Reentrant call")) := by
  have ev : SolidCore.Solidity.Source.Expr.eval c r entryCondition=_ := notFlagExpr 2 c r layout
  by_cases zero : flagValue r.state=0
  · rw [ite_eq_left zero] at ev
    rw [ite_eq_left zero,entryGuard,SolidCore.Solidity.Source.Stmt.eval]
    dsimp only
    rw [ev]
    rfl
  · rw [ite_eq_right zero] at ev
    rw [ite_eq_right zero,entryGuard,SolidCore.Solidity.Source.Stmt.eval]
    dsimp only
    rw [ev]
    rfl

theorem writeFlagDeep (c : Context) (r : Runtime) (layout : FlagLayout c) :
    r.storeStorageFieldWithDeepClear c "entered" (.word 1)=.ok (entered r) := by
  unfold Runtime.storeStorageFieldWithDeepClear
  rw [layout]
  simp only [Runtime.storageMaterializedValue,Runtime.derefMemoryValueDeep,
    Runtime.derefMemoryValueWithFuel,Bind.bind,Except.bind]
  exact writeFlag c r layout

theorem enterRun (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (layout : FlagLayout c) :
    SolidCore.Solidity.Source.Stmt.eval (n+1) t c r (.assign (.storage "entered") (.word 1))=pure (.normal (entered r)) := by
  have rhs : SolidCore.Solidity.Source.Expr.eval c r (.word 1)=pure (.word 1,r) := rfl
  have resolve : (LValue.storage "entered").resolveWithRuntime c r=pure (.storageField "entered",r) := rfl
  have noMem : (LValue.storage "entered").wantsMemoryRefRhs r=false := rfl
  rw [SolidCore.Solidity.Source.Stmt.eval]
  dsimp only
  rw [noMem]
  simp only [Bool.false_eq_true,ite_false,rhs]
  change (do
    match ← ((LValue.storage "entered").resolveWithRuntime c r).caught with
    | .ok (target,rt) => match target.write c rt (.word 1) with
      | .ok updated => pure (Result.normal updated)
      | .error err => pure (Result.reverted r err)
    | .error err => pure (Result.reverted r err))=_
  rw [resolve]
  change (match (ResolvedLValue.storageField "entered").write c r (.word 1) with
    | .ok updated => (pure (Result.normal updated) : SolI Result)
    | .error err => pure (Result.reverted r err))=_
  rw [show (ResolvedLValue.storageField "entered").write c r (.word 1)=.ok (entered r) from writeFlagDeep c r layout]
end Trading38.Reinit
