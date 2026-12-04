import Inv48MinimumFullTraceEvents
open SolidCore.Solidity SolidCore.Solidity.Source EvmCompiler.Simulation
namespace Inv48.MinimumFullTrace
open Inv48.WholeQuote Inv48.WrapperTraversal Inv48.QuoteMinimumEvents
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000

/-- The quote-to-getter chain, retaining the actual body and finish without
recovering any independent helper sites. -/
structure QuoteRecovery (n : Nat) (c : Context) (physical : Runtime) (p a bounty : Nat)
    (trace : Interaction.Transcript) (out : Result) where
  /-- Runtime after the minimum statement of the quote completes normally. -/
  minimumFinal : Runtime
  /-- Interactions emitted by the minimum statement. -/
  minimumTrace : Interaction.Transcript
  /-- Interactions emitted by the quote after the minimum statement. -/
  quoteAfter : Interaction.Transcript
  /-- The quote transcript is the minimum segment followed by the rest of the quote. -/
  quoteSplit : trace = minimumTrace ++ quoteAfter
  /-- Execution of the minimum statement from the prepared quote runtime. -/
  minimumRun : Interaction.Executes (Stmt.eval (n+3) Inv48.Source.model.core.table c
    (prepared physical p a bounty) minP.value) minimumTrace (.ok (.normal minimumFinal))
  /-- The getter call located inside the minimum statement execution. -/
  site : Inv48.RequestClassify.Site
    (Stmt.eval (n+3) Inv48.Source.model.core.table c (prepared physical p a bounty) minP.value)
    Inv48.Source.model.core.table minimumCall minimumTrace (.normal minimumFinal)
  /-- Runtime after the getter call statement completes normally. -/
  callFinal : Runtime
  /-- Interactions emitted by the getter call statement. -/
  callTrace : Interaction.Transcript
  /-- Interactions emitted after the getter call within the minimum statement. -/
  minimumAfter : Interaction.Transcript
  /-- The trace after the site starts with the call and continues with the remainder. -/
  minimumSplit : site.after = callTrace ++ minimumAfter
  /-- Execution of the getter call statement at the site. -/
  callRun : Interaction.Executes (Stmt.eval site.fuel Inv48.Source.model.core.table
    site.context site.runtime minimumCall) callTrace (.ok (.normal callFinal))
  /-- Fuel available to the callee body, one less than the site fuel. -/
  bodyFuel : Nat
  /-- Table entry selected for the getter key. -/
  fn : InternalFunction
  /-- Evaluated argument values. -/
  values : List Value
  /-- Runtime after argument evaluation. -/
  argFinal : Runtime
  /-- Callee runtime on entry to the body. -/
  inner : Runtime
  /-- Caller locals saved on entry and restored by the finish. -/
  saved : LocalEnv
  /-- Result of the callee body. -/
  value : Result
  /-- Interactions emitted by argument evaluation. -/
  argsTrace : Interaction.Transcript
  /-- Interactions emitted by the callee body. -/
  bodyTrace : Interaction.Transcript
  /-- Interactions emitted by the call finish. -/
  finishTrace : Interaction.Transcript
  /-- The site fuel is the body fuel plus one. -/
  fuelEq : site.fuel = bodyFuel+1
  /-- The generated table links the getter key to `fn`. -/
  found : Inv48.Source.model.core.table.lookup? Inv48.QuoteMinimumJoin.key = some fn
  /-- The linked function body is the public minimum body. -/
  bodyEq : fn.body = Inv48.Public.body
  /-- Entering `fn` with the arguments produces `inner` and `saved`. -/
  entry : internalCallEnter? fn values argFinal = some (inner,saved)
  /-- The call transcript is arguments, then body, then finish. -/
  callSplit : callTrace = argsTrace ++ (bodyTrace ++ finishTrace)
  /-- Execution of the argument list. -/
  argsRun : Interaction.Executes (Expr.evalRefArgList site.context site.runtime
    [.var Inv32OneArg.argName]).caught argsTrace (.ok (.ok (values,argFinal)))
  /-- Execution of the callee body in checked arithmetic. -/
  bodyRun : Interaction.Executes (Stmt.eval bodyFuel Inv48.Source.model.core.table
    {site.context with checked := true} inner Inv48.Public.body) bodyTrace (.ok value)
  /-- Execution of the finish that assigns the return value in the caller. -/
  finishRun : Interaction.Executes (internalCallFinish fn [Inv48.QuoteMinimumJoin.ret] saved value)
    finishTrace (.ok (.normal callFinal))
  /-- The body result is a normal completion or a return. -/
  ordinary : ¬ Escapes value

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
  exact ⟨⟨mid,mt,after,sp,minimum,q,final,ct,rest,qsp,call,k,fn,values,argFinal,inner,saved,
    value,at_,bt,ft,eq,found,body,entered,sp2,args,exec,finish,ord⟩⟩
end Inv48.MinimumFullTrace
