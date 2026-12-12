import Inv08MainFundingStore
import Inv08MainFundingMemory
import Inv08MainFundingGuards
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

theorem previousResolve (n : Nat) (c : Context) (r : Runtime) (base : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base)) :
    Expr.resolveLValueFuel (n+5) c r previousExpr.value=
      pure (.storageSlotPath base scheduleLayout [.word 5,.word (latestAt r.state base)],r) := by
  have latest := MainExpiry.cleaned
    (RefReads.member c r "schedule" base scheduleLayout 1 _ (by decide) pointer (loadLatest c r base))
    (fieldFits r.state base).1
  change Expr.resolveLValueFuel (n+5) c r
    (.index (.index (.var "schedule") (.word 5)) (.castOp .uintCleanup 48 (.index (.var "schedule") (.word 1))))=_
  rw [Expr.resolveLValueFuel,RefResolution.member c r "schedule" base scheduleLayout 5 (by decide) pointer
    (n+4) (by omega)]
  simp only [pb]
  rw [latest (n+4) (by change 4≤n+4;omega)]
  rfl

theorem previousReadRecord (n : Nat) (c : Context) (r : Runtime) (base : Nat) (e : Record)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (seen : priorRecord r.state base (latestAt r.state base)=e) :
    Expr.evalFuel (n+6) c r previousExpr.value=
      pure (.tuple e.words,r) := by
  have lookup : r.lookupStorageBase? "schedule"=some (.slot base scheduleLayout) := by
    simp [Runtime.lookupStorageBase?,pointer,scheduleRef]
  change Expr.evalFuel (n+6) c r
    (.index (.index (.var "schedule") (.word 5)) (.castOp .uintCleanup 48 (.index (.var "schedule") (.word 1))))=_
  rw [Expr.evalFuel]
  simp only [Expr.hasStorageRoot,Expr.hasStorageRefRoot,lookup,Option.isSome_some,Bool.false_eq_true,ite_false,ite_true]
  have resolved := previousResolve n c r base pointer
  change Expr.resolveLValueFuel (n+5) c r
    (.index (.index (.var "schedule") (.word 5)) (.castOp .uintCleanup 48 (.index (.var "schedule") (.word 1))))=
      pure (.storageSlotPath base scheduleLayout [.word 5,.word (latestAt r.state base)],r) at resolved
  rw [resolved]
  have loaded := loadRecord c r base (latestAt r.state base) (lt_trans (fieldFits _ _).1 (by decide))
  rw [seen] at loaded
  change (do let value ← liftM ((ResolvedLValue.storageSlotPath base scheduleLayout
    [.word 5,.word (latestAt r.state base)]).read c r);pure (value,r) : SolI (Source.Value × Runtime))=_
  have content : (ResolvedLValue.storageSlotPath base scheduleLayout [.word 5,.word (latestAt r.state base)]).read c r=
      .ok (.tuple e.words) := by
    simp [ResolvedLValue.read,ResolvedLValue.readRaw,loaded,Bind.bind,Except.bind,Runtime.derefMemoryValue]
  rw [content]
  rfl
  intro name impossible
  cases impossible

theorem previousSetupRecord (n : Nat) (c : Context) (r : Runtime) (base : Nat) (e : Record)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (seen : priorRecord r.state base (latestAt r.state base)=e) :
    Stmt.eval (n+1) model.core.table c r previous.value=
      pure (.normal (snapshot r e)) := by
  have lookup : r.lookupStorageBase? "schedule"=some (.slot base scheduleLayout) := by
    simp [Runtime.lookupStorageBase?,pointer,scheduleRef]
  have ref : Expr.memoryRefOrValue c r previousExpr.value=pure (none,some (.tuple e.words),r) := by
    change Expr.memoryRefOrValueFuel 10 c r previousExpr.value=_
    change Expr.memoryRefOrValueFuel 10 c r
      (.index (.index (.var "schedule") (.word 5)) (.castOp .uintCleanup 48 (.index (.var "schedule") (.word 1))))=_
    rw [Expr.memoryRefOrValueFuel]
    simp only [Expr.hasStorageRoot,Expr.hasStorageRefRoot,lookup,Option.isSome_some,Bool.or_true,ite_true]
    have evaluated := previousReadRecord 3 c r base e pointer seen
    change Expr.evalFuel 9 c r
      (.index (.index (.var "schedule") (.word 5)) (.castOp .uintCleanup 48 (.index (.var "schedule") (.word 1))))=
        pure (.tuple e.words,r) at evaluated
    rw [evaluated]
    rfl
  change Stmt.eval _ _ _ _ (.memoryVarDecl tupleTy "previous" (some previousExpr.value))=_
  rw [Stmt.eval]
  dsimp only
  rw [ref]
  change (match r.declareMemoryLocal tupleTy "previous" (.tuple e.words) with
    | some next => (pure (.normal next) : SolI Result)
    | none => pure (.reverted r RevertData.typeMismatch))=_
  have assign : r.declareMemoryLocal tupleTy "previous" (.tuple e.words)=some (snapshot r e) := by
    simp [Runtime.declareMemoryLocal,tupleTy,Ty.coerceValue?,Ty.coerceTupleValues?,Record.words,
      Runtime.memoryStoredValue,Runtime.memoryStoredValues,Value.isMemoryObject,Bind.bind,Option.bind]
    rfl
  rw [assign]

theorem previousSetup (n : Nat) (c : Context) (r : Runtime) (base : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base)) :
    Stmt.eval (n+1) model.core.table c r previous.value=
      pure (.normal (snapshot r (priorRecord r.state base (latestAt r.state base)))) :=
  previousSetupRecord n c r base _ pointer rfl

theorem memoryMember (c : Context) (r : Runtime) (e : Record) (i value : Nat) (h : Snapshot r e)
    (fit : i<R) (item : listGet? e.words i=some (.word value)) :
    MainFundingMemory.Reads c r (prior i).value value := by
  obtain ⟨id,found,load⟩ := h.pointer
  exact MainFundingMemory.fromMemory c r "previous" id i value e.words found load fit item

end Inv08.MainFunding
