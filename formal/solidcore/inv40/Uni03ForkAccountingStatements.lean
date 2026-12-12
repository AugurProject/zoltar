import Uni03ForkAccountingStorage
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Uni03

def snapshotTarget : Source.LValue := .storageIndex "childUniverseTheoreticalSupplySnapshotsAttoRep" (Uni04.u248 "universeId").value
def migrationTarget : Source.LValue := .index (.index (.storageIndex "migrationRepBalances" .caller)
  (Uni04.u248 "universeId").value) (.word 0)

theorem uidRead (c : Context) (r : Runtime) (uid : Nat) (U : uid<2^248)
    (look : r.lookupLocal? "universeId"=some (.word uid)) : Inv40.Reads c r (Uni04.u248 "universeId").value uid := by
  intro fuel enough
  change 2≤fuel at enough
  cases fuel with
  | zero => omega
  | succ fuel =>
    cases fuel with
    | zero => omega
    | succ fuel =>
      rw [show (Uni04.u248 "universeId").value=Source.Expr.castOp .uintCleanup 248 (.var "universeId") from rfl,Expr.evalFuel,
        Inv32Guards.readWord _ _ _ _ _ look]
      change (do let value ← liftM (uintCleanup? c.checked 248 (.word uid));pure (value,r) : SolI (Value × Runtime))=_
      rw [Uni04.cleanup248 c.checked uid U]
      rfl

theorem snapshotResolve (c : Context) (r : Runtime) (uid : Nat) (U : uid<2^248)
    (look : r.lookupLocal? "universeId"=some (.word uid)) :
    snapshotTarget.resolveWithRuntime c r=pure (.storageIndex "childUniverseTheoreticalSupplySnapshotsAttoRep" (.word uid),r) := by
  change Expr.resolveLValueFuel 5 c r (.storageIndex "childUniverseTheoreticalSupplySnapshotsAttoRep" (Uni04.u248 "universeId").value)=_
  rw [Expr.resolveLValueFuel.eq_def]
  dsimp only [Expr.storageIndex]
  rw [uidRead c r uid U look _ (by decide)]
  rfl

theorem migrationResolve (c : Context) (r : Runtime) (uid : Nat) (U : uid<2^248)
    (look : r.lookupLocal? "universeId"=some (.word uid)) :
    migrationTarget.resolveWithRuntime c r=pure (.storagePath "migrationRepBalances" [.word c.sender,.word uid,.word 0],r) := by
  have base : Expr.resolveLValueFuel 7 c r (.storageIndex "migrationRepBalances" .caller)=
      pure (ResolvedLValue.storageIndex "migrationRepBalances" (.word c.sender),r) := by
    rw [Expr.resolveLValueFuel.eq_def]
    rfl
  have middle : Expr.resolveLValueFuel 8 c r (.index (.storageIndex "migrationRepBalances" .caller)
      (Uni04.u248 "universeId").value)=pure (ResolvedLValue.storagePath "migrationRepBalances" [.word c.sender,.word uid],r) := by
    rw [Expr.resolveLValueFuel.eq_def]
    dsimp only
    rw [base]
    change (do let pair ← Expr.evalFuel 7 c r (Uni04.u248 "universeId").value
               pure (ResolvedLValue.storagePath "migrationRepBalances" [.word c.sender,pair.1],pair.2) : SolI (ResolvedLValue × Runtime))=_
    rw [uidRead c r uid U look _ (by decide)]
    rfl
  change Expr.resolveLValueFuel 9 c r (.index (.index (.storageIndex "migrationRepBalances" .caller)
    (Uni04.u248 "universeId").value) (.word 0))=_
  rw [Expr.resolveLValueFuel.eq_def]
  dsimp only
  rw [middle]
  rfl

theorem assignClean (fuel : Nat) (c : Context) (r next : Runtime) (target : Source.LValue) (destination : ResolvedLValue)
    (expr : Source.Expr) (value : Nat)
    (noMemory : target.wantsMemoryRefRhs r=false)
    (read : Expr.eval c r (.castOp .uintCleanup 256 expr)=pure (.word value,r))
    (resolve : target.resolveWithRuntime c r=pure (destination,r))
    (write : destination.write c r (.word value)=.ok next) :
    Stmt.eval (fuel+1) model.core.table c r (.assign target (.castOp .uintCleanup 256 expr))=pure (.normal next) := by
  rw [Stmt.eval]
  dsimp only
  rw [noMemory]
  simp only [Bool.false_eq_true,ite_false,read]
  change (do match ← (target.resolveWithRuntime c r).caught with
    | .ok (place,rt) => match place.write c rt (.word value) with
      | .ok updated => pure (Result.normal updated)
      | .error err => pure (Result.reverted r err)
    | .error err => pure (Result.reverted r err))=_
  rw [resolve]
  change (match destination.write c r (.word value) with
    | .ok updated => (pure (Result.normal updated) : SolI Result)
    | .error err => pure (Result.reverted r err))=_
  rw [write]

theorem snapshotStatement (fuel : Nat) (c : Context) (r : Runtime) (uid supply threshold d : Nat)
    (U : uid<2^248) (S : supply<R) (enough : threshold≤supply) (layout : Layout c)
    (uidLook : r.lookupLocal? "universeId"=some (.word uid))
    (supplyLook : r.lookupLocal? "theoreticalSupplyAttoRep"=some (.word (supply-threshold)))
    (creditLook : r.lookupLocal? "migrationRepBalanceAttoRep"=some (.word (credit threshold d))) :
    Stmt.eval (fuel+1) model.core.table c r (.assign snapshotTarget snapshotExpr.value)=
      pure (.normal {r with state:=r.state.storeSlot (snapshotSlot uid) (snapshot supply threshold d)}) := by
  have read : Expr.eval c r snapshotExpr.value=pure (.word (snapshot supply threshold d),r) := by
    change Expr.evalFuel (snapshotExpr.value.orderFuel+1) c r snapshotExpr.value=_
    exact snapshotRead c r supply threshold d S enough supplyLook creditLook _ (Nat.le_succ _)
  apply assignClean _ _ _ _ _ _ _ _ rfl read (snapshotResolve c r uid U uidLook)
  simpa only [ResolvedLValue.write] using writeSnapshot c r uid (snapshot supply threshold d) (snapshotFits supply threshold d S enough) layout

theorem migrationStatement (fuel : Nat) (c : Context) (r : Runtime) (uid threshold d : Nat)
    (U : uid<2^248) (T : threshold<R) (layout : Layout c)
    (uidLook : r.lookupLocal? "universeId"=some (.word uid))
    (creditLook : r.lookupLocal? "migrationRepBalanceAttoRep"=some (.word (credit threshold d))) :
    Stmt.eval (fuel+1) model.core.table c r (.assign migrationTarget (wvar "migrationRepBalanceAttoRep").value)=
      pure (.normal {r with state:=r.state.storeSlot (migrationSlot c.sender uid) (credit threshold d)}) := by
  have read : Expr.eval c r (wvar "migrationRepBalanceAttoRep").value=pure (.word (credit threshold d),r) := by
    change Expr.evalFuel ((wvar "migrationRepBalanceAttoRep").value.orderFuel+1) c r (wvar "migrationRepBalanceAttoRep").value=_
    exact wordRead c r "migrationRepBalanceAttoRep" (credit threshold d) (creditFits threshold d T) creditLook _ (Nat.le_succ _)
  apply assignClean _ _ _ _ _ _ _ _ rfl read (migrationResolve c r uid U uidLook)
  simpa only [ResolvedLValue.write,Runtime.storeStoragePathWithDeepClear] using
    writeMigration c r c.sender uid (credit threshold d) (creditFits threshold d T) layout
#print axioms snapshotStatement
#print axioms migrationStatement
end Uni03
