import Uni03ForkAccountingEmit
import Uni03LocalWords
open SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Uni03

theorem declareReads (r : Runtime) (name query : String) (value : Value) :
    (r.declareLocal name value).lookupLocal? query=if query=name then some value else r.lookupLocal? query := by
  by_cases same : query=name
  · subst query
    cases h : r.locals <;> simp [Runtime.declareLocal,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?,h]
  · cases h : r.locals <;> simp [Runtime.declareLocal,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?,h,same,Ne.symm same]

theorem creditStatement (fuel : Nat) (c : Context) (r : Runtime) (threshold d : Nat)
    (T : threshold<R) (D : d<R) (positive : 0<d)
    (look : r.lookupLocal? "forkThresholdAttoRep"=some (.word threshold))
    (stored : r.loadImmutableField c "forkBurnDivisor"=pure (.word d)) :
    Stmt.eval (fuel+1) model.core.table c r (decl "migrationRepBalanceAttoRep" (Option_some creditExpr)).value=
      pure (.normal (r.declareLocal "migrationRepBalanceAttoRep" (.word (credit threshold d)))) := by
  have read : Expr.eval c r creditExpr.value=pure (.word (credit threshold d),r) := by
    change Expr.evalFuel (creditExpr.value.orderFuel+1) c r creditExpr.value=_
    exact creditRead c r threshold d T D positive look stored _ (Nat.le_succ _)
  change Stmt.eval _ _ _ _ (.varDecl .uint256 "migrationRepBalanceAttoRep" (some creditExpr.value))=_
  rw [Stmt.eval]
  dsimp only
  rw [read]
  rfl

theorem accountingSuffix (fuel : Nat) (c : Context) (r : Runtime) (uid question supply threshold d : Nat)
    (U : uid<2^248) (S : supply<R) (enough : threshold≤supply) (D : d<R) (minimum : 5≤d)
    (layout : Layout c) (eventDecl : c.eventDecl? "UniverseForked"=some forkEvent) (ownerFits : abiAddressFits c.sender)
    (uidLook : r.lookupLocal? "universeId"=some (.word uid))
    (questionLook : r.lookupLocal? "questionId"=some (.word question))
    (supplyLook : r.lookupLocal? "theoreticalSupplyAttoRep"=some (.word supply))
    (thresholdLook : r.lookupLocal? "forkThresholdAttoRep"=some (.word threshold))
    (stored : r.loadImmutableField c "forkBurnDivisor"=pure (.word d)) :
    ∃ post, Stmt.evalList (fuel+1) model.core.table c r tail=pure (.normal post) ∧
      post.state.storage=((r.state.storeSlot (snapshotSlot uid) (snapshot supply threshold d)).storeSlot
        (migrationSlot c.sender uid) (credit threshold d)).storage ∧
      post.lookupLocal? "theoreticalSupplyAttoRep"=some (.word (supply-threshold)) ∧
      post.lookupLocal? "migrationRepBalanceAttoRep"=some (.word (credit threshold d)) ∧
      snapshot supply threshold d=supply-haircut threshold d ∧
      4*threshold≤5*credit threshold d := by
  have T : threshold<R := lt_of_le_of_lt enough S
  obtain ⟨afterLower,assigned,localsOnly,reads⟩ := Uni03.LocalWords.wordEdit r "theoreticalSupplyAttoRep" supply (supply-threshold) supplyLook
  obtain ⟨locals,lowerEq⟩ := localsOnly
  have lowerState : afterLower.state=r.state := by rw [lowerEq]
  have lowerImmutable : afterLower.loadImmutableField c "forkBurnDivisor"=pure (.word d) := by
    simpa only [Runtime.loadImmutableField,lowerState] using stored
  have lowerT : afterLower.lookupLocal? "forkThresholdAttoRep"=some (.word threshold) := by simpa [reads] using thresholdLook
  have lowerU : afterLower.lookupLocal? "universeId"=some (.word uid) := by simpa [reads] using uidLook
  have lowerQ : afterLower.lookupLocal? "questionId"=some (.word question) := by simpa [reads] using questionLook
  have lowerS : afterLower.lookupLocal? "theoreticalSupplyAttoRep"=some (.word (supply-threshold)) := by simp only [reads,ite_true]
  let afterCredit := afterLower.declareLocal "migrationRepBalanceAttoRep" (.word (credit threshold d))
  have creditU : afterCredit.lookupLocal? "universeId"=some (.word uid) := by simpa [afterCredit,declareReads] using lowerU
  have creditQ : afterCredit.lookupLocal? "questionId"=some (.word question) := by simpa [afterCredit,declareReads] using lowerQ
  have creditT : afterCredit.lookupLocal? "forkThresholdAttoRep"=some (.word threshold) := by simpa [afterCredit,declareReads] using lowerT
  have creditS : afterCredit.lookupLocal? "theoreticalSupplyAttoRep"=some (.word (supply-threshold)) := by simpa [afterCredit,declareReads] using lowerS
  have creditM : afterCredit.lookupLocal? "migrationRepBalanceAttoRep"=some (.word (credit threshold d)) := by simp [afterCredit,declareReads]
  let afterSnapshot := {afterCredit with state:=afterCredit.state.storeSlot (snapshotSlot uid) (snapshot supply threshold d)}
  let afterMigration := {afterSnapshot with state:=afterSnapshot.state.storeSlot (migrationSlot c.sender uid) (credit threshold d)}
  have migrationU : afterMigration.lookupLocal? "universeId"=some (.word uid) := creditU
  have migrationQ : afterMigration.lookupLocal? "questionId"=some (.word question) := creditQ
  have migrationT : afterMigration.lookupLocal? "forkThresholdAttoRep"=some (.word threshold) := creditT
  have migrationS : afterMigration.lookupLocal? "theoreticalSupplyAttoRep"=some (.word (supply-threshold)) := creditS
  have migrationM : afterMigration.lookupLocal? "migrationRepBalanceAttoRep"=some (.word (credit threshold d)) := creditM
  obtain ⟨post,emitted⟩ := emitForkSuccess c afterMigration uid question (SolidCore.Solidity.Shared.norm c.blockEnv.timestamp)
    threshold (credit threshold d) (supply-threshold) ownerFits eventDecl
  have lower := lowerStatement fuel c r afterLower supply threshold S enough supplyLook thresholdLook assigned
  have declare := creditStatement fuel c afterLower threshold d T D (by omega) lowerT lowerImmutable
  have snapshots := snapshotStatement fuel c afterCredit uid supply threshold d U S enough layout creditU creditS creditM
  have migration := migrationStatement fuel c afterSnapshot uid threshold d U T layout creditU creditM
  have event := emitForkStatement fuel c afterMigration post uid question threshold (credit threshold d) (supply-threshold)
    migrationU migrationQ migrationT migrationM migrationS eventDecl emitted
  dsimp only [snapshotTarget,afterCredit] at snapshots
  dsimp only [migrationTarget,afterSnapshot,afterCredit] at migration
  dsimp only [eventArgs,afterMigration,afterSnapshot,afterCredit] at event
  have run : Stmt.evalList (fuel+1) model.core.table c r tail=pure (.normal post) := by
    have shape := source
    change Stmt.block tail=Stmt.block _ at shape
    have steps := Stmt.block.inj shape
    rw [steps]
    have ib {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl
    simp only [Stmt.evalList,lower,declare,snapshots,migration,event,ib]
  obtain ⟨storage,localFrame⟩ := eventPreserves c afterMigration post _ emitted
  refine ⟨post,run,?_,?_,?_,snapshotExact supply threshold d enough,retainedFourFifths threshold d minimum⟩
  · rw [storage]
    change ((afterLower.state.storeSlot _ _).storeSlot _ _).storage=_
    rw [lowerState]
  · change LocalEnv.lookup? post.locals _=_
    rw [localFrame]
    exact migrationS
  · change LocalEnv.lookup? post.locals _=_
    rw [localFrame]
    exact migrationM

#print axioms accountingSuffix
end Uni03
