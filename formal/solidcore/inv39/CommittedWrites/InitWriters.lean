import RepCalls
import Inv39InitBinding
import CheckedWordCall

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv39.CommittedWrites
open Init

private def returnedRecords (s : State) : CallResult → Prop | .returned post _ => Records s post | .reverted _ _ => True
-- The shared `first` alternatives run on every case-split goal; each is needed on some goals only,
-- which the unused-tactic linter reports.
set_option linter.unusedTactic false in
private theorem collected (s : State) (f : FunctionDef) (res : Result) (h : Records s res.runtime.state) : returnedRecords s (f.callBodyResult s res) := by
  cases res <;> simp only [FunctionDef.callBodyResult]
  all_goals repeat' split
  all_goals simp only [returnedRecords]
  all_goals first | trivial | exact unchanged (s:=_) h rfl
private theorem initializerEntry (s post : State) (c : Context) (f : FunctionDef) (name : String) (args out : List Source.Value) (frame : Frame) (n : Nat)
    (found : model.core.findFunctionByName? name=some f) (body : accepts f.body) (ps : f.initialFrame? args=some frame)
    (ok : f.acceptsValue c.value) (good : safeFrame frame) (fields : c.storageFields=model.core.context.storageFields)
    (run : TypeCheck.CheckedContract.callTargetWithContext? n model (.name name) c s args=some (.returned post out)) : Records s post := by
  let r := (CheckedWordCall.initial c s).withFrame frame
  have start : f.evalBodyEntry n model.core.table c s args=some (Stmt.eval n model.core.table c r f.body) := by
    unfold FunctionDef.evalBodyEntry; rw [ite_eq_left ok,ps]; rfl
  have initial : region s r := by
    refine ⟨unchanged (s:=s) ⟨⟨[],.initial⟩⟩ rfl,?_⟩
    intro l mem; change l∈[frame] at mem; simp only [List.mem_singleton] at mem; subst l; exact good
  have framed := sound s c fields f.body body n r initial
  have tagged : Frame.Ensures ((f.callBodyResult s) <$> Stmt.eval n model.core.table c r f.body) (returnedRecords s) := by
    apply Frame.bind framed
    intro res h; exact Frame.pureValue _ (collected s f res h.1)
  unfold TypeCheck.CheckedContract.callTargetWithContext? at run
  have selected : model.core.resolveCallFunction? (.name name) args = some f := by
    obtain ⟨eq, before, after, parts, skip⟩ := List.find?_eq_some_iff_append.mp found
    apply List.find?_eq_some_iff_append.mpr
    exact ⟨by simp [eq, ps], before, after, parts, by
      intro other mem
      have absent := skip other mem
      simp_all⟩
  rw [selected] at run
  change f.call? n model.core.table c s args=some (.returned post out) at run
  unfold FunctionDef.call? FunctionDef.call at run
  rw [start] at run
  cases ev:SolI.runWith [] (Functor.map (f.callBodyResult s) (Stmt.eval n model.core.table c r f.body)) with
  | error err => simp [ev,Option.map,Option.bind] at run
  | ok result => simp [ev,Option.map,Option.bind] at run; subst result; exact Frame.selected tagged [] _ ev
def initContext (owner target : Nat) : Context :=
  {model.core.context with sender := owner, self := target}

def InitializedReturn (before post : State) (owner target key cap number : Nat) : Prop :=
  ∃ out, TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "initialize")
    (initContext owner target) before [.word key, .word cap, .word number] =
      some (.returned post out)

theorem initializerRecords {before post owner target key cap number}
    (actual : InitializedReturn before post owner target key cap number) :
    Init.Records before post := by
  obtain ⟨out, run⟩ := actual
  obtain ⟨f, found, params, returns, body⟩ := Init.linked
  let locals := [("universeId_", Value.word key), ("totalTheoreticalSupplyAttoRep_", .word cap),
    ("repNumber_", .word number)]
  have frame : f.initialFrame? [.word key, .word cap, .word number] = some locals := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [params, returns]
    simp [Init.params, BindingDecl.bindArgs?, BindingDecl.bindArg?, Ty.coerceValue?, locals]
  have safe : Init.safeFrame locals := by simp [locals, Init.safeFrame, Init.safeTemplate]
  apply initializerEntry before post (initContext owner target) f "initialize" _ out locals
    50000 found body frame _ safe rfl run
  simp [initContext, FunctionDef.acceptsValue, Contract.context, wordEq]

def universeEdit (key : Nat) : Init.Edit := .scalar 6 (Or.inr (Or.inl rfl)) key
def numberEdit (number : Nat) : Init.Edit := .scalar 7 (Or.inr (Or.inr rfl)) number
def nameEdit (bytes : List Source.Byte) : Init.Edit := .metadata 3 (Or.inl rfl) bytes
def symbolEdit (bytes : List Source.Byte) : Init.Edit := .metadata 4 (Or.inr rfl) bytes

def metadataExit (before : State) (key number : Nat) (name symbol : List Source.Byte) : State :=
  Init.applyEdit (Init.applyEdit (Init.applyEdit (Init.applyEdit before
    (universeEdit key)) (numberEdit number)) (nameEdit name)) (symbolEdit symbol)

def metadataReplay (before : State) (key number : Nat) (name symbol : List Source.Byte) :
    Init.Writes before [symbolEdit symbol, nameEdit name, numberEdit number, universeEdit key]
      (metadataExit before key number name symbol) :=
  .step _ (.step _ (.step _ (.step _ .initial)))

end Inv39.CommittedWrites
