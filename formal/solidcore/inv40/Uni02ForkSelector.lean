import Uni02PublicForkDenied
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni02

theorem forkSelectorFound : Uni04.model.core.findFunctionBySelector? selector=some fn := by
  let p := fun (f : FunctionDef) => match f.selector? with | some x => wordEq x selector | none => false
  let q := fun (f : FunctionDef) => f.name=="forkUniverse"
  have checked : Uni04.model.core.functions.all (fun f => p f==q f)=true := by native_decide
  have same : ∀ f∈Uni04.model.core.functions,p f=q f := by
    simpa only [beq_iff_eq] using (List.all_eq_true.mp checked)
  have congruent (xs : List FunctionDef) (h : ∀ f∈xs,p f=q f) : xs.find? p=xs.find? q := by
    induction xs with
    | nil => rfl
    | cons f fs ih =>
      simp only [List.find?_cons]
      rw [h f (by simp)]
      split
      · rfl
      · exact ih (fun x hx=>h x (by simp [hx]))
  change Uni04.model.core.functions.find? p=some fn
  rw [congruent _ same]
  exact functionFound

private theorem forkNameResolved (args : List Source.Value) (frame : Source.Frame)
    (fit : fn.initialFrame? args=some frame) :
    Uni04.model.core.resolveCallFunction? (.name "forkUniverse") args=some fn := by
  obtain ⟨ok,before,after,parts,skip⟩ := List.find?_eq_some_iff_append.mp functionFound
  apply List.find?_eq_some_iff_append.mpr
  exact ⟨by simp [ok,fit],before,after,parts,by intro other mem;have absent:=skip other mem;simp_all⟩

/-- The actual public selector has the same complete rejection as named dispatch. -/
theorem publicForkSelectorDenied (c : Context) (s : State) (uid question maximum : Nat)
    (fields : c.storageFields=Uni04.model.core.context.storageFields) (noValue : c.value=0)
    (uidFit : uid<2^248) (questionFit : question<R) (maximumFit : maximum<R)
    (positive : 0<forkTimeAt s uid) :
    TypeCheck.CheckedContract.callTargetWithContext? 5000 Uni04.model (.selector selector) c s
      [.word uid,.word question,.word maximum]=some (.reverted s (.error "Universe already forked")) := by
  have denied := publicForkDenied c s uid question maximum fields noValue uidFit questionFit maximumFit positive
  have resolveSelector : Uni04.model.core.resolveCallFunction? (.selector selector) [.word uid,.word question,.word maximum]=some fn := forkSelectorFound
  unfold TypeCheck.CheckedContract.callTargetWithContext? at denied ⊢
  rw [forkNameResolved _ _ (forkInitialFrame uid question maximum)] at denied
  rw [resolveSelector]
  exact denied

/-- Every incoming call-value branch rejects a subsequent fork attempt. The
    accepted-value branch evaluates the guard; a rejected value rolls back early. -/
theorem publicForkSelectorDeniedAnyValue (c : Context) (s : State) (uid question maximum : Nat)
    (fields : c.storageFields=Uni04.model.core.context.storageFields)
    (uidFit : uid<2^248) (questionFit : question<R) (maximumFit : maximum<R)
    (positive : 0<forkTimeAt s uid) :
    ∃ err,TypeCheck.CheckedContract.callTargetWithContext? 5000 Uni04.model (.selector selector) c s
      [.word uid,.word question,.word maximum]=some (.reverted s err) := by
  let r := CheckedWordCall.initial c s
  obtain ⟨rest,sourceBody⟩ := sourcePrefix
  obtain ⟨q,failed⟩ := forkProgramRejected 4995 c r rest uid question maximum (forkTimeAt s uid)
    uidFit questionFit maximumFit positive (forkTimeFits s uid) fields rfl
  have actualBody : Source.Stmt.eval 5000 Uni04.model.core.table c (forkEntry r uid question maximum) fn.body=
      pure (.reverted q (.error "Universe already forked")) := by
    rw [sourceBody]
    exact failed
  have resolveSelector : Uni04.model.core.resolveCallFunction? (.selector selector) [.word uid,.word question,.word maximum]=some fn := forkSelectorFound
  have entryAccepted (allowed : fn.acceptsValue c.value=true) :
      fn.evalBodyEntry 5000 Uni04.model.core.table c s [.word uid,.word question,.word maximum]=
        some (Source.Stmt.eval 5000 Uni04.model.core.table c (forkEntry r uid question maximum) fn.body) := by
    unfold FunctionDef.evalBodyEntry
    rw [ite_eq_left allowed,forkInitialFrame]
    rfl
  unfold TypeCheck.CheckedContract.callTargetWithContext?
  rw [resolveSelector]
  change ∃ err,fn.call? 5000 Uni04.model.core.table c s [.word uid,.word question,.word maximum]=some (.reverted s err)
  unfold FunctionDef.call? FunctionDef.call
  cases accepted : fn.acceptsValue c.value with
  | false =>
    refine ⟨.empty,?_⟩
    unfold FunctionDef.evalBodyEntry
    rw [accepted]
    rfl
  | true =>
    refine ⟨.error "Universe already forked",?_⟩
    rw [entryAccepted accepted,actualBody]
    rfl
end Uni02
