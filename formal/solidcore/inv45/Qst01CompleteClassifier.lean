import Qst01CategoricalRun
import Qst01MalformedSelectors
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.MalformedPublic
open Public

theorem explicitResult (before : State) (after : Runtime) (m : Nat) (boolean : m=0 ∨ m=1) :
    fn.callBodyResult before (.returned after [.word m])=
      .returned {after.state with constructorOutput? := none,rawReturnData? := none} [.word m] := by
  obtain ⟨_,_,_,_,rs⟩ := metadata
  rcases boolean with h|h <;> subst m <;>
    simp [FunctionDef.callBodyResult,FunctionDef.coerceReturnValues,coerceReturnBindings,
      coerceReturnBindings.coerce,rs,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
      Ty.coerceValue?,Value.untagFixedBytes,Bind.bind,Except.bind,wordEq]

theorem explicitCall (fuel : Nat) (c : Context) (before : State) (q answer m : Nat) (after : Runtime)
    (zeroValue : c.value=0) (boolean : m=0 ∨ m=1)
    (body : Stmt.eval fuel model.core.table c (publicEntry c before q answer) fn.body=
      pure (.returned after [.word m])) :
    model.callTargetWithContextTree fuel (.selector 0x29d637e6) c before [.word q,.word answer]=
      some (pure (.returned {after.state with constructorOutput? := none,rawReturnData? := none} [.word m])) := by
  unfold TypeCheck.CheckedContract.callTargetWithContextTree Contract.resolveCallFunction?
  simp only [selectorDispatch]
  have accepts : fn.acceptsValue c.value=true := by
    obtain ⟨_,_,pay,_,_⟩ := metadata
    simp [FunctionDef.acceptsValue,pay,zeroValue,wordEq]
  unfold FunctionDef.call FunctionDef.evalBodyEntry
  rw [accepts]
  simp only [ite_true,initialFrame]
  change some (Functor.map (fn.callBodyResult before)
    (Stmt.eval fuel model.core.table c (publicEntry c before q answer) fn.body))=_
  rw [body]
  change some (pure (fn.callBodyResult before (.returned after [.word m])) : SolI CallResult)=_
  rw [explicitResult before after m boolean]

theorem categoricalSelector (fuel : Nat) (c : Context) (before : State) (q answer labels : Nat)
    (Q : q<R) (A : answer<R) (L : labels<R) (positive : labels≠0)
    (fields : c.storageFields=model.core.storageFields) (zeroValue : c.value=0)
    (stored : before.loadSlot (labelsSlot q)=labels) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+5) (.selector 0x29d637e6) c before [.word q,.word answer]=
        some (pure (.returned final [.word (if labels<answer then 1 else 0)])) := by
  let rt := {publicEntry c before q answer with locals:=[]}
  have body := categoricalExecution fuel c rt q answer labels Q A L positive fields stored
  have boolean : (if labels<answer then 1 else 0)=0 ∨ (if labels<answer then 1 else 0)=1 := by
    split
    · exact .inr rfl
    · exact .inl rfl
  refine ⟨_,?_,explicitCall _ c before q answer _ (entry rt q answer 0) zeroValue boolean body⟩
  rfl

def malformedFor (labels ticks answer : Nat) :=
  if labels=0 then scalarMalformed answer ticks else if labels<answer then 1 else 0

/-- The actual public classifier for every answer word, for scalar and categorical
storage with a word-sized physical outcome-label count. -/
theorem completeSelector (fuel : Nat) (c : Context) (before : State) (q answer : Nat)
    (Q : q<R) (A : answer<R) (fields : c.storageFields=model.core.storageFields) (zeroValue : c.value=0)
    (countWord : before.loadSlot (labelsSlot q)<R) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+12) (.selector 0x29d637e6) c before [.word q,.word answer]=
        some (pure (.returned final [.word (malformedFor (before.loadSlot (labelsSlot q))
          (wordBitRange 96 120 (before.loadSlot (questionMemberSlot q 2))) answer)])) := by
  by_cases zero : before.loadSlot (labelsSlot q)=0
  · simpa only [malformedFor,ite_eq_left zero] using
      scalarSelector fuel c before q answer Q A fields zeroValue zero
  · simpa only [malformedFor,ite_eq_right zero] using
      categoricalSelector (fuel+7) c before q answer _ Q A countWord zero fields zeroValue rfl
#print axioms completeSelector
end Inv45.MalformedPublic
