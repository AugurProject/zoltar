import Trading38Models
import Trading38AuthScopes
import Inv39BalanceSlots
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Auth
open Inv39
abbrev nonceSlot (owner : Nat) := mappingStorageSlot 5 (Shared.norm owner)
def nonceField : StorageField :=
  {name:="nonces",slot:=5,layout? := some (.mapping .address (.scalar .uint256))}
def NonceLayout (c : Context) := c.storageField? "nonces"=some nonceField
private def matchesNonce : Option StorageField → Bool
  | some ⟨"nonces",5,none,some (.mapping .address (.scalar .uint256)),false,0,32,false⟩ => true
  | _ => false
private theorem nonceSound (field) (ok : matchesNonce field) : field=some nonceField := by
  unfold matchesNonce at ok
  split at ok <;> first | rfl | contradiction
set_option maxHeartbeats 3000000 in
theorem currentNonceLayout : NonceLayout pairModel.core.context :=
  nonceSound _ (by native_decide)
private theorem nonceMappingKey (account : Nat) :
    mappingStorageSlotForKey 5 .address (.word account)=.ok (nonceSlot account) := by
  simp [nonceSlot,mappingStorageSlotForKey,coerceMappingKeyWordAs,Value.forceAbiLazy,Source.Ty.coerceValue?,
    Value.asStorageWord?,Bind.bind,Except.bind]

theorem readNonce (c : Context) (r : Runtime) (account : Nat) (layout : NonceLayout c) :
    r.loadStorageIndex c "nonces" (.word account)=.ok (.word (r.state.loadSlot (nonceSlot account))) := by
  unfold Runtime.loadStorageIndex
  rw [layout]
  simp only [Bind.bind,Except.bind,nonceField,nonceMappingKey]
  simp [State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,loadStorageWordAs,Source.Ty.storageValueFromWord?]

theorem writeNonce (c : Context) (r : Runtime) (account value : Nat) (layout : NonceLayout c) :
    r.storeStorageIndexWithDeepClear c "nonces" (.word account) (.word value)=
      .ok {r with state:=r.state.storeSlot (nonceSlot account) (Shared.norm value)} := by
  have mat : r.storageMaterializedValue (.word value)=.ok (.word value) := by
    simp [Runtime.storageMaterializedValue,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel]
  unfold Runtime.storeStorageIndexWithDeepClear
  rw [layout]
  simp only [Bind.bind,Except.bind,nonceField,mat,nonceMappingKey]
  change Except.ok {r with state:=r.state.storeSlot (nonceSlot account) (Shared.norm value)}=_
  rfl

end Trading38.Auth
