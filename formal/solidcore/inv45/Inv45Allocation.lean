import Inv45ByteStore
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.Bytes
/-- Runtime `r` after allocating a memory cell holding `bs` at the next memory index. -/
def allocate (r : Runtime) (bs : List Nat) : Runtime :=
  {r with
    memory:=r.memory.insertLoop r.nextMemory (.bytes bs)
    nextMemory:=r.nextMemory+1
    nextMemoryByte:=r.nextMemoryByte+(Value.bytes bs).memoryAllocationBytes}
/-- The memory value `v` dereferences in `r` to the byte string `bs`. -/
def ReadsBytes (r : Runtime) (v : Value) (bs : List Nat) := r.derefMemoryValue v=.ok (.bytes bs)
/-- Runtime `s` keeps the persistent state of `r` and every memory cell `r` had allocated. -/
structure Retains (r s : Runtime) : Prop where
  /-- The persistent state is unchanged. -/
  state : s.state=r.state
  /-- The memory allocation counter does not decrease. -/
  next : r.nextMemory≤s.nextMemory
  /-- Every cell allocated in `r` has the same contents in `s`. -/
  memory : ∀id, id<r.nextMemory → s.loadMemory? id=r.loadMemory? id
theorem unchanged (r : Runtime) : Retains r r := ⟨rfl,le_rfl,fun _ _=>rfl⟩
theorem trans {r s t : Runtime} (X : Retains r s) (Y : Retains s t) : Retains r t :=
  ⟨Y.state.trans X.state,le_trans X.next Y.next,fun i h=>(Y.memory i (lt_of_lt_of_le h X.next)).trans (X.memory _ h)⟩
theorem allocated (r : Runtime) (bs : List Nat) : Retains r (allocate r bs) := by
  refine ⟨rfl,Nat.le_succ _,?_⟩
  intro i less;exact elsewhere r r.nextMemory i bs (Nat.ne_of_lt less)
theorem newBytesChecked (c : Context) (r : Runtime) (name : String) (size : Nat) (digit : r.lookupLocal? name=some (.word size))
    (small : size≤78) (cap : c.checkMemoryAllocation size=.ok size) :
    Expr.eval c r (Decimal.allocBytes name).value=pure (.bytes (List.replicate size 0),r) := by
  have word : size<R := lt_of_le_of_lt small (by decide)
  have norm : Shared.norm size=size := Nat.mod_eq_of_lt word
  have expect : (Value.word size).expectWord=.ok size := congrArg (Except.ok (ε:=RevertData)) norm
  change Expr.evalFuel 3 c r (.newBytes (.var name))=_
  rw [Expr.evalFuel,Inv32Guards.readWord _ _ _ _ _ digit]
  simp only [Inv08.Authority.bindPure,Inv08.Authority.liftPure,expect,cap]
theorem allocateBytesChecked (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (dest lengthName : String) (size : Nat)
    (digits : r.lookupLocal? lengthName=some (.word size)) (small : size≤78) (cap : c.checkMemoryAllocation size=.ok size) :
    Stmt.eval (n+1) t c r (Decimal.mem dest (Option_some (Decimal.allocBytes lengthName))).value =
      pure (.normal ((allocate r (List.replicate size 0)).declareLocal dest (.memoryRef r.nextMemory))) := by
  let bs : List Nat := List.replicate size 0
  have expr := newBytesChecked c r _ _ digits small cap
  have ref : Expr.memoryRefOrValue c r (Decimal.allocBytes lengthName).value=pure (none,some (.bytes bs),r) := by
    change Expr.memoryRefOrValueFuel 4 c r (.newBytes (.var lengthName))=_
    rw [Expr.memoryRefOrValueFuel.eq_def];dsimp only
    change Expr.evalFuel 3 c r (.newBytes (.var lengthName))=_ at expr
    rw [expr];rfl
  have declared : r.declareMemoryLocal .bytesCalldata dest (.bytes bs)=some ((allocate r bs).declareLocal dest (.memoryRef r.nextMemory)) := by
    simp only [Runtime.declareMemoryLocal,Ty.coerceValue?,Runtime.allocMemory,allocate];rfl
  change Stmt.eval (n+1) t c r (.memoryVarDecl .bytesCalldata dest (some (Decimal.allocBytes lengthName).value))=_
  rw [Stmt.eval];dsimp only;rw [ref]
  change (match r.declareMemoryLocal .bytesCalldata dest (.bytes bs) with
    | some updated=>(pure (.normal updated) : SolI Result)
    | none=>pure (.reverted r RevertData.typeMismatch))=_
  rw [declared]

private theorem allocationCheck (c : Context) (size : Nat) (small : size ≤ 78)
    (cap : c.memoryAllocationLimit? = none) : c.checkMemoryAllocation size = .ok size := by
  have norm : Shared.norm size = size := Nat.mod_eq_of_lt (lt_of_le_of_lt small (by decide : 78 < R))
  simp [Context.checkMemoryAllocation, norm, cap, show ¬ size > 0xffffffffffffffff by omega]

theorem newBytes (c : Context) (r : Runtime) (name : String) (size : Nat) (digit : r.lookupLocal? name=some (.word size))
    (small : size≤78) (cap : c.memoryAllocationLimit?=none) :
    Expr.eval c r (Decimal.allocBytes name).value=pure (.bytes (List.replicate size 0),r) :=
  newBytesChecked c r name size digit small (allocationCheck c size small cap)
theorem allocateBytes (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (dest lengthName : String) (size : Nat)
    (digits : r.lookupLocal? lengthName=some (.word size)) (small : size≤78) (cap : c.memoryAllocationLimit?=none) :
    Stmt.eval (n+1) t c r (Decimal.mem dest (Option_some (Decimal.allocBytes lengthName))).value =
      pure (.normal ((allocate r (List.replicate size 0)).declareLocal dest (.memoryRef r.nextMemory))) :=
  allocateBytesChecked n t c r dest lengthName size digits small (allocationCheck c size small cap)
theorem buffer (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (size : Nat)
    (digits : r.lookupLocal? "digits"=some (.word size)) (small : size≤78) (cap : c.memoryAllocationLimit?=none) :
    Stmt.eval (n+1) t c r (Decimal.mem "buffer" (Option_some (Decimal.allocBytes "digits"))).value =
      pure (.normal ((allocate r (List.replicate size 0)).declareLocal "buffer" (.memoryRef r.nextMemory))) :=
  allocateBytes n t c r "buffer" "digits" size digits small cap
end Inv45.Bytes
