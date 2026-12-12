import Uni03GenesisRevert
open SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Uni03.Genesis

theorem afterTransferRevert (fuel : Nat) (c : Context) (r : Runtime) (time amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (checked : c.checked=true)
    (clock : wordBitRange 0 256 (r.state.loadSlot (Uni02.universeSlot 0))=time)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount))
    (F : r.state.loadSlot 2<R) (B : r.state.loadSlot 6<R) (A : amount<R)
    (preFork : time=0 → R≤r.state.loadSlot 6+amount)
    (postFork : time≠0 → r.state.loadSlot 2<amount) :
    Stmt.eval (fuel+3) model.core.table c r after=pure (.reverted r RevertData.overflow) := by
  let ready := r.pushScope.declareLocal "#read3485" (.word time)
  have temp : ready.lookupLocal? "#read3485"=some (.word time) := rfl
  have amountRead : ready.lookupLocal? "amountAttoRep"=some (.word amount) := by
    change (r.pushScope.declareLocal "#read3485" (.word time)).lookupLocal? "amountAttoRep"=_
    rw [Uni03.declareReads]
    change r.lookupLocal? "amountAttoRep"=_
    exact look
  have declaration := clockDeclaration (fuel+1) c r.pushScope time fields clock
  have branch : Stmt.eval (fuel+2) model.core.table c ready (.ifElse condition
      (update BinaryOp_sub "frozenGenesisTheoreticalSupply").value
      (update BinaryOp_add "burnedGenesisAttoRep").value)=pure (.reverted ready RevertData.overflow) := by
    rw [Inv32Blocks.branch (fuel+1) model.core.table c ready _ _ _ (decide (time≠0))
      (conditionRead c ready time (clockFits r time clock) temp)]
    by_cases zero : time=0
    · simp only [zero,ne_eq,not_true_eq_false,decide_false,Bool.false_eq_true,ite_false]
      exact burnedRevert fuel c ready amount fields checked B A (preFork zero) amountRead
    · simp only [ne_eq,zero,not_false_eq_true,decide_true,ite_true]
      exact frozenRevert fuel c ready amount fields checked F A (postFork zero) amountRead
  have inside : Stmt.evalList (fuel+2) model.core.table c r.pushScope
      [(decl "#read3485" (Option_some (clean forkTime))).value,
        .ifElse condition (update BinaryOp_sub "frozenGenesisTheoreticalSupply").value
          (update BinaryOp_add "burnedGenesisAttoRep").value]=pure (.reverted ready RevertData.overflow) := by
    have ib {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl
    dsimp only [ready] at branch
    simp only [Stmt.evalList,declaration,branch,ib]
    rfl
  rw [source]
  change Stmt.eval _ _ _ _ (.block _)=_
  rw [Stmt.eval]
  dsimp only
  change (do let result ← Stmt.evalList (fuel+2) model.core.table c r.pushScope
               [(decl "#read3485" (Option_some (clean forkTime))).value,
                 .ifElse condition (update BinaryOp_sub "frozenGenesisTheoreticalSupply").value
                   (update BinaryOp_add "burnedGenesisAttoRep").value]
             pure (Result.mapRuntime Runtime.popScope result) : SolI Result)=_
  rw [inside]
  rfl

def accepted (s : State) (time amount : Nat) : Bool :=
  if time=0 then decide (s.loadSlot 6+amount<R) else decide (amount≤s.loadSlot 2)
def outcome (r : Runtime) (time amount : Nat) : Result :=
  if accepted r.state time amount then .normal {r with state:=postState r.state time amount}
  else .reverted r RevertData.overflow

theorem afterTransferAll (fuel : Nat) (c : Context) (r : Runtime) (time amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (checked : c.checked=true)
    (clock : wordBitRange 0 256 (r.state.loadSlot (Uni02.universeSlot 0))=time)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount))
    (F : r.state.loadSlot 2<R) (B : r.state.loadSlot 6<R) (A : amount<R) :
    Stmt.eval (fuel+3) model.core.table c r after=pure (outcome r time amount) := by
  by_cases zero : time=0
  · by_cases fits : r.state.loadSlot 6+amount<R
    · simp only [outcome,accepted,ite_eq_left zero,decide_eq_true fits,ite_true]
      exact afterTransferRun fuel c r time amount fields clock look (by intro _;exact fits) (by intro h;contradiction)
    · simp only [outcome,accepted,ite_eq_left zero,decide_eq_false fits,Bool.false_eq_true,ite_false]
      exact afterTransferRevert fuel c r time amount fields checked clock look F B A
        (by intro _;exact Nat.le_of_not_gt fits) (by intro h;contradiction)
  · by_cases fits : amount≤r.state.loadSlot 2
    · simp only [outcome,accepted,ite_eq_right zero,decide_eq_true fits,ite_true]
      exact afterTransferRun fuel c r time amount fields clock look (by intro h;contradiction) (by intro _;exact ⟨F,fits⟩)
    · simp only [outcome,accepted,ite_eq_right zero,decide_eq_false fits,Bool.false_eq_true,ite_false]
      exact afterTransferRevert fuel c r time amount fields checked clock look F B A
        (by intro h;contradiction) (by intro _;exact Nat.lt_of_not_ge fits)

#print axioms afterTransferAll
end Uni03.Genesis
