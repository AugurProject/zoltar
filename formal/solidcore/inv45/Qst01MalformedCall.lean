import Qst01MalformedRun
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.MalformedPublic

def publicEntry (c : Context) (before : State) (q answer : Nat) : Runtime :=
  {MainPublic.publicEntry c before q answer with
    locals:=[[("questionId",.word q),("answer",.word answer),("malformed",.word 0)]]}

theorem initialFrame (q answer : Nat) : fn.initialFrame? [.word q,.word answer]=
    some [("questionId",.word q),("answer",.word answer),("malformed",.word 0)] := by
  obtain ⟨_,_,_,ps,rs⟩ := metadata
  simp [FunctionDef.initialFrame?,FunctionDef.returnDefaultBindings,ps,rs,BindingDecl.bindArgs?,
    BindingDecl.bindArg?,BindingDecl.defaultBinding,Ty.coerceValue?,Ty.defaultValue]

theorem normalResult (before : State) (after : Runtime) (m : Nat) (boolean : m=0 ∨ m=1)
    (look : after.lookupLocal? "malformed"=some (.word m)) :
    fn.callBodyResult before (.normal after)=
      .returned {after.state with constructorOutput? := none,rawReturnData? := none} [.word m] := by
  obtain ⟨_,_,_,_,rs⟩ := metadata
  rcases boolean with h|h <;> subst m <;>
    simp [FunctionDef.callBodyResult,FunctionDef.collectReturns,collectReturnBindings,
      collectReturnBindings.collect,rs,look,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
      Ty.coerceValue?,Value.untagFixedBytes,Bind.bind,Except.bind,wordEq]

theorem functionCall (fuel : Nat) (c : Context) (before : State) (q answer m : Nat) (after : Runtime)
    (zeroValue : c.value=0) (boolean : m=0 ∨ m=1)
    (body : Stmt.eval fuel model.core.table c (publicEntry c before q answer) fn.body=pure (.normal after))
    (look : after.lookupLocal? "malformed"=some (.word m)) :
    fn.call fuel model.core.table c before [.word q,.word answer]=some (pure
      (.returned {after.state with constructorOutput? := none,rawReturnData? := none} [.word m])) := by
  have accepts : fn.acceptsValue c.value=true := by
    obtain ⟨_,_,pay,_,_⟩ := metadata
    simp [FunctionDef.acceptsValue,pay,zeroValue,wordEq]
  unfold FunctionDef.call FunctionDef.evalBodyEntry
  rw [accepts]
  simp only [ite_true,initialFrame]
  change some (Functor.map (fn.callBodyResult before)
    (Stmt.eval fuel model.core.table c (publicEntry c before q answer) fn.body))=_
  rw [body]
  change some (pure (fn.callBodyResult before (.normal after)) : SolI CallResult)=_
  rw [normalResult before after m boolean look]

theorem selectorDispatch : model.core.findFunctionBySelector? 0x29d637e6=some fn := by
  let p := fun (f : FunctionDef) => match f.selector? with | some x => wordEq x 0x29d637e6 | none => false
  let q := fun (f : FunctionDef) => f.name=="isMalformedAnswerOption"
  have checked : model.core.functions.all (fun f => p f==q f)=true := by native_decide
  have same : ∀ f ∈ model.core.functions,p f=q f := by
    simpa only [beq_iff_eq] using (List.all_eq_true.mp checked)
  have congruent (xs : List FunctionDef) (h : ∀ f ∈ xs,p f=q f) : xs.find? p=xs.find? q := by
    induction xs with
    | nil => rfl
    | cons f fs ih =>
      simp only [List.find?_cons]
      rw [h f (by simp)]
      split
      · rfl
      · exact ih (fun x hx => h x (by simp [hx]))
  change model.core.functions.find? p=some fn
  rw [congruent _ same]
  exact (Option.some_get present).symm

theorem selectorCall (fuel : Nat) (c : Context) (before : State) (q answer m : Nat) (after : Runtime)
    (zeroValue : c.value=0) (boolean : m=0 ∨ m=1)
    (body : Stmt.eval fuel model.core.table c (publicEntry c before q answer) fn.body=pure (.normal after))
    (look : after.lookupLocal? "malformed"=some (.word m)) :
    model.callTargetWithContextTree fuel (.selector 0x29d637e6) c before [.word q,.word answer]=
      some (pure (.returned {after.state with constructorOutput? := none,rawReturnData? := none} [.word m])) := by
  unfold TypeCheck.CheckedContract.callTargetWithContextTree Contract.resolveCallFunction?
  simp only [selectorDispatch]
  exact functionCall fuel c before q answer m after zeroValue boolean body look
#print axioms normalResult
#print axioms selectorCall
end Inv45.MalformedPublic
