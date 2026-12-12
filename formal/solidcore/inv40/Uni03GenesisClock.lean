import Uni03GenesisCompound
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni03.Genesis

theorem loadClock (c : Context) (r : Runtime) (time : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (read : wordBitRange 0 256 (r.state.loadSlot (Uni02.universeSlot 0))=time) :
    r.loadStorageBasePath c (.field "universes") [.word 0,.word 0]=.ok (.word time) := by
  have anchor : r.storageBaseAnchor c (.field "universes") [.word 0,.word 0]=
      .ok (0,.mapping .uint256 Uni02.universeLayout) := by
    simp [Runtime.storageBaseAnchor,Uni02.registered c fields,Uni02.universeField,Bind.bind,Except.bind,Pure.pure,Except.pure]
  have key : mappingStorageSlotForKey 0 .uint256 (.word 0)=.ok (Uni02.universeSlot 0) := by
    simp [mappingStorageSlotForKey,coerceMappingKeyWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,Uni02.universeSlot,Shared.norm,Bind.bind,Except.bind]
  have path : r.resolveStorageBasePath c (.field "universes") [.word 0,.word 0]=
      r.resolveStorageBasePath c (.slot (Uni02.universeSlot 0) Uni02.universeLayout) [.word 0] := by
    have slotAnchor : r.storageBaseAnchor c (.slot (Uni02.universeSlot 0) Uni02.universeLayout) [.word 0]=
        .ok (Uni02.universeSlot 0,Uni02.universeLayout) := rfl
    simp only [Runtime.resolveStorageBasePath,anchor,slotAnchor,Bind.bind,Except.bind]
    rw [State.resolveStoragePathSlot,key]
    dsimp only [Bind.bind,Except.bind]
  unfold Runtime.loadStorageBasePath
  rw [path]
  exact Uni02.loadForkTime c r 0 time read

theorem clockRead (c : Context) (r : Runtime) (time : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (read : wordBitRange 0 256 (r.state.loadSlot (Uni02.universeSlot 0))=time) :
    Inv40.Reads c r forkTime.value time := by
  have base (n : Nat) : Expr.resolveLValueFuel (n+2) c r (.storageIndex "universes" (.word 0))=
      pure (ResolvedLValue.storageIndex "universes" (.word 0),r) := by
    rw [Expr.resolveLValueFuel.eq_def]
    rfl
  intro fuel enough
  change 6≤fuel at enough
  obtain ⟨n,rfl⟩ := Nat.exists_eq_add_of_le enough
  rw [Nat.add_comm]
  change Expr.evalFuel (n+6) c r (.index (.storageIndex "universes" (.word 0)) (.word 0))=_
  rw [Expr.evalFuel]
  simp only [Expr.hasStorageRoot,Expr.hasStorageRefRoot,Bool.false_eq_true,ite_false,ite_true]
  rw [base (n+3)]
  change (do let value ← liftM (r.loadStorageBasePath c (.field "universes") [.word 0,.word 0])
             pure (value,r) : SolI (Value × Runtime))=_
  rw [loadClock c r time fields read]
  rfl
  intro name impossible
  cases impossible

#print axioms clockRead
end Uni03.Genesis
