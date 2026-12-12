import Uni03ForkAccountingEvent
open SolidCore.Solidity.Source
namespace Uni03

def eventArgs : List Expr := [.caller,.var "universeId",.var "questionId",.env .blockTimestamp,
  .var "forkThresholdAttoRep",.var "migrationRepBalanceAttoRep",.var "theoreticalSupplyAttoRep"]
def eventValues (c : Context) (uid question threshold migration supply : Nat) : List Value :=
  [.word c.sender,.word uid,.word question,.word (SolidCore.Solidity.Shared.norm c.blockEnv.timestamp),
    .word threshold,.word migration,.word supply]

theorem eventArgsRead (c : Context) (r : Runtime) (uid question threshold migration supply : Nat)
    (U : r.lookupLocal? "universeId"=some (.word uid))
    (Q : r.lookupLocal? "questionId"=some (.word question))
    (T : r.lookupLocal? "forkThresholdAttoRep"=some (.word threshold))
    (M : r.lookupLocal? "migrationRepBalanceAttoRep"=some (.word migration))
    (S : r.lookupLocal? "theoreticalSupplyAttoRep"=some (.word supply)) :
    Expr.evalList c r [.var "questionId",.var "universeId",.caller,.env .blockTimestamp,
      .var "forkThresholdAttoRep",.var "migrationRepBalanceAttoRep",.var "theoreticalSupplyAttoRep"]=
      pure ([.word question,.word uid,.word c.sender,.word (SolidCore.Solidity.Shared.norm c.blockEnv.timestamp),
        .word threshold,.word migration,.word supply],r) := by
  have ib {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl
  have caller (n : Nat) : Expr.evalFuel (n+1) c r .caller=pure (.word c.sender,r) := rfl
  have timestamp (n : Nat) : Expr.evalFuel (n+1) c r (.env .blockTimestamp)=
      pure (.word (SolidCore.Solidity.Shared.norm c.blockEnv.timestamp),r) := rfl
  change Expr.evalListFuel 15 c r _=_
  simp only [Expr.evalListFuel,Inv32Guards.readWord _ _ _ _ _ Q,Inv32Guards.readWord _ _ _ _ _ U,
    Inv32Guards.readWord _ _ _ _ _ T,Inv32Guards.readWord _ _ _ _ _ M,Inv32Guards.readWord _ _ _ _ _ S,
    caller,timestamp,ib]

theorem emitForkStatement (fuel : Nat) (c : Context) (r post : Runtime) (uid question threshold migration supply : Nat)
    (U : r.lookupLocal? "universeId"=some (.word uid))
    (Q : r.lookupLocal? "questionId"=some (.word question))
    (T : r.lookupLocal? "forkThresholdAttoRep"=some (.word threshold))
    (M : r.lookupLocal? "migrationRepBalanceAttoRep"=some (.word migration))
    (S : r.lookupLocal? "theoreticalSupplyAttoRep"=some (.word supply))
    (decl : c.eventDecl? "UniverseForked"=some forkEvent)
    (emitted : r.emitEvent c "UniverseForked" (eventValues c uid question threshold migration supply)=.ok post) :
    Stmt.eval (fuel+1) model.core.table c r (.emitEvent "UniverseForked" eventArgs)=pure (.normal post) := by
  rw [Stmt.eval]
  dsimp only
  rw [decl]
  have args := eventArgsRead c r uid question threshold migration supply U Q T M S
  change (do
    match ← (Expr.evalList c r [.var "questionId",.var "universeId",.caller,.env .blockTimestamp,
      .var "forkThresholdAttoRep",.var "migrationRepBalanceAttoRep",.var "theoreticalSupplyAttoRep"]).caught with
    | .ok (vs,next) =>
      match next.materializeForValueUseList c ((List.range 7).filterMap fun i =>
        (([2,1,0,3,4,5,6].zip vs).find? (fun p => p.1 == i)).map Prod.snd) with
      | .ok vals =>
        match next.emitEvent c "UniverseForked" vals with
        | .ok updated => pure (Result.normal updated)
        | .error err => pure (Result.reverted r err)
      | .error err => pure (Result.reverted r err)
    | .error err => pure (Result.reverted r err) : SolI Result)=_
  rw [args]
  have mat : r.materializeForValueUseList c (eventValues c uid question threshold migration supply)=
      .ok (eventValues c uid question threshold migration supply) := by
    simp [eventValues,Runtime.materializeForValueUseList,Runtime.materializeForValueUse,Runtime.materializeForValueUseFuel,Bind.bind,Except.bind]
  change (match r.materializeForValueUseList c (eventValues c uid question threshold migration supply) with
    | .ok vals => match r.emitEvent c "UniverseForked" vals with
      | .ok updated => (pure (Result.normal updated) : SolI Result)
      | .error err => pure (Result.reverted r err)
    | .error err => pure (Result.reverted r err))=_
  rw [mat]
  change (match r.emitEvent c "UniverseForked" (eventValues c uid question threshold migration supply) with
    | .ok updated => (pure (Result.normal updated) : SolI Result)
    | .error err => pure (Result.reverted r err))=_
  rw [emitted]

theorem eventPreserves (c : Context) (r post : Runtime) (values : List Value)
    (emitted : r.emitEvent c "UniverseForked" values=.ok post) :
    post.state.storage=r.state.storage ∧ post.locals=r.locals := by
  unfold Runtime.emitEvent at emitted
  dsimp only at emitted
  split at emitted
  · injection emitted with same;subst post;exact ⟨rfl,rfl⟩
  · contradiction

#print axioms emitForkStatement
end Uni03
