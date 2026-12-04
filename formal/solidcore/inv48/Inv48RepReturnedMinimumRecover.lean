import Inv48RepReturnedMinimumDecoded
open SolidCore.Solidity SolidCore.Solidity.Source EvmCompiler.Simulation
namespace Inv48.RepReturnedMinimum
open Inv48.MinimumCollateralTrace Inv48.RequestDispatch Inv48.WrapperTraversal Inv48.MinimumSuccessWords
open Inv48.CollateralMinimum Inv48.CloneRead Inv48.CloneGetters
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000

/-- A completed REP helper call recovered from the public body: its site context, the
body prefix, oracle read, tail and finish runs, and the caller continuation. -/
structure Joined (trace : Interaction.Transcript) (out : Result) where
  /-- Fuel available to the body list. -/
  n : Nat
  /-- Callee execution context. -/
  context : Context
  /-- Caller runtime at the call site. -/
  caller : Runtime
  /-- Runtime before the oracle read. -/
  start : Runtime
  /-- Runtime after the oracle read. -/
  final : Runtime
  /-- Result of the tail. -/
  value : Result
  /-- Table entry of the REP helper. -/
  fn : InternalFunction
  /-- The helper returns a single word. -/
  returns : fn.returns = [⟨"_ret0",.uint256,false⟩]
  /-- Caller locals saved on entry. -/
  saved : LocalEnv
  /-- Caller runtime after the finish. -/
  publicFinal : Runtime
  /-- Interactions emitted before the oracle read, including the body prefix. -/
  before : Interaction.Transcript
  /-- Interactions emitted by the oracle read. -/
  during : Interaction.Transcript
  /-- Interactions emitted by the tail. -/
  tail : Interaction.Transcript
  /-- Interactions emitted by the finish. -/
  finishTrace : Interaction.Transcript
  /-- Interactions emitted by the continuation. -/
  rest : Interaction.Transcript
  /-- The trace is the ordered concatenation of the segments. -/
  split : trace = before ++ (during ++ (tail ++ (finishTrace ++ rest)))
  /-- Interactions emitted by the body prefix. -/
  prefixTrace : Interaction.Transcript
  /-- Execution of the first four body statements. -/
  prefixRun : Interaction.Executes (Stmt.evalList n table context
    (Inv48.RepMinimum.callee caller).pushScope.pushScope.pushScope (sourceList.take 4))
    prefixTrace (.ok (.normal start))
  /-- Execution of the oracle read. -/
  read : Interaction.Executes (Stmt.eval n table context start
    (Inv48.Minima.readWord (Inv48.Minima.oracleData 2328446634 view))) during (.ok (.normal final))
  /-- Execution of the tail. -/
  tailRun : Interaction.Executes (Stmt.evalList n table context final Inv48.Minima.repTail) tail (.ok value)
  /-- Execution of the finish that assigns the return value in the caller. -/
  finishRun : Interaction.Executes (internalCallFinish fn [Inv48.Positive.ret2] saved
    (((value.mapRuntime Runtime.popScope).mapRuntime Runtime.popScope).mapRuntime Runtime.popScope))
    finishTrace (.ok (.normal publicFinal))
  /-- Continuation of the call site. -/
  continuation : Result → SolI Result
  /-- Execution of the continuation from the caller runtime. -/
  publicRun : Interaction.Executes (continuation (.normal publicFinal)) rest (.ok out)

theorem recover (h : CompletedBody fuel c r trace out [Inv48.Positive.ret2] Inv48.Positive.key2) :
    Nonempty (Joined trace out) := by
  obtain ⟨s,pf,during,rest,split,entered,last⟩ := h
  obtain ⟨n,fn,inner,saved,value,bt,ft,fuelEq,found,entry,traceEq,body,finish,ordinary⟩ := entered
  obtain ⟨expected,lookup,params,returns,shape⟩ := Inv48.Minima.TableCheck.generatedLinks.2.1
  have same : fn = expected := Option.some.inj (found.symm.trans lookup)
  subst fn
  have innerEq : inner = Inv48.RepMinimum.callee s.runtime := by
    simpa [internalCallEnter?,InternalFunction.initialFrame?,params,returns,Inv32Library.decl,
      InternalFunction.returnDefaultBindings,BindingDecl.bindArgsRef?,BindingDecl.defaultBinding,
      Ty.defaultValue,Inv48.RepMinimum.callee] using (congrArg (Option.map Prod.fst) entry).symm
  rw [shape] at body
  obtain ⟨k,v,nEq,valueEq,ord,list⟩ := bodyList n _ inner bt value ordinary body
  have listShape : sourceList = sourceList.take 4 ++
      ([Inv48.Minima.readWord (Inv48.Minima.oracleData 2328446634 view)] ++ Inv48.Minima.repTail) := rfl
  rw [listShape] at list
  obtain ⟨start,a,b,sp,pre,after⟩ := listPrefix k _ _ _ _ _ _ _ (by decide) ord list
  obtain ⟨readFinal,d,e,sp2,read,tail⟩ := listPrefix k _ _ start
    [Inv48.Minima.readWord (Inv48.Minima.oracleData 2328446634 view)] _ b v (by decide) ord after
  refine ⟨{
    n := k, context := _, caller := s.runtime, start := start, final := readFinal,
    value := v, fn := expected, returns := ?_, saved := saved, publicFinal := pf,
    before := s.before++a, during := d, tail := e, finishTrace := ft, rest := rest,
    split := ?_, prefixTrace := a, prefixRun := ?_,
    read := singleton _ _ _ _ _ _ _ read, tailRun := tail, finishRun := ?_,
    continuation := s.continuation, publicRun := last }⟩
  · rw [returns]; rfl
  · calc
      trace = s.before ++ s.after := s.split
      _ = _ := by rw [split,traceEq,sp,sp2]; simp only [List.append_assoc]
  · rwa [innerEq] at pre
  · rwa [valueEq] at finish
end Inv48.RepReturnedMinimum
