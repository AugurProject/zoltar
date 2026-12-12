import Uni03ForkAccountingReads
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes
namespace Uni03

def snapshotField : StorageField := {name:="childUniverseTheoreticalSupplySnapshotsAttoRep",slot:=3,layout?:=some (.mapping .uint256 (.scalar .uint256))}
def migrationLayout : StorageLayout := .mapping .address (.mapping .uint256
  (.struct [.packedScalar 0 32 false .uint256,.mapping .uint256 (.scalar .uint256)]))
def migrationField : StorageField := {name:="migrationRepBalances",slot:=5,layout?:=some migrationLayout}
private def snapshotShape : Pattern (Option StorageField) where
  value := some snapshotField
  test | some ⟨"childUniverseTheoreticalSupplySnapshotsAttoRep",3,none,some (.mapping .uint256 (.scalar .uint256)),false,0,32,false⟩ => true | _ => false
  sound s h := by split at h <;> simp_all [snapshotField,wordBytes]
private def migrationShape : Pattern (Option StorageField) where
  value := some migrationField
  test | some ⟨"migrationRepBalances",5,none,some (.mapping .address (.mapping .uint256
      (.struct [.packedScalar 0 32 false .uint256,.mapping .uint256 (.scalar .uint256)]))),false,0,32,false⟩ => true | _ => false
  sound s h := by split at h <;> simp_all [migrationField,migrationLayout,wordBytes]
theorem snapshotRegistered : model.core.context.storageField? "childUniverseTheoreticalSupplySnapshotsAttoRep"=some snapshotField := snapshotShape.sound _ (by native_decide)
theorem migrationRegistered : model.core.context.storageField? "migrationRepBalances"=some migrationField := migrationShape.sound _ (by native_decide)
structure Layout (c : Context) : Prop where
  snapshots : c.storageField? "childUniverseTheoreticalSupplySnapshotsAttoRep"=some snapshotField
  migration : c.storageField? "migrationRepBalances"=some migrationField

theorem currentLayout (c : Context) (fields : c.storageFields=model.core.context.storageFields) : Layout c := by
  constructor
  · change c.storageFields.find? _=_
    rw [fields]
    exact snapshotRegistered
  · change c.storageFields.find? _=_
    rw [fields]
    exact migrationRegistered

def snapshotSlot (uid : Nat) := mappingStorageSlot 3 (Shared.norm uid)
def migrationRoot (owner uid : Nat) := mappingStorageSlot (mappingStorageSlot 5 (Shared.norm owner)) (Shared.norm uid)
def migrationSlot (owner uid : Nat) := normWord (Shared.norm (migrationRoot owner uid)+0)

theorem writeSnapshot (c : Context) (r : Runtime) (uid value : Nat) (fit : value<R) (layout : Layout c) :
    r.storeStorageIndexWithDeepClear c "childUniverseTheoreticalSupplySnapshotsAttoRep" (.word uid) (.word value)=
      .ok {r with state:=r.state.storeSlot (snapshotSlot uid) value} := by
  have mat : r.storageMaterializedValue (.word value)=.ok (.word value) := by
    simp [Runtime.storageMaterializedValue,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel]
  have key : mappingStorageSlotForKey 3 .uint256 (.word uid)=.ok (snapshotSlot uid) := by
    simp [snapshotSlot,mappingStorageSlotForKey,coerceMappingKeyWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,Bind.bind,Except.bind]
  unfold Runtime.storeStorageIndexWithDeepClear
  rw [layout.snapshots]
  simp only [snapshotField,mat,key,Bind.bind,Except.bind]
  change Except.ok {r with state:=r.state.storeSlot (snapshotSlot uid) (Shared.norm value)}=_
  rw [show Shared.norm value=value from Nat.mod_eq_of_lt fit]

theorem migrationResolution (c : Context) (r : Runtime) (owner uid : Nat) (layout : Layout c) :
    r.resolveStorageBasePath c (.field "migrationRepBalances") [.word owner,.word uid,.word 0]=
      .ok (migrationSlot owner uid,.packedScalar 0 32 false .uint256) := by
  have anchor : r.storageBaseAnchor c (.field "migrationRepBalances") [.word owner,.word uid,.word 0]=
      .ok (5,migrationLayout) := by
    simp [Runtime.storageBaseAnchor,layout.migration,migrationField,migrationLayout,Bind.bind,Except.bind,Pure.pure,Except.pure]
  simp only [Runtime.resolveStorageBasePath,anchor,Bind.bind,Except.bind]
  norm_num [State.resolveStoragePathSlot,mappingStorageSlotForKey,Value.expectWord,
    migrationLayout,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayout.cursorStep,
    migrationRoot,migrationSlot,coerceMappingKeyWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
    StorageLayouts.fieldOffsetAndLayoutFrom?,StorageLayoutCursor.align,Shared.norm,Shared.wordModulus,
    EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind]

theorem replaceFull (old value : Nat) (fit : value<R) : wordReplaceBitRange 0 256 old value=value := by
  have N : Shared.norm old%R=Shared.norm old := Nat.mod_eq_of_lt (Nat.mod_lt _ (by decide))
  have V : Shared.norm value=value := Nat.mod_eq_of_lt fit
  unfold wordReplaceBitRange
  change Shared.norm (Shared.norm old-(Shared.norm old/1%R)*1+(Shared.norm value%R)*1)=value
  rw [Nat.div_one,Nat.mul_one,Nat.mul_one,N,V,Nat.mod_eq_of_lt fit,Nat.sub_self,Nat.zero_add,V]

theorem writeMigration (c : Context) (r : Runtime) (owner uid value : Nat) (fit : value<R) (layout : Layout c) :
    r.storeStorageBasePathWithDeepClear c (.field "migrationRepBalances") [.word owner,.word uid,.word 0] (.word value)=
      .ok {r with state:=r.state.storeSlot (migrationSlot owner uid) value} := by
  have mat : r.storageMaterializedValue (.word value)=.ok (.word value) := by
    simp [Runtime.storageMaterializedValue,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel]
  rw [Runtime.storeStorageBasePathWithDeepClear,mat]
  dsimp only
  rw [migrationResolution c r owner uid layout]
  simp [State.storeStorageLayoutAtWithDeepClear,State.storeStorageLayoutAtWithDeepClearFuelMode,
    StorageLayout.clearDepth,State.storeStorageLayoutAt,coerceStorageWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
    show Shared.norm value=value from Nat.mod_eq_of_lt fit,replaceFull _ value fit,
    Bind.bind,Except.bind]
#print axioms writeSnapshot
#print axioms writeMigration
end Uni03
