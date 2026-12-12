import Rep039BurnEventInput
open SolidCore.Solidity.Source
namespace Rep039.Burn
open Inv39

theorem eventEncoded (addr val supply : Nat) (fit : abiAddressFits addr) :
    ∃ event,eventDecl.encodeFields? [.word addr,.word val,.word supply]=some event := by
  have addrTopic : ∃ topic,abiEventTopic? .address (.word addr)=some topic := by
    simp [abiEventTopic?,Ty.isHashedEventIndexed,abiStaticBytes?,fit]
  have data : ∃ bytes,abiEncodeValues? [.uint256,.uint256] [.word val,.word supply]=some bytes := by
    simp [abiEncodeValues?,Ty.staticAbiHeadWords?,Ty.listAbiHeadWords?,Ty.abiHeadWords?,abiEncodeValuesAux?,Ty.isDynamicAbi,abiEncodeStaticValue?,abiStaticBytes?]
  obtain ⟨topic,T⟩ := addrTopic
  obtain ⟨bytes,D⟩ := data
  simp [eventDecl,eventFields,EventDecl.encodeFields?,EventDecl.encodeFields?.encode,T,D,Bind.bind,Option.bind]

theorem logSuccess (c : Context) (r : Runtime) (addr val : Nat) (fit : abiAddressFits addr)
    (events : c.eventDecls=model.core.context.eventDecls) :
    ∃ post,r.emitEvent c "Burn" (eventValues r.state addr val)=.ok post := by
  obtain ⟨event,encoded⟩ := eventEncoded addr val (WordField.stored r.state theoretical) fit
  simp [Runtime.emitEvent,Value.untagFixedBytes,currentEvent c events,eventValues,encoded,eventDecl,eventFields,Bind.bind,Option.bind] at *

theorem emitResult (fuel : Nat) (c : Context) (r : Runtime) (addr val : Nat)
    (account : r.lookupLocal? "account"=some (.word addr)) (qty : r.lookupLocal? "valueAttoRep"=some (.word val))
    (fields : c.storageFields=model.core.context.storageFields) (events : c.eventDecls=model.core.context.eventDecls) :
    Stmt.eval (fuel+1) model.core.table c r logged.value=
      pure (match r.emitEvent c "Burn" (eventValues r.state addr val) with
        | .ok post => Result.normal post | .error err => Result.reverted r err) := by
  change Stmt.eval _ _ _ _ (.emitEvent "Burn" eventArgs)=_
  rw [Stmt.eval]
  dsimp only
  rw [currentEvent c events]
  change (do
    match ← (Expr.evalList c r eventArgs).caught with
    | .ok (vs,next) =>
      match next.materializeForValueUseList c ((List.range 3).filterMap fun i =>
        (([0,1,2].zip vs).find? (fun p => p.1 == i)).map Prod.snd) with
      | .ok vals => match next.emitEvent c "Burn" vals with
        | .ok post => pure (Result.normal post)
        | .error err => pure (Result.reverted r err)
      | .error err => pure (Result.reverted r err)
    | .error err => pure (Result.reverted r err) : SolI Result)=_
  rw [eventArgsRead c r addr val fields account qty]
  have mat : r.materializeForValueUseList c (eventValues r.state addr val)=.ok (eventValues r.state addr val) := by
    simp [eventValues,Runtime.materializeForValueUseList,Runtime.materializeForValueUse,Runtime.materializeForValueUseFuel,Bind.bind,Except.bind]
  change (match r.materializeForValueUseList c (eventValues r.state addr val) with
    | .ok vals => match r.emitEvent c "Burn" vals with
      | .ok post => (pure (Result.normal post) : SolI Result)
      | .error err => pure (Result.reverted r err)
    | .error err => pure (Result.reverted r err))=_
  rw [mat]
  dsimp only
  cases r.emitEvent c "Burn" (eventValues r.state addr val) <;> rfl

theorem emitRun (fuel : Nat) (c : Context) (r : Runtime) (addr val : Nat)
    (account : r.lookupLocal? "account"=some (.word addr)) (qty : r.lookupLocal? "valueAttoRep"=some (.word val))
    (fit : abiAddressFits addr) (fields : c.storageFields=model.core.context.storageFields)
    (events : c.eventDecls=model.core.context.eventDecls) :
    ∃ post,Stmt.eval (fuel+1) model.core.table c r logged.value=pure (.normal post) ∧
      post.locals=r.locals ∧ post.state.storage=r.state.storage := by
  obtain ⟨post,emitted⟩ := logSuccess c r addr val fit events
  obtain ⟨storage,locals⟩ := Inv39.logPreservesStorage c r post "Burn" (eventValues r.state addr val) emitted
  refine ⟨post,?_,locals,storage⟩
  rw [emitResult fuel c r addr val account qty fields events,emitted]

#print axioms emitRun
end Rep039.Burn
