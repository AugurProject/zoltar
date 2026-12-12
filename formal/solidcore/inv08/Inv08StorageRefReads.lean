import Inv08ReleaseQuote
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.RefReads
private theorem bindOk {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

theorem member (c : Context) (r : Runtime) (name : String) (base : Nat) (layout : StorageLayout) (i value : Nat) (I : i<R)
    (pointer : r.lookupLocal? name=some (.storageSlotRef base layout))
    (load : r.loadStorageBasePath c (.slot base layout) [.word i]=.ok (.word value)) :
    Inv40.Reads c r (.index (.var name) (.word i)) value := by
  have baseLookup : r.lookupStorageBase? name=some (.slot base layout) := by
    simp [Runtime.lookupStorageBase?,pointer]
  intro fuel enough
  change 3≤fuel at enough
  obtain ⟨n,rfl⟩ := Nat.exists_eq_add_of_le enough
  rw [Nat.add_comm]
  rw [Expr.evalFuel]
  simp only [Expr.hasStorageRoot,Expr.hasStorageRefRoot,baseLookup,Option.isSome_some,Bool.false_eq_true,ite_false,ite_true]
  rw [Expr.resolveLValueFuel,Expr.resolveLValueFuel,baseLookup]
  simp only [bindOk]
  rw [Expr.evalFuel,show normWord i=i from Nat.mod_eq_of_lt I]
  change (do let v ← liftM ((ResolvedLValue.storageSlotPath base layout [.word i]).read c r)
             pure (v,r) : SolI (Value × Runtime))=_
  simp only [ResolvedLValue.read,ResolvedLValue.readRaw,load,Bind.bind,Except.bind]
  rfl

theorem mappedMember (c : Context) (r : Runtime) (name : String) (base : Nat)
    (layout : StorageLayout) (idExpr : Expr) (id field value : Nat) (fieldFit : field<R)
    (pointer : r.lookupLocal? name=some (.storageSlotRef base layout))
    (idRead : Inv40.Reads c r idExpr id)
    (load : r.loadStorageBasePath c (.slot base layout) [.word 5,.word id,.word field]=.ok (.word value)) :
    Inv40.Reads c r (.index (.index (.index (.var name) (.word 5)) idExpr) (.word field)) value := by
  have baseLookup : r.lookupStorageBase? name=some (.slot base layout) := by
    simp [Runtime.lookupStorageBase?,pointer]
  intro fuel enough
  have enough : idExpr.orderFuel+6≤fuel := by
    simp only [Expr.orderFuel] at enough
    omega
  obtain ⟨n,rfl⟩ := Nat.exists_eq_add_of_le enough
  rw [Nat.add_comm,←Nat.add_assoc]
  rw [Expr.evalFuel]
  simp only [Expr.hasStorageRoot,Expr.hasStorageRefRoot,baseLookup,Option.isSome_some,Bool.false_eq_true,ite_false,ite_true]
  rw [Expr.resolveLValueFuel,Expr.resolveLValueFuel,Expr.resolveLValueFuel,Expr.resolveLValueFuel,baseLookup]
  simp only [bindOk]
  rw [Expr.evalFuel]
  simp only [bindOk]
  rw [idRead _ (by omega)]
  simp only [bindOk]
  rw [Expr.evalFuel,show normWord field=field from Nat.mod_eq_of_lt fieldFit]
  simp only [bindOk]
  change (do let v ← liftM ((ResolvedLValue.storageSlotPath base layout [.word 5,.word id,.word field]).read c r)
             pure (v,r) : SolI (Value × Runtime))=_
  simp only [ResolvedLValue.read,ResolvedLValue.readRaw,load,Bind.bind,Except.bind]
  rfl
  intros;rename_i impossible;cases impossible

end Inv08.RefReads
