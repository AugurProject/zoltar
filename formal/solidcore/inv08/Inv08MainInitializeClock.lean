import Inv08MainInitializeCast
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainInitialize
open MainExpiry MainPreview

/-- The actual public write preserves the unused high clock bits. -/
theorem clockWrite (n : Nat) (c : Context) (r : Runtime) (tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (time : r.lookupLocal? hoist=some (.word tm)) (fit : tm<2^48) :
    Stmt.eval (n+1) model.core.table c r setClock.value=
      pure (.normal {r with state:=r.state.storeFieldWord throughField tm}) := by
  have registered : c.storageField? "releasedThrough"=some throughField := by
    change c.storageFields.find? _=_
    rw [fields]
    exact throughRegistered
  have materialized : r.storageMaterializedValue (.word tm)=.ok (.word tm) := by
    simp [Runtime.storageMaterializedValue,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel]
  have conv : coerceStorageWordAs .uint256 (.word tm)=.ok tm := by
    simp [coerceStorageWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
      show Shared.norm tm=tm from Nat.mod_eq_of_lt (lt_trans fit (by decide)),Bind.bind,Except.bind]
  have write : (ResolvedLValue.storageField "releasedThrough").write c r (.word tm)=
      .ok {r with state:=r.state.storeFieldWord throughField tm} := by
    change r.storeStorageFieldWithDeepClear c "releasedThrough" (.word tm)=_
    unfold Runtime.storeStorageFieldWithDeepClear
    rw [registered]
    simp [throughField,Bind.bind,Except.bind,materialized,Runtime.storeStorageField,registered,conv]
  have res : (LValue.storage "releasedThrough").resolveWithRuntime c r=pure (.storageField "releasedThrough",r) := by
    change Expr.resolveLValueFuel 3 c r (.storage "releasedThrough")=_
    simp [Expr.resolveLValueFuel]
  have cleaned := MainExpiry.local48 c r hoist tm fit time
  have casted := MainClone.castBits cleaned 48 (by decide) (by decide) fit
  have reading := MainClone.castBits casted 48 (by decide) (by decide) fit _ (Nat.le_succ _)
  change Expr.eval c r (.castOp .uintCast 48 (.castOp .uintCast 48 (.castOp .uintCleanup 48 (.var hoist))))=pure (.word tm,r) at reading
  change Stmt.eval _ _ _ _ (.assign (.storage "releasedThrough") (.castOp .uintCast 48 (.castOp .uintCast 48 (.castOp .uintCleanup 48 (.var hoist)))))=_
  rw [Stmt.eval]
  dsimp only
  simp only [LValue.wantsMemoryRefRhs,Bool.false_eq_true,ite_false,reading]
  change (do match ← ((LValue.storage "releasedThrough").resolveWithRuntime c r).caught with
    | .ok (target,rt) => match target.write c rt (.word tm) with
      | .ok updated => pure (Result.normal updated)
      | .error error => pure (Result.reverted r error)
    | .error error => pure (Result.reverted r error))=_
  rw [res]
  change (match (ResolvedLValue.storageField "releasedThrough").write c r (.word tm) with
    | .ok updated => (pure (Result.normal updated) : SolI Result)
    | .error error => pure (Result.reverted r error))=_
  rw [write]


end Inv08.MainInitialize
