import Inv48QuoteMinimumEventsRetained
open SolidCore.Solidity SolidCore.Solidity.Source EvmCompiler.Simulation
namespace Inv48.QuoteMinimumEvents
open Inv48.WholeQuote Inv48.WrapperTraversal
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000

/-- A dependent cut all the way from the actual quote body to both helper
witnesses of its actual minimum invocation. -/
structure QuoteRecovery (n : Nat) (c : Context) (physical : Runtime) (p a bounty : Nat)
    (trace : Interaction.Transcript) (out : Result) where
  /-- Runtime after the minimum-collateral stage. -/
  minimumFinal : Runtime
  /-- Transcript of the minimum-collateral stage. -/
  minimumTrace : Interaction.Transcript
  /-- Transcript of the quote body after that stage. -/
  quoteAfter : Interaction.Transcript
  /-- The quote trace is the minimum stage followed by the rest of the body. -/
  quoteSplit : trace = minimumTrace ++ quoteAfter
  /-- Execution of the minimum-collateral stage. -/
  minimumRun : Interaction.Executes (Stmt.eval (n+3) Inv48.Source.model.core.table c
    (prepared physical p a bounty) minP.value) minimumTrace (.ok (.normal minimumFinal))
  /-- The getter call site inside the minimum-collateral stage. -/
  site : Inv48.RequestClassify.Site
    (Stmt.eval (n+3) Inv48.Source.model.core.table c (prepared physical p a bounty) minP.value)
    Inv48.Source.model.core.table minimumCall minimumTrace (.normal minimumFinal)
  /-- Runtime after the getter call returns. -/
  callFinal : Runtime
  /-- Transcript of the getter call. -/
  callTrace : Interaction.Transcript
  /-- Transcript of the stage after the getter call. -/
  minimumAfter : Interaction.Transcript
  /-- The stage after the getter site is the call followed by the rest. -/
  minimumSplit : site.after = callTrace ++ minimumAfter
  /-- Execution of the getter call. -/
  callRun : Interaction.Executes (Stmt.eval site.fuel Inv48.Source.model.core.table
    site.context site.runtime minimumCall) callTrace (.ok (.normal callFinal))
  /-- Fuel for the getter body. -/
  bodyFuel : Nat
  /-- Registered getter function. -/
  fn : InternalFunction
  /-- Evaluated getter arguments. -/
  values : List Value
  /-- Runtime after argument evaluation. -/
  argFinal : Runtime
  /-- Runtime entering the getter body. -/
  inner : Runtime
  /-- Caller locals saved by the call entry. -/
  saved : LocalEnv
  /-- Result of the getter body. -/
  value : Result
  /-- Transcript of argument evaluation. -/
  argsTrace : Interaction.Transcript
  /-- Transcript of the getter body. -/
  bodyTrace : Interaction.Transcript
  /-- Transcript of the call epilogue. -/
  finishTrace : Interaction.Transcript
  /-- The call site fuel is one more than the getter body fuel. -/
  fuelEq : site.fuel = bodyFuel+1
  /-- The getter key resolves to `fn` in the generated table. -/
  found : Inv48.Source.model.core.table.lookup? Inv48.QuoteMinimumJoin.key = some fn
  /-- The resolved getter body is `Inv48.Public.body`. -/
  bodyEq : fn.body = Inv48.Public.body
  /-- Entry into the getter body. -/
  entry : internalCallEnter? fn values argFinal = some (inner,saved)
  /-- The call transcript is arguments, body, then epilogue. -/
  callSplit : callTrace = argsTrace ++ (bodyTrace ++ finishTrace)
  /-- Execution of argument evaluation. -/
  argsRun : Interaction.Executes (Expr.evalRefArgList site.context site.runtime
    [.var Inv32OneArg.argName]).caught argsTrace (.ok (.ok (values,argFinal)))
  /-- Execution of the getter body. -/
  bodyRun : Interaction.Executes (Stmt.eval bodyFuel Inv48.Source.model.core.table
    {site.context with checked := true} inner Inv48.Public.body) bodyTrace (.ok value)
  /-- Execution of the call epilogue. -/
  finishRun : Interaction.Executes (internalCallFinish fn [Inv48.QuoteMinimumJoin.ret] saved value)
    finishTrace (.ok (.normal callFinal))
  /-- The getter body does not escape. -/
  ordinary : ¬ Escapes value
  /-- Recovered collateral-token minimum helper execution. -/
  collateral : Inv48.CollateralReturnedMinimum.Joined bodyTrace value
  /-- Recovered REP-token minimum helper execution. -/
  rep : Inv48.RepReturnedMinimum.Joined bodyTrace value

theorem quoteRecovery (n : Nat) (c : Context) (physical : Runtime) (p a bounty : Nat)
    (hp : p < Inv32Division.R) (ha : a < Inv32Division.R) (hb : bounty < Inv32Division.R)
    (trace : Interaction.Transcript) (out : Result) (ordinary : ¬ Escapes out)
    (run : Interaction.Executes (Stmt.eval (n+5) Inv48.Source.model.core.table c
      (entry physical p a bounty) bodyP.value) trace (.ok out)) :
    Nonempty (QuoteRecovery n c physical p a bounty trace out) := by
  obtain ⟨mid,mt,after,sp,minimum,q,final,ct,rest,qsp,call,_⟩ :=
    quoteMinimumStage n c physical p a bounty hp ha hb trace out ordinary run
  obtain ⟨k,fn,values,argFinal,inner,saved,value,at_,bt,ft,eq,found,body,entered,sp2,args,exec,finish,ord⟩ :=
    minimumEntered q.fuel q.context q.runtime final ct call
  obtain ⟨collateral,rep,_,_⟩ := retainedHelpers k _ inner bt value ord exec
  exact ⟨⟨mid,mt,after,sp,minimum,q,final,ct,rest,qsp,call,k,fn,values,argFinal,inner,saved,
    value,at_,bt,ft,eq,found,body,entered,sp2,args,exec,finish,ord,collateral,rep⟩⟩
end Inv48.QuoteMinimumEvents
