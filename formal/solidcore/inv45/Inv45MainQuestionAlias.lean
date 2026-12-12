import Inv45MainPublicShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.MainPublic
open Public
set_option maxHeartbeats 4000000
set_option maxRecDepth 4096

def questionRef (q : Nat) := Value.storageSlotRef (questionSlot q) questionLayout

theorem bindQuestion (c : Context) (r : Runtime) (q : Nat)
    (fields : c.storageFields=model.core.storageFields) :
    r.bindStorageRef c (.field "questions") [.word q]=.ok (questionRef q) := by
  have anchor : r.storageBaseAnchor c (.field "questions") [.word q]=
      .ok (2,.mapping .uint256 questionLayout) := by
    simp [Runtime.storageBaseAnchor,(registered c fields).2,questionField,Bind.bind,Except.bind,Pure.pure,Except.pure]
  simp only [Runtime.bindStorageRef,Runtime.resolveStorageBasePath,anchor,Bind.bind,Except.bind]
  simp [State.resolveStoragePathSlot,mappingStorageSlotForKey,questionRef,questionSlot,
    Shared.norm,Shared.wordModulus,EvmYul.UInt256.size,Bind.bind,Except.bind,
    coerceMappingKeyWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?]

theorem aliasRun (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (q : Nat)
    (fields : c.storageFields=model.core.storageFields) (look : r.lookupLocal? "questionId"=some (.word q)) :
    Stmt.eval (fuel+1) t c r aliasQuestion.value=pure (.normal (r.declareLocal "question" (questionRef q))) := by
  change Stmt.eval _ _ _ _ (.storageAliasPath "question" "questions" [.var "questionId"])=_
  rw [Stmt.eval]
  dsimp only
  have args : Expr.evalList c r [.var "questionId"]=pure ([.word q],r) := by
    change Expr.evalListFuel 2 c r [.var "questionId"]=_
    rw [Expr.evalListFuel,Inv32Guards.readWord _ _ _ _ _ look]
    rfl
  rw [args]
  change (match r.bindStorageRef c (.field "questions") [.word q] with
    | .ok ref => (pure (.normal (r.declareLocal "question" ref)) : SolI Result)
    | .error e => pure (.reverted r e))=_
  rw [bindQuestion c r q fields]

theorem aliasResolution (c : Context) (r : Runtime) (q : Nat) :
    r.resolveStorageBasePath c (.slot (questionSlot q) questionLayout) [.word 4]=
      .ok (questionMemberSlot q 2,.packedScalar 12 15 false .uint256) ∧
    r.resolveStorageBasePath c (.slot (questionSlot q) questionLayout) [.word 5]=
      .ok (questionMemberSlot q 3,.packedScalar 0 32 true .int256) ∧
    r.resolveStorageBasePath c (.slot (questionSlot q) questionLayout) [.word 6]=
      .ok (questionMemberSlot q 4,.packedScalar 0 32 true .int256) ∧
    r.resolveStorageBasePath c (.slot (questionSlot q) questionLayout) [.word 7]=
      .ok (questionMemberSlot q 5,.string) := by
  simp only [Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,Bind.bind,Except.bind]
  norm_num [State.resolveStoragePathSlot,Value.expectWord,questionLayout,
    structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayout.cursorStep,
    questionMemberSlot,Shared.norm,Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind,
    coerceMappingKeyWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
    StorageLayouts.fieldOffsetAndLayoutFrom?,StorageLayoutCursor.align]

theorem aliasReadback (c : Context) (r : Runtime) (q n : Nat) (lo hi : Int) (unit : List Nat)
    (ticks : wordBitRange 96 120 (r.state.loadSlot (questionMemberSlot q 2))=n)
    (low : wordBitRange 0 256 (r.state.loadSlot (questionMemberSlot q 3))=Signed.word lo)
    (high : wordBitRange 0 256 (r.state.loadSlot (questionMemberSlot q 4))=Signed.word hi)
    (bytes : r.state.loadStorageBytesAt (questionMemberSlot q 5)=.ok unit) :
    r.loadStorageBasePath c (.slot (questionSlot q) questionLayout) [.word 4]=.ok (.word n) ∧
    r.loadStorageBasePath c (.slot (questionSlot q) questionLayout) [.word 5]=.ok (.int (Signed.word lo)) ∧
    r.loadStorageBasePath c (.slot (questionSlot q) questionLayout) [.word 6]=.ok (.int (Signed.word hi)) ∧
    r.loadStorageBasePath c (.slot (questionSlot q) questionLayout) [.word 7]=.ok (.bytes unit) := by
  obtain ⟨a,b,d,e⟩ := aliasResolution c r q
  simp only [Runtime.loadStorageBasePath,a,b,d,e,Bind.bind,Except.bind]
  simp [State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,
    packedStorageValueFromWord?,Ty.storageValueFromWord?,wordBytes,ticks,low,high,bytes,Bind.bind,Except.bind]

theorem aliasMemberEval (c : Context) (r : Runtime) (q i : Nat) (v : Value) (I : i<R)
    (look : r.lookupLocal? "question"=some (questionRef q))
    (load : r.loadStorageBasePath c (.slot (questionSlot q) questionLayout) [.word i]=.ok v)
    (plain : r.derefMemoryValue v=.ok v) :
    Expr.eval c r (questionMemberP i).value=pure (v,r) := by
  have base : r.lookupStorageBase? "question"=some (.slot (questionSlot q) questionLayout) := by
    simp [Runtime.lookupStorageBase?,look,questionRef]
  change Expr.evalFuel 4 c r (.index (.var "question") (.word i))=_
  rw [Expr.evalFuel]
  simp only [Expr.hasStorageRoot,Expr.hasStorageRefRoot,base,Option.isSome_some,Bool.false_eq_true,ite_false,ite_true]
  rw [Expr.resolveLValueFuel,Expr.resolveLValueFuel,base]
  simp only [Inv08.Authority.bindPure]
  rw [Expr.evalFuel,show normWord i=i from Nat.mod_eq_of_lt I]
  change (do let value ← liftM ((ResolvedLValue.storageSlotPath (questionSlot q) questionLayout [.word i]).read c r)
             pure (value,r) : SolI (Value × Runtime))=_
  simp only [ResolvedLValue.read,ResolvedLValue.readRaw,load,Bind.bind,Except.bind,plain]
  rfl

#print axioms bindQuestion
#print axioms aliasMemberEval
end Inv45.MainPublic
