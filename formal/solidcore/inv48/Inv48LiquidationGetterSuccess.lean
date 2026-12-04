import Inv48LiquidationGuardRecovery
open SolidCore.Solidity.Source EvmCompiler.Simulation
namespace GuardRecovery
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000

/-- The two statements before the inner block of `minimumToken1ReportAttoEthForPrice`. -/
def prologue : List Stmt := match actualMinimumBody with
  | .block [a,b,_] => [a,b]
  | _ => []
/-- Statements of the inner block of `minimumToken1ReportAttoEthForPrice`. -/
def inner : List Stmt := match actualMinimumBody with
  | .block [_,_,.block ss] => ss
  | _ => []
/-- Second inner statement: the guard. -/
def guardCode : Stmt := match inner with
  | _::g::_ => g
  | _ => .skip
/-- First inner statement, before the guard. -/
def initial : List Stmt := inner.take 1
/-- Inner statements after the guard. -/
def tail : List Stmt := inner.drop 2

theorem bodyForm : actualMinimumBody = .block (prologue ++ [.block (initial ++ [guardCode] ++ tail)]) := by rfl

/-- Successful run of `minimumToken1ReportAttoEthForPrice`, split at its prologue, first statement,
guard and tail. -/
structure GetterPath (n : Nat) (c : Context) (r : Runtime)
    (tr : Interaction.Transcript) (out : Result) where
  /-- Runtime after the prologue. -/
  outside : Runtime
  /-- Runtime after the first inner statement. -/
  positive : Runtime
  /-- Runtime after the guard. -/
  guarded : Runtime
  /-- Result of the tail, before the two scopes are popped. -/
  value : Result
  /-- Transcript of the prologue. -/
  prologueTrace : Interaction.Transcript
  /-- Transcript of the first inner statement. -/
  initialTrace : Interaction.Transcript
  /-- Transcript of the guard. -/
  guardTrace : Interaction.Transcript
  /-- Transcript of the tail. -/
  tailTrace : Interaction.Transcript
  /-- The full transcript is the four segments in order. -/
  split : tr = prologueTrace ++ (initialTrace ++ (guardTrace ++ tailTrace))
  /-- The prologue completes normally in a pushed scope. -/
  prologueRun : Interaction.Executes (Stmt.evalList (n+4) Inv48.Source.model.core.table c r.pushScope prologue)
    prologueTrace (.ok (.normal outside))
  /-- The first inner statement completes normally in a further pushed scope. -/
  initialRun : Interaction.Executes (Stmt.evalList (n+3) Inv48.Source.model.core.table c outside.pushScope initial)
    initialTrace (.ok (.normal positive))
  /-- The guard passes. -/
  guardRun : Interaction.Executes (Stmt.eval (n+3) Inv48.Source.model.core.table c positive guardCode)
    guardTrace (.ok (.normal guarded))
  /-- The tail completes with `value`. -/
  tailRun : Interaction.Executes (Stmt.evalList (n+3) Inv48.Source.model.core.table c guarded tail)
    tailTrace (.ok value)
  /-- The whole run's result is `value` with both scopes popped. -/
  originalResult : out = (value.mapRuntime Runtime.popScope).mapRuntime Runtime.popScope

theorem getterPath (n : Nat) (c : Context) (r : Runtime)
    (tr : Interaction.Transcript) (out : Result) (ordinary : ¬ Escapes out)
    (run : Interaction.Executes (Stmt.eval (n+5) Inv48.Source.model.core.table c r actualMinimumBody)
      tr (.ok out)) : Nonempty (GetterPath n c r tr out) := by
  rw [bodyForm] at run
  obtain ⟨k,outer,eq,outEq,outerRun⟩ := block _ _ _ _ _ _ _ run
  have kEq : k = n+4 := by omega
  subst k
  have outerOrd := popOrdinary outer (by rwa [outEq] at ordinary)
  obtain ⟨outside,pt,it,sp,pre,inside⟩ := listPrefix _ _ _ _ _ _ _ _ (by decide) outerOrd outerRun
  have inside := singleton _ _ _ _ _ _ _ inside
  obtain ⟨k,value,eq2,outerEq,list⟩ := block _ _ _ _ _ _ _ inside
  have kEq : k = n+3 := by omega
  subst k
  have valueOrd := popOrdinary value (by rwa [outerEq] at outerOrd)
  obtain ⟨positive,zt,rest,sp2,zero,restRun⟩ := listPrefix _ _ _ _ initial ([guardCode] ++ tail) _ _ (by decide) valueOrd list
  obtain ⟨guarded,gt,tt,sp3,guard,last⟩ := listPrefix _ _ _ _ [guardCode] tail _ _ (by decide) valueOrd restRun
  exact ⟨⟨outside,positive,guarded,value,pt,zt,gt,tt,by rw [sp,sp2,sp3],pre,zero,
    singleton _ _ _ _ _ _ _ guard,last,by rw [outEq,outerEq]⟩⟩

#print axioms getterPath
end GuardRecovery
