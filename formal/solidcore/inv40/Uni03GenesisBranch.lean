import Uni03GenesisClock
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Uni03.Genesis

theorem clockFits (r : Runtime) (time : Nat)
    (read : wordBitRange 0 256 (r.state.loadSlot (Uni02.universeSlot 0))=time) : time<R := by
  rw [←read]
  change Shared.norm _<R
  exact Nat.mod_lt _ (by decide)

def condition := (Expr_binary ne (wvar "#read3485") (num 0)).value

theorem conditionRead (c : Context) (r : Runtime) (time : Nat) (fit : time<R)
    (look : r.lookupLocal? "#read3485"=some (.word time)) :
    Expr.eval c r condition=pure (.word (boolWord (decide (time≠0))),r) := by
  have op : BinaryOp.apply c.checked .ne (.word time) (.word 0)=.ok (.word (boolWord (decide (time≠0)))) := by
    change Except.ok (.word (boolWord (!(wordEq time 0))))=(_ : Except RevertData Value)
    have normal : Shared.norm time=time := Nat.mod_eq_of_lt fit
    by_cases same : time=0 <;> simp [wordEq,boolWord,normal,show Shared.norm 0=0 from rfl,same]
  apply Inv32Eval.binary 4 c r .ne (by intro h;cases h) (by intro h;cases h) _ _ (.word time) (.word 0)
  · exact Inv32Guards.clean 3 c r _ time fit (Inv32Guards.readWord 2 c r _ _ look)
  · change Expr.evalFuel 4 c r (.word 0)=_
    rfl
  · exact op

theorem clockDeclaration (fuel : Nat) (c : Context) (r : Runtime) (time : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (read : wordBitRange 0 256 (r.state.loadSlot (Uni02.universeSlot 0))=time) :
    Stmt.eval (fuel+1) model.core.table c r (decl "#read3485" (Option_some (clean forkTime))).value=
      pure (.normal (r.declareLocal "#read3485" (.word time))) := by
  have reads := Inv08.ReleaseQuote.readClean (clockRead c r time fields read) (clockFits r time read)
  have expression : Expr.eval c r (clean forkTime).value=pure (.word time,r) := by
    change Expr.evalFuel ((clean forkTime).value.orderFuel+1) c r (clean forkTime).value=_
    exact reads _ (Nat.le_succ _)
  change Stmt.eval _ _ _ _ (.varDecl .uint256 "#read3485" (some (clean forkTime).value))=_
  rw [Stmt.eval]
  dsimp only
  rw [expression]
  rfl

def postState (s : State) (time amount : Nat) :=
  if time=0 then s.storeSlot 6 (s.loadSlot 6+amount) else s.storeSlot 2 (s.loadSlot 2-amount)

theorem counterBranch (fuel : Nat) (c : Context) (r : Runtime) (time amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (timeFit : time<R)
    (clock : r.lookupLocal? "#read3485"=some (.word time))
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount))
    (preFork : time=0 → r.state.loadSlot 6+amount<R)
    (postFork : time≠0 → r.state.loadSlot 2<R ∧ amount≤r.state.loadSlot 2) :
    Stmt.eval (fuel+2) model.core.table c r (.ifElse condition
      (update BinaryOp_sub "frozenGenesisTheoreticalSupply").value
      (update BinaryOp_add "burnedGenesisAttoRep").value)=pure (.normal {r with state:=postState r.state time amount}) := by
  rw [Inv32Blocks.branch (fuel+1) model.core.table c r _ _ _ (decide (time≠0)) (conditionRead c r time timeFit clock)]
  by_cases zero : time=0
  · simp only [zero,ne_eq,not_true_eq_false,decide_false,Bool.false_eq_true,ite_false,postState,ite_true]
    exact burnedStatement fuel c r amount fields (preFork zero) look
  · simp only [ne_eq,zero,not_false_eq_true,decide_true,ite_true,postState,ite_false]
    exact frozenStatement fuel c r amount fields (postFork zero).1 (postFork zero).2 look

theorem afterTransferRun (fuel : Nat) (c : Context) (r : Runtime) (time amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (clock : wordBitRange 0 256 (r.state.loadSlot (Uni02.universeSlot 0))=time)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount))
    (preFork : time=0 → r.state.loadSlot 6+amount<R)
    (postFork : time≠0 → r.state.loadSlot 2<R ∧ amount≤r.state.loadSlot 2) :
    Stmt.eval (fuel+3) model.core.table c r after=pure (.normal {r with state:=postState r.state time amount}) := by
  let ready := r.pushScope.declareLocal "#read3485" (.word time)
  have temp : ready.lookupLocal? "#read3485"=some (.word time) := rfl
  have amountRead : ready.lookupLocal? "amountAttoRep"=some (.word amount) := by
    change (r.pushScope.declareLocal "#read3485" (.word time)).lookupLocal? "amountAttoRep"=_
    rw [Uni03.declareReads]
    change r.lookupLocal? "amountAttoRep"=_
    exact look
  have declaration := clockDeclaration (fuel+1) c r.pushScope time fields clock
  have branch := counterBranch fuel c ready time amount fields (clockFits r time clock) temp amountRead preFork postFork
  have inside : Stmt.evalList (fuel+2) model.core.table c r.pushScope
      [(decl "#read3485" (Option_some (clean forkTime))).value,
        .ifElse condition (update BinaryOp_sub "frozenGenesisTheoreticalSupply").value
          (update BinaryOp_add "burnedGenesisAttoRep").value]=
      pure (.normal {ready with state:=postState r.state time amount}) := by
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

#print axioms afterTransferRun
end Uni03.Genesis
