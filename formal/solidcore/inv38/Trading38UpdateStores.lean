import Trading38DebitRun
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Update

def fromBounds (s : State) (src amount : Nat) : Prop :=
  if src=0 then s.loadSlot 2+amount<R else amount≤s.loadSlot (balanceSlot src) ∧ s.loadSlot (balanceSlot src)<R
def toBounds (s : State) (dst amount : Nat) : Prop :=
  if dst=0 then amount≤s.loadSlot 2 ∧ s.loadSlot 2<R else s.loadSlot (balanceSlot dst)+amount<R
theorem fromRun (t : FunctionTable) (c : Context) (r : Runtime) (fuel src val : Nat)
    (srcWord : src<R) (fromVal : r.lookupLocal? "from"=some (.word src)) (qty : r.lookupLocal? "value"=some (.word val))
    (enough : fromBounds r.state src val) (layout : Layout c) :
    Stmt.eval (fuel+5) t c r fromStep.value = pure (.normal {r with state:=afterFrom r.state src val}) := by
  change Stmt.eval (fuel+5) t c r (.ifElse (zeroTest "from") mint.value debit.value) = _
  rw [Inv32Blocks.branch (fuel+4) t c r _ _ _ (decide (src=0)) (zeroResult _ _ _ _ srcWord fromVal)]
  by_cases z : src=0
  · simp only [z,decide_true,ite_true,afterFrom] at *
    exact mintRun _ _ _ (fuel+2) _ qty enough layout
  · simp only [z,decide_false,ite_false,afterFrom,fromBounds] at *
    exact debitRun _ _ _ fuel _ _ fromVal qty enough.1 enough.2 layout
theorem toRun (t : FunctionTable) (c : Context) (r : Runtime) (fuel dst val : Nat)
    (dstWord : dst<R) (toVal : r.lookupLocal? "to"=some (.word dst)) (qty : r.lookupLocal? "value"=some (.word val))
    (enough : toBounds r.state dst val) (layout : Layout c) :
    Stmt.eval (fuel+5) t c r toStep.value = pure (.normal {r with state:=afterTo r.state dst val}) := by
  change Stmt.eval (fuel+5) t c r (.ifElse (zeroTest "to") burn.value credit.value) = _
  rw [Inv32Blocks.branch (fuel+4) t c r _ _ _ (decide (dst=0)) (zeroResult _ _ _ _ dstWord toVal)]
  by_cases z : dst=0
  · subst dst
    simp only [afterTo,toBounds,decide_true,ite_true] at *
    exact burnRun _ _ _ _ _ qty enough.1 enough.2 layout
  · simp only [z,decide_false,ite_false,afterTo,toBounds] at *
    exact creditRun _ _ _ _ _ _ toVal qty enough layout
end Trading38.Update
