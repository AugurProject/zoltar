import Trading38AuthSeq
import Trading38PublicTransfer
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Trading38.Auth
open Inv39
def returnedWith (P : StorageMap→Prop) : CallResult→Prop | .returned s _=>P s.storage | .reverted _ _=>True
theorem collectNormal (P : StorageMap→Prop) (s : State) (f : FunctionDef) (res : Result) (h : normal (fun q=>P q.state.storage) res) :
    returnedWith P (f.callBodyResult s res) := by
  cases res <;> try contradiction
  all_goals simp only [FunctionDef.callBodyResult]
  all_goals repeat' split
  all_goals first | exact h | trivial
theorem entryStorage (P : StorageMap→Prop) (s after : State) (c : Context) (f : FunctionDef) (name : String) (args out : List Source.Value) (frame : Frame) (n : Nat)
    (found : pairModel.core.findFunctionByName? name=some f) (ps : f.initialFrame? args=some frame) (ok : f.acceptsValue c.value)
    (evalBody : Fold.Ensures (Stmt.eval n pairModel.core.table c ((CheckedWordCall.initial c s).withFrame frame) f.body) (normal (fun q=>P q.state.storage)))
    (run : TypeCheck.CheckedContract.callTargetWithContext? n pairModel (.name name) c s args=some (.returned after out)) : P after.storage := by
  let rt := (CheckedWordCall.initial c s).withFrame frame
  have start : f.evalBodyEntry n pairModel.core.table c s args=some (Stmt.eval n pairModel.core.table c rt f.body) := by
    unfold FunctionDef.evalBodyEntry; rw [ite_eq_left ok,ps]; rfl
  have tag : Fold.Ensures ((f.callBodyResult s) <$> Stmt.eval n pairModel.core.table c rt f.body) (returnedWith P) := by
    apply Fold.bind (Q:=returnedWith P) evalBody
    intro res h; exact Fold.pureValue _ _ (collectNormal P s f res h)
  unfold TypeCheck.CheckedContract.callTargetWithContext? at run
  rw [Transfer.resolve _ _ _ _ _ found ps] at run
  change f.call? n pairModel.core.table c s args=some (.returned after out) at run
  unfold FunctionDef.call? FunctionDef.call at run
  rw [start] at run
  cases ev:SolI.runWith [] (Functor.map (f.callBodyResult s) (Stmt.eval n pairModel.core.table c rt f.body)) with
  | error err=>simp [ev,Option.map,Option.bind] at run
  | ok result=>simp [ev,Option.map,Option.bind] at run; subst result; unfold Fold.Ensures at tag; exact tag _ ev
end Trading38.Auth
