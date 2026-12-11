import Inv08MainFundingHeader
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

theorem neRead (c : Context) (a b : Nat) (af : a<R) (bf : b<R) :
    Source.BinaryOp.apply c.checked .ne (.word a) (.word b)=.ok (.word (if a=b then 0 else 1)) := by
  change (Except.ok (ε:=RevertData) (Value.word (boolWord (!wordEq a b))))=_
  by_cases eqn : a=b <;> simp [wordEq,boolWord,show Shared.norm a=a from Nat.mod_eq_of_lt af,
    show Shared.norm b=b from Nat.mod_eq_of_lt bf,eqn]

theorem differentRead (c : Context) (r : Runtime) (e : Record) (tm : Nat)
    (mem : Snapshot r e) (ef : e.ending<2^48) (tf : tm<2^48)
    (found : r.lookupLocal? "end"=some (.word tm)) :
    Inv40.Reads c r different.value (if e.ending=tm then 0 else 1) := by
  have left := MainFundingMemory.clean48 (memoryMember c r e 0 e.ending mem (by decide) rfl) ef
  exact MainFundingMemory.binary left (MainExpiry.local48 c r "end" tm tf found)
    (by change 0<2;decide) .ne (by intro h;cases h) (by intro h;cases h)
    (neRead c _ _ (lt_trans ef (by decide)) (lt_trans tf (by decide)))

theorem incrementRead (c : Context) (r : Runtime) (base : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (fit : latestAt r.state base+1<2^48) :
    Expr.eval c r (.incDec .add false (some (.uint 48)) (memberP 1).value)=
      pure (.word (latestAt r.state base+1),{r with state:=countState r.state base (latestAt r.state base+1)}) := by
  let place := ResolvedLValue.storageSlotPath base scheduleLayout [.word 1]
  let id := latestAt r.state base+1
  have read : place.read c r=.ok (.word (latestAt r.state base)) :=
    MainRelease.readAt c r base 1 _ (loadLatest c r base)
  have write : place.write c r (.word id)=.ok {r with state:=countState r.state base id} :=
    writeCount c r base id fit
  have applied := Inv40.addWords c.checked (latestAt r.state base) 1 (lt_trans fit (by decide))
  have cleanup : (ValueCleanup.uint 48).apply c.checked (.word id)=.ok (.word id) :=
    MainExpiry.cleanValue c.checked id fit
  have done : place.applyIncDecCleanup c r .add false (.uint 48)=
      .ok (.word id,{r with state:=countState r.state base id}) := by
    unfold ResolvedLValue.applyIncDecCleanup
    rw [read]
    simp only [Bind.bind,Except.bind,Value.oneLike?]
    rw [applied]
    dsimp only
    rw [cleanup]
    dsimp only
    rw [write]
    rfl
  change Expr.evalFuel 5 c r (.incDec .add false (some (.uint 48)) (.index (.var "schedule") (.word 1)))=_
  rw [Expr.evalFuel,RefResolution.member c r "schedule" base scheduleLayout 1 (by decide) pointer 4 (by decide)]
  simp only [pb]
  change (liftM (place.applyIncDecCleanup c r .add false (.uint 48)) : SolI (Value × Runtime))=_
  rw [done]
  rfl

theorem incrementRuns (n : Nat) (table : FunctionTable) (c : Context) (r : Runtime) (base : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (fit : latestAt r.state base+1<2^48) :
    Stmt.eval (n+1) table c r increment.value=
      pure (.normal {r with state:=countState r.state base (latestAt r.state base+1)}) := by
  change Stmt.eval (n+1) table c r (.exprStmt (.incDec .add false (some (.uint 48)) (memberP 1).value))=_
  rw [Stmt.eval]
  dsimp only
  rw [incrementRead c r base pointer fit]
  rfl

def afterCount (state : State) (base tm : Nat) (previous : Record) :=
  if previous.ending=tm then state else countState state base (latestAt state base+1)

theorem appendRuns (n : Nat) (c : Context) (r : Runtime) (base tm : Nat) (previous : Record)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (mem : Snapshot r previous) (ef : previous.ending<2^48) (tf : tm<2^48)
    (found : r.lookupLocal? "end"=some (.word tm))
    (fit : previous.ending≠tm → latestAt r.state base+1<2^48) :
    Stmt.eval (n+2) model.core.table c r appendId.value=
      pure (.normal {r with state:=afterCount r.state base tm previous}) := by
  have condition := differentRead c r previous tm mem ef tf found
  by_cases same : previous.ending=tm
  · rw [ite_eq_left same] at condition
    have selected := Inv32Blocks.branch (n+1) model.core.table c r different.value increment.value .skip false
      (condition _ (Nat.le_succ _))
    simp only [Bool.false_eq_true,ite_false] at selected
    have done := selected.trans (by rw [Stmt.eval])
    change Stmt.eval (n+2) model.core.table c r appendId.value=pure (.normal r) at done
    have unchanged : {r with state:=afterCount r.state base tm previous}=r := by
      simp only [afterCount,ite_eq_left same]
    rw [unchanged]
    exact done
  · rw [ite_eq_right same] at condition
    have selected := Inv32Blocks.branch (n+1) model.core.table c r different.value increment.value .skip true
      (condition _ (Nat.le_succ _))
    change Stmt.eval (n+2) model.core.table c r appendId.value=
      Stmt.eval (n+1) model.core.table c r increment.value at selected
    simpa only [afterCount,ite_eq_right same] using
      selected.trans (incrementRuns n model.core.table c r base pointer (fit same))

end Inv08.MainFunding
