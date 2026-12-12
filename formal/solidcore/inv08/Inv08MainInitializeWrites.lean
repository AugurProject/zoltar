import Inv08MainInitializeBindings
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainInitialize
open MainExpiry MainPreview
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

theorem writeDurationField (c : Context) (r : Runtime) (i duration : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (inside : i<2) (fit : duration<2^48) :
    (ResolvedLValue.storagePath "schedules" [.word i,.word 0]).write c r (.word duration)=
      .ok {r with state:=durationState r.state (memberSlot 1 (i*4)) duration} := by
  have materialized : r.storageMaterializedValue (.word duration)=.ok (.word duration) := by
    simp [Runtime.storageMaterializedValue,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel]
  have conv : coerceStorageWordAs .uint256 (.word duration)=.ok duration := by
    simp [coerceStorageWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
      show Shared.norm duration=duration from Nat.mod_eq_of_lt (lt_trans fit (by decide)),Bind.bind,Except.bind]
  change r.storeStorageBasePathWithDeepClear c (.field "schedules") [.word i,.word 0] (.word duration)=_
  unfold Runtime.storeStorageBasePathWithDeepClear
  rw [materialized,resolveDurationField c r i fields inside]
  simp [State.storeStorageLayoutAtWithDeepClear,StorageLayout.clearDepth,packed,
    State.storeStorageLayoutAtWithDeepClearFuelMode,State.storeStorageLayoutAt,conv,durationState,
    memberSlot,normWord,Shared.norm,Shared.wordModulus,EvmYul.UInt256.size,Bind.bind,Except.bind]

def typedIndex (i : Nat) : Source.Expr := .ternary (.word 1) (.castOp .uintCast 8 (.word i)) (.castOp .uintCast 8 (.word i))
theorem typedIndexRead (c : Context) (r : Runtime) (i : Nat) (inside : i<2) :
    Inv40.Reads c r (typedIndex i) i := by
  intro fuel enough
  have minimum : 3≤fuel := le_trans (by change 3≤6;decide) enough
  obtain ⟨n,rfl⟩ := Nat.exists_eq_add_of_le minimum
  rw [Nat.add_comm]
  change Expr.evalFuel (n+3) c r (.ternary (.word 1) (.castOp .uintCast 8 (.word i)) (.castOp .uintCast 8 (.word i)))=_
  rw [Expr.evalFuel,Expr.evalFuel]
  simp only [pb]
  change Expr.evalFuel (n+2) c r (.castOp .uintCast 8 (.word i))=_
  exact MainClone.castBits (MainClone.literal c r i (lt_trans inside (by decide))) 8 (by decide)
    (by decide) (lt_trans inside (by decide)) _ (by change 2≤n+2;omega)

theorem resolveTarget (n : Nat) (c : Context) (r : Runtime) (i : Nat) (inside : i<2) :
    Expr.resolveLValueFuel (n+8) c r (target i).value.toExpr=
      pure (.storagePath "schedules" [.word i,.word 0],r) := by
  change Expr.resolveLValueFuel (n+8) c r (.index (.storageRead .element "schedules" [typedIndex i]) (.word 0))=_
  rw [Expr.resolveLValueFuel,Expr.resolveLValueFuel,typedIndexRead c r i inside (n+6) (by change 6≤n+6;omega)]
  simp only [pb]
  rw [Expr.evalFuel]
  rfl

theorem durationWriteRuns (n : Nat) (c : Context) (r : Runtime) (i duration : Nat) (name : String)
    (fields : c.storageFields=model.core.context.storageFields) (inside : i<2) (fit : duration<2^48)
    (found : r.lookupLocal? name=some (.word duration)) :
    Stmt.eval (n+1) model.core.table c r (.assign (target i).value (Expiry.w48 name).value)=
      pure (.normal {r with state:=durationState r.state (memberSlot 1 (i*4)) duration}) := by
  have res : (target i).value.resolveWithRuntime c r=pure (.storagePath "schedules" [.word i,.word 0],r) :=
    resolveTarget 4 c r i inside
  have reading := MainExpiry.local48 c r name duration fit found _ (Nat.le_succ _)
  change Expr.eval c r (.castOp .uintCleanup 48 (.var name))=pure (.word duration,r) at reading
  change Stmt.eval _ _ _ _ (.assign (target i).value (.castOp .uintCleanup 48 (.var name)))=_
  rw [Stmt.eval]
  dsimp only
  simp only [target,LValue.wantsMemoryRefRhs,LValue.toExpr,Expr.hasStorageRoot,Bool.true_or,
    Bool.not_true,Bool.false_eq_true,ite_false,reading]
  change (do match ← ((target i).value.resolveWithRuntime c r).caught with
    | .ok (place,rt) => match place.write c rt (.word duration) with
      | .ok updated => pure (Result.normal updated)
      | .error error => pure (Result.reverted r error)
    | .error error => pure (Result.reverted r error))=_
  rw [res]
  change (match (ResolvedLValue.storagePath "schedules" [.word i,.word 0]).write c r (.word duration) with
    | .ok updated => (pure (.normal updated) : SolI Result)
    | .error error => pure (.reverted r error))=_
  rw [writeDurationField c r i duration fields inside fit]

end Inv08.MainInitialize
