import Inv08MainPublicReleaseFrames
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPublicRelease
open MainExpiry MainPreview MainRelease

theorem releaseOutside (state : State) (base amount id slot : Nat)
    (cursor : Shared.norm (memberSlot base 2)≠Shared.norm slot)
    (outstanding : Shared.norm (memberSlot base 1)≠Shared.norm slot)
    (header : Shared.norm (memberSlot base 0)≠Shared.norm slot) :
    (releaseState state base amount id).loadSlot slot=state.loadSlot slot := by
  unfold releaseState settledState debitState creditState
  rw [slotAfter,ite_eq_right header,slotAfter,ite_eq_right outstanding,slotAfter,ite_eq_right cursor]

theorem throughReleaseOne (state : State) (amount id : Nat) :
    throughAt (releaseState state 1 amount id)=throughAt state := by
  have same := releaseOutside state 1 amount id 0 (by decide) (by decide) (by decide)
  exact congrArg (wordBitRange 0 48) same

theorem throughReleaseFive (state : State) (amount id : Nat) :
    throughAt (releaseState state 5 amount id)=throughAt state := by
  have same := releaseOutside state 5 amount id 0 (by decide) (by decide) (by decide)
  exact congrArg (wordBitRange 0 48) same

theorem throughAfterResolution (state : State) (tm : Nat) :
    throughAt (afterResolution state tm)=throughAt state := throughReleaseFive state _ _

theorem throughAfterPurchase (state : State) (tm : Nat) :
    throughAt (afterPurchase state tm)=throughAt state :=
  (throughReleaseOne (afterResolution state tm) _ _).trans (throughAfterResolution state tm)

/-- The actual public write preserves the unused high clock bits. -/
theorem clockWrite (n : Nat) (c : Context) (r : Runtime) (tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (time : r.lookupLocal? "until"=some (.word tm)) (fit : tm<2^48) :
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
  have reading := MainExpiry.local48 c r "until" tm fit time _ (Nat.le_succ _)
  change Expr.eval c r (.castOp .uintCleanup 48 (.var "until"))=pure (.word tm,r) at reading
  change Stmt.eval _ _ _ _ (.assign (.storage "releasedThrough") (.castOp .uintCleanup 48 (.var "until")))=_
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

end Inv08.MainPublicRelease
