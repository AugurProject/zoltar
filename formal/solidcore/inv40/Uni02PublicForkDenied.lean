import Uni02ForkBody
import Uni02Counterexample
import CheckedWordCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni02

def forkTimeAt (s : State) (uid : Nat) := wordBitRange 0 256 (s.loadSlot (universeSlot uid))
theorem forkTimeFits (s : State) (uid : Nat) : forkTimeAt s uid<R := by
  unfold forkTimeAt wordBitRange
  simp only [Nat.reduceBEq,Nat.pow_zero,Nat.div_one]
  exact Nat.mod_lt _ (by decide)

theorem functionFound : Uni04.model.core.findFunctionByName? "forkUniverse"=some fn :=
  (Option.some_get _).symm

theorem forkInitialFrame (uid question maximum : Nat) :
    fn.initialFrame? [.word uid,.word question,.word maximum]=some (forkFrame uid question maximum) := by
  obtain ⟨_,_,_,ps,_,rs⟩ := metadata
  simp [FunctionDef.initialFrame?,FunctionDef.returnDefaultBindings,ps,rs,BindingDecl.bindArgs?,
    BindingDecl.bindArg?,Source.Ty.coerceValue?,forkFrame]

private theorem resolveFork (args : List Source.Value) (frame : Source.Frame)
    (fit : fn.initialFrame? args=some frame) :
    Uni04.model.core.resolveCallFunction? (.name "forkUniverse") args=some fn := by
  obtain ⟨ok,before,after,parts,skip⟩ := List.find?_eq_some_iff_append.mp functionFound
  apply List.find?_eq_some_iff_append.mpr
  exact ⟨by simp [ok,fit],before,after,parts,by intro other mem;have absent:=skip other mem;simp_all⟩

/-- A nonzero source-word fork time rejects the complete current public call,
    restoring the original state before any question-contract interaction. -/
theorem publicForkDenied (c : Context) (s : State) (uid question maximum : Nat)
    (fields : c.storageFields=Uni04.model.core.context.storageFields) (noValue : c.value=0)
    (uidFit : uid<2^248) (questionFit : question<R) (maximumFit : maximum<R)
    (positive : 0<forkTimeAt s uid) :
    TypeCheck.CheckedContract.callTargetWithContext? 5000 Uni04.model (.name "forkUniverse") c s
      [.word uid,.word question,.word maximum]=some (.reverted s (.error "Universe already forked")) := by
  let r := CheckedWordCall.initial c s
  obtain ⟨rest,sourceBody⟩ := sourcePrefix
  obtain ⟨q,failed⟩ := forkProgramRejected 4995 c r rest uid question maximum (forkTimeAt s uid)
    uidFit questionFit maximumFit positive (forkTimeFits s uid) fields rfl
  have actualBody : Source.Stmt.eval 5000 Uni04.model.core.table c (forkEntry r uid question maximum) fn.body=
      pure (.reverted q (.error "Universe already forked")) := by
    rw [sourceBody]
    exact failed
  have accepts : fn.acceptsValue c.value=true := by
    obtain ⟨_,_,pay,_,_,_⟩ := metadata
    simp [FunctionDef.acceptsValue,pay,noValue,wordEq]
  have start : fn.evalBodyEntry 5000 Uni04.model.core.table c s [.word uid,.word question,.word maximum]=
      some (Source.Stmt.eval 5000 Uni04.model.core.table c (forkEntry r uid question maximum) fn.body) := by
    unfold FunctionDef.evalBodyEntry
    rw [ite_eq_left accepts,forkInitialFrame]
    rfl
  unfold TypeCheck.CheckedContract.callTargetWithContext?
  rw [resolveFork _ _ (forkInitialFrame uid question maximum)]
  change fn.call? 5000 Uni04.model.core.table c s [.word uid,.word question,.word maximum]=_
  unfold FunctionDef.call? FunctionDef.call
  rw [start,actualBody]
  rfl
end Uni02
