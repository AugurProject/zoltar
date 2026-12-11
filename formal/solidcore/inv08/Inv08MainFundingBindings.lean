import Inv08MainFundingPlan
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

theorem aliasEval (n : Nat) (table : FunctionTable) (c : Context) (r : Runtime) (kind : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (inside : kind<2)
    (found : r.lookupLocal? "kind"=some (.word kind)) :
    Stmt.eval (n+1) table c r aliasSchedule.value=
      pure (.normal (r.declareLocal "schedule" (scheduleRef (base kind)))) := by
  have args : Expr.evalList c r [.var "kind"]=pure ([.word kind],r) := by
    change Expr.evalListFuel 3 c r [.var "kind"]=_
    rw [Expr.evalListFuel,Inv32Guards.readWord 1 c r "kind" kind found]
    simp only [pb,Expr.evalListFuel]
  change Stmt.eval _ _ _ _ (.storageAliasPath "schedule" "schedules" [.var "kind"])=_
  rw [Stmt.eval]
  dsimp only
  rw [args]
  change (match r.bindStorageRef c (.field "schedules") [.word kind] with
    | .ok ref => (pure (.normal (r.declareLocal "schedule" ref)) : SolI Result)
    | .error error => pure (.reverted r error))=_
  rw [MainPublicPreview.bindSchedule c r kind fields inside]
  rfl

theorem endingRuns (n : Nat) (table : FunctionTable) (c : Context) (r : Runtime) (base : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (fit : throughAt r.state+durationAt r.state base<2^48) :
    Stmt.eval (n+1) table c r ending.value=
      pure (.normal (r.declareLocal "end" (.word (throughAt r.state+durationAt r.state base)))) :=
  Inv32Hoist.declEval n table c r "end" .uint256 _ _ (endingRead c r base fields pointer fit _ (Nat.le_succ _)) rfl

end Inv08.MainFunding
