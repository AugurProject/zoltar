import Qst01ScalarNameProved
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.CategoricalName
open Public Bytes

def labelSlot (q i : Nat) := dynamicArrayStorageSlot (labelsSlot q) i

theorem labelResolution (c : Context) (r : Runtime) (q i count : Nat)
    (fields : c.storageFields=model.core.storageFields) (I : i<R) (C : count<R) (inside : i<count)
    (stored : r.state.loadSlot (labelsSlot q)=count) :
    r.resolveStorageBasePath c (.field "outcomeLabels") [.word q,.word i]=.ok (labelSlot q i,.string) := by
  have anchor : r.storageBaseAnchor c (.field "outcomeLabels") [.word q,.word i]=
      .ok (1,.mapping .uint256 (.dynamicArray .string)) := by
    simp [Runtime.storageBaseAnchor,(registered c fields).1,labelsField,Bind.bind,Except.bind,Pure.pure,Except.pure]
  have normI : Shared.norm i=i := Nat.mod_eq_of_lt I
  have normC : Shared.norm count=count := Nat.mod_eq_of_lt C
  have no : ¬count≤i := Nat.not_le_of_gt inside
  change r.state.loadSlot (mappingStorageSlot 1 (Shared.norm q))=count at stored
  simp [Runtime.resolveStorageBasePath,anchor,State.resolveStoragePathSlot,mappingStorageSlotForKey,
    Value.expectWord,coerceMappingKeyWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
    labelsSlot,stored,normI,normC,no,dynamicArrayLayoutStorageSlotAndLayout?,
    StorageLayout.arrayElementOffsetAndLayout?,StorageLayout.slotSpan,labelSlot,dynamicArrayStorageSlot,
    Bind.bind,Except.bind]

theorem labelStorage (c : Context) (r : Runtime) (q i count : Nat) (bs : List Nat)
    (fields : c.storageFields=model.core.storageFields) (I : i<R) (C : count<R) (inside : i<count)
    (stored : r.state.loadSlot (labelsSlot q)=count)
    (bytes : r.state.loadStorageBytesAt (labelSlot q i)=.ok bs) :
    r.loadStorageBasePath c (.field "outcomeLabels") [.word q,.word i]=.ok (.bytes bs) := by
  rw [Runtime.loadStorageBasePath,labelResolution c r q i count fields I C inside stored]
  simp [State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,bytes,
    Bind.bind,Except.bind]

def answerIndex := MulDiv.twice (Expr_binary BinaryOp_sub (wvar "answer") (num 1))
def labelExpr := index MainPublic.labelsP answerIndex

theorem indexReads (c : Context) (r : Runtime) (a : Nat) (A : a<R) (positive : 0<a)
    (look : r.lookupLocal? "answer"=some (.word a)) : Inv40.Reads c r answerIndex.value (a-1) := by
  have sub := Inv08.ReleaseQuote.binary (MulDiv.wordVar c r "answer" a A look)
    (Inv08.Authority.literal c r 1 (by decide)) .sub (by intro h;cases h) (by intro h;cases h)
    (Inv32QuoteExpr.subWord c.checked a 1 A (by decide) positive)
  exact Inv08.Authority.double sub (lt_of_le_of_lt (Nat.sub_le ..) A)

theorem labelEval (c : Context) (r : Runtime) (q a : Nat) (bs : List Nat) (A : a<R) (positive : 0<a)
    (qLook : r.lookupLocal? "questionId"=some (.word q))
    (aLook : r.lookupLocal? "answer"=some (.word a))
    (load : r.loadStorageBasePath c (.field "outcomeLabels") [.word q,.word (a-1)]=.ok (.bytes bs)) :
    Expr.eval c r labelExpr.value=pure (.bytes bs,r) := by
  have read := indexReads c r a A positive aLook
  unfold Expr.eval
  change Expr.evalFuel 11 c r (.index (.storageRead .element "outcomeLabels" [.var "questionId"]) answerIndex.value)=_
  rw [Expr.evalFuel]
  simp only [Expr.hasStorageRoot,ite_true]
  rw [Expr.resolveLValueFuel,Inv32Guards.readWord _ _ _ _ _ qLook]
  simp only [Inv08.Authority.bindPure,ResolvedLValue.asStoragePath?]
  rw [read _ (by decide)]
  simp only [Inv08.Authority.bindPure]
  change (do let value ← liftM (r.loadStorageBasePath c (.field "outcomeLabels") [.word q,.word (a-1)])
             pure (value,r) : SolI (Value × Runtime))=_
  rw [load]
  rfl
  intros;rename_i impossible;cases impossible
#print axioms labelStorage
#print axioms labelEval
end Inv45.CategoricalName
