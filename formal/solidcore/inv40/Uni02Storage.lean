import Uni02GuardExecution
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni02
private theorem pureBind {α β : Type} (value : α) (next : α → SolI β) : (pure value >>= next)=next value := rfl
def universeLayout : StorageLayout := .struct [
  .packedScalar 0 32 false .uint256,.packedScalar 0 32 false .uint256,
  .packedScalar 0 32 false .uint256,.packedScalar 0 20 false .address,
  .packedScalar 0 31 false .uint256]
def universeField : StorageField :=
  {name:="universes",slot:=0,layout?:=some (.mapping .uint256 universeLayout)}
private def fieldMatches : Option StorageField → Bool
  | some ⟨"universes",0,none,some (.mapping .uint256 (.struct [
      .packedScalar 0 32 false .uint256,.packedScalar 0 32 false .uint256,
      .packedScalar 0 32 false .uint256,.packedScalar 0 20 false .address,
      .packedScalar 0 31 false .uint256])),false,0,32,false⟩ => true
  | _ => false
private theorem fieldSound (field : Option StorageField) (h : fieldMatches field) :
    field=some universeField := by
  unfold fieldMatches at h
  split at h <;> first | rfl | contradiction
theorem currentUniverseField : Uni04.model.core.context.storageField? "universes"=some universeField :=
  fieldSound _ (by native_decide)

def universeSlot (uid : Nat) := mappingStorageSlot 0 uid
def universeRef (uid : Nat) := Value.storageSlotRef (universeSlot uid) universeLayout

theorem registered (c : Context) (fields : c.storageFields=Uni04.model.core.context.storageFields) :
    c.storageField? "universes"=some universeField := by
  change c.storageFields.find? _=_
  rw [fields]
  exact currentUniverseField

theorem bindUniverse (c : Context) (r : Runtime) (uid : Nat) (fit : uid<R)
    (fields : c.storageFields=Uni04.model.core.context.storageFields) :
    r.bindStorageRef c (.field "universes") [.word uid]=.ok (universeRef uid) := by
  have anchor : r.storageBaseAnchor c (.field "universes") [.word uid]=
      .ok (0,.mapping .uint256 universeLayout) := by
    simp [Runtime.storageBaseAnchor,registered c fields,universeField,Bind.bind,Except.bind,Pure.pure,Except.pure]
  have key : mappingStorageSlotForKey 0 .uint256 (.word uid)=.ok (universeSlot uid) := by
    simp [mappingStorageSlotForKey,coerceMappingKeyWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
      show Shared.norm uid=uid from Nat.mod_eq_of_lt fit,universeSlot,Bind.bind,Except.bind]
  simp [Runtime.bindStorageRef,Runtime.resolveStorageBasePath,anchor,State.resolveStoragePathSlot,key,
    universeRef,Bind.bind,Except.bind]

theorem aliasUniverse (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (uid : Nat) (fit : uid<R)
    (fields : c.storageFields=Uni04.model.core.context.storageFields)
    (look : r.lookupLocal? "universeId"=some (.word uid)) :
    Source.Stmt.eval (n+1) t c r universeAlias.value=
      pure (.normal (r.declareLocal "universe" (universeRef uid))) := by
  have args : Source.Expr.evalList c r [.var "universeId"]=pure ([.word uid],r) := by
    change Source.Expr.evalListFuel 3 c r [.var "universeId"]=_
    rw [Source.Expr.evalListFuel,Inv32Guards.readWord 1 c r _ _ look]
    rfl
  change Source.Stmt.eval _ _ _ _ (.storageAliasPath "universe" "universes" [.var "universeId"])=_
  rw [Source.Stmt.eval]
  dsimp only
  rw [args]
  change (match r.bindStorageRef c (.field "universes") [.word uid] with
    | .ok ref => (pure (.normal (r.declareLocal "universe" ref)) : SolI Result)
    | .error error => pure (.reverted r error))=_
  rw [bindUniverse c r uid fit fields]

theorem loadForkTime (c : Context) (r : Runtime) (uid time : Nat)
    (read : wordBitRange 0 256 (r.state.loadSlot (universeSlot uid))=time) :
    r.loadStorageBasePath c (.slot (universeSlot uid) universeLayout) [.word 0]=.ok (.word time) := by
  norm_num [Runtime.loadStorageBasePath,Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,
    State.resolveStoragePathSlot,Value.expectWord,universeLayout,structFieldStorageSlot?,
    StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,StorageLayout.cursorStep,
    StorageLayoutCursor.align,wordBytes,Shared.norm,Shared.wordModulus,EvmYul.UInt256.size,wordModulus,
    Bind.bind,Except.bind,State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,
    packedStorageValueFromWord?,Ty.storageValueFromWord?]
  simpa [State.loadSlot,StorageMap.lookup?,normWord,Shared.norm,Shared.wordModulus,EvmYul.UInt256.size] using read

theorem forkTimeExpr (c : Context) (r : Runtime) (uid time : Nat)
    (look : r.lookupLocal? "universe"=some (universeRef uid))
    (read : wordBitRange 0 256 (r.state.loadSlot (universeSlot uid))=time) :
    Source.Expr.evalFuel 5 c r (.index (.var "universe") (.word 0))=pure (.word time,r) := by
  have base : r.lookupStorageBase? "universe"=some (.slot (universeSlot uid) universeLayout) := by
    simp [Runtime.lookupStorageBase?,look,universeRef]
  rw [Source.Expr.evalFuel]
  simp only [Source.Expr.hasStorageRoot,Source.Expr.hasStorageRefRoot,base,Option.isSome_some,
    Bool.false_eq_true,ite_false,ite_true]
  rw [Source.Expr.resolveLValueFuel,Source.Expr.resolveLValueFuel,base]
  simp only [pureBind]
  rw [Source.Expr.evalFuel]
  change (do let value ← liftM ((ResolvedLValue.storageSlotPath (universeSlot uid) universeLayout [.word 0]).read c r)
             pure (value,r) : SolI (Value × Runtime))=_
  simp only [ResolvedLValue.read,ResolvedLValue.readRaw,loadForkTime c r uid time read,Bind.bind,Except.bind]
  rfl
end Uni02
