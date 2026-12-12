import Inv08MainInitializeShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainInitialize
open MainExpiry MainPreview
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

theorem resolveDurationField (c : Context) (r : Runtime) (i : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (inside : i<2) :
    r.resolveStorageBasePath c (.field "schedules") [.word i,.word 0]=
      .ok (memberSlot 1 (i*4),packed 0 6) := by
  have fit : i<R := lt_trans inside (by decide)
  have norm : Shared.norm i=i := Nat.mod_eq_of_lt fit
  have lookup : c.storageField? "schedules"=some schedulesField := by
    change c.storageFields.find? _=_
    rw [fields]
    exact schedulesRegistered
  have element : fixedArrayLayoutStorageSlotAndLayout? 1 i scheduleLayout=
      some (memberSlot 1 (i*4),scheduleLayout) := by
    unfold fixedArrayLayoutStorageSlotAndLayout?
    rw [norm]
    change some (normWord (Shared.norm 1+i*scheduleLayout.slotSpan),scheduleLayout)=_
    rw [scheduleSpan]
    rfl
  norm_num [Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,lookup,schedulesField,
    Value.expectWord,Bind.bind,Except.bind]
  change r.state.resolveStoragePathSlot 1 (.fixedArray 2 scheduleLayout) [.word i,.word 0]=_
  simp only [State.resolveStoragePathSlot,Value.expectWord,norm,Nat.not_le_of_gt inside,
    ite_false,element,Bind.bind,Except.bind]
  norm_num [State.resolveStoragePathSlot,Value.expectWord,scheduleLayout,packed,
    structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,memberSlot,normWord,Shared.norm,
    Shared.wordModulus,EvmYul.UInt256.size,Bind.bind,Except.bind]

theorem loadDurationField (c : Context) (r : Runtime) (i : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (inside : i<2) :
    r.loadStorageBasePath c (.field "schedules") [.word i,.word 0]=
      .ok (.word (durationAt r.state (memberSlot 1 (i*4)))) := by
  rw [Runtime.loadStorageBasePath,resolveDurationField c r i fields inside]
  simp [State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,packed,
    packedStorageValueFromWord?,Ty.storageValueFromWord?,durationAt,memberSlot,
    normWord,Shared.norm,Shared.wordModulus,EvmYul.UInt256.size,Bind.bind,Except.bind]

theorem durationRead (c : Context) (r : Runtime) (fields : c.storageFields=model.core.context.storageFields) :
    Inv40.Reads c r durationExpr.value (durationAt r.state 1) := by
  intro fuel enough
  have minimum : 6≤fuel := le_trans (by decide : 6≤durationExpr.value.orderFuel) enough
  obtain ⟨n,rfl⟩ := Nat.exists_eq_add_of_le minimum
  rw [Nat.add_comm]
  have index := MainPublicPreview.fixedIndexRead c r 0 (by decide)
  have element : Expr.resolveLValueFuel (n+5) c r (.storageIndex "schedules" (MainPublicPreview.fixedIndex 0).value)=
      pure (.storageIndex "schedules" (.word 0),r) := by
    change Expr.resolveLValueFuel (n+5) c r (.storageRead .element "schedules" [(MainPublicPreview.fixedIndex 0).value])=_
    rw [Expr.resolveLValueFuel,index (n+4) (by change 4≤n+4;omega)]
    rfl
  change Expr.evalFuel (n+6) c r (.index (.storageIndex "schedules" (MainPublicPreview.fixedIndex 0).value) (.word 0))=_
  rw [Expr.evalFuel]
  simp only [Expr.hasStorageRoot,ite_true,element,pb,ResolvedLValue.asStoragePath?,Expr.evalFuel]
  change (do let value ← liftM (r.loadStorageBasePath c (.field "schedules") [.word 0,.word 0]);pure (value,r))=_
  rw [loadDurationField c r 0 fields (by decide)]
  rfl
  simp [Expr.storageIndex]

end Inv08.MainInitialize
