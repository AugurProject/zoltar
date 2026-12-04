import Inv48CollateralReadDecodedCore
open SolidCore.Solidity.Source EvmCompiler.Simulation
namespace Inv48.CollateralReadDecoded
open Inv48.MinimumCollateralTrace
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000

/-- The real continuations accompanying a recovered contiguous read slice.
The aggregate return, internal finish, collateral tail, collateral finish and
public continuation remain separately indexed by their original transcripts. -/
structure Slice (trace : Interaction.Transcript) (out : Result) where
  /-- Fuel for the read and the aggregate return. -/
  n : Nat
  /-- Context inside `aggregateExposureAttoEth`. -/
  context : Context
  /-- That context uses checked arithmetic. -/
  checked : context.checked = true
  /-- Runtime before the security-pool read. -/
  start : Runtime
  /-- Runtime after the security-pool read. -/
  final : Runtime
  /-- Transcript before the read. -/
  before : Interaction.Transcript
  /-- Transcript of the read. -/
  during : Interaction.Transcript
  /-- Transcript of the aggregate function's return statement. -/
  oracleTail : Interaction.Transcript
  /-- Transcript of the aggregate call's finish. -/
  aggregateFinish : Interaction.Transcript
  /-- Transcript between the aggregate call's finish and the collateral tail. -/
  copyTail : Interaction.Transcript
  /-- Transcript of the collateral tail. -/
  sourceTail : Interaction.Transcript
  /-- Transcript of the collateral call's finish. -/
  collateralFinish : Interaction.Transcript
  /-- Transcript of the public continuation. -/
  publicTail : Interaction.Transcript
  /-- The full transcript is the eight segments in order. -/
  split : trace = before ++ (during ++ (oracleTail ++ (aggregateFinish ++
    (copyTail ++ (sourceTail ++ (collateralFinish ++ publicTail))))))
  /-- The static `securityPool` read with selector 2603245787 on the universe in `#view47403`
  completes normally. -/
  read : Interaction.Executes (Stmt.eval n Inv48.CollateralMinimum.table context start
    (Inv48.Minima.readWord (Inv48.Minima.oracleData 2603245787 Inv48.CollateralMinimum.universeView)))
    during (.ok (.normal final))
  /-- Result of the aggregate function's return statement. -/
  listValue : Result
  /-- The return statement yields `listValue`. -/
  returnRun : Interaction.Executes (Stmt.evalList n Inv48.CollateralMinimum.table context final
    [.returnValues [.castOp .uintCleanup 256 (.var Inv03.Bodies.tmp)]]) oracleTail (.ok listValue)
  /-- Caller locals saved by the aggregate call. -/
  saved : LocalEnv
  /-- Caller runtime after the aggregate call. -/
  callFinal : Runtime
  /-- Finishing the aggregate call into `_ret_aggregateExposureAttoEth_0` completes normally. -/
  finishRun : Interaction.Executes (internalCallFinish Inv48.CollateralMinimum.aggregateFn
    [Inv48.CollateralMinimum.aggregateRet] saved
    (((listValue.mapRuntime Runtime.popScope).mapRuntime Runtime.popScope).mapRuntime Runtime.popScope))
    aggregateFinish (.ok (.normal callFinal))
  /-- Fuel for the collateral tail. -/
  sourceN : Nat
  /-- Context of the collateral tail. -/
  sourceContext : Context
  /-- Runtime before the collateral tail. -/
  tailStart : Runtime
  /-- Result of the collateral tail. -/
  sourceValue : Result
  /-- The collateral tail yields `sourceValue`. -/
  tailRun : Interaction.Executes (Stmt.evalList sourceN Inv48.CollateralMinimum.table sourceContext tailStart
    Inv48.Minima.collateralTail) sourceTail (.ok sourceValue)
  /-- The collateral-minimum internal function. -/
  fn : InternalFunction
  /-- Caller locals saved by the collateral call. -/
  collateralSaved : LocalEnv
  /-- Public runtime after the collateral call. -/
  publicFinal : Runtime
  /-- Finishing the collateral call into `_ret_minimumToken1ReportAttoEth_0` completes normally. -/
  collateralRun : Interaction.Executes (internalCallFinish fn [Inv48.Positive.ret1] collateralSaved
    (((sourceValue.mapRuntime Runtime.popScope).mapRuntime Runtime.popScope).mapRuntime Runtime.popScope))
    collateralFinish (.ok (.normal publicFinal))
  /-- Continuation of the public body. -/
  continuation : Result → SolI Result
  /-- The public continuation completes with `out`. -/
  publicRun : Interaction.Executes (continuation (.normal publicFinal)) publicTail (.ok out)

/-- Same descent as recoveredRead, retaining its actual return and tail runs. -/
theorem recover (fuel : Nat) (c : Context) (r : Runtime)
    (trace : Interaction.Transcript) (out : Result) (h : Recovered fuel c r trace out) :
    Nonempty (Slice trace out) := by
  obtain ⟨s,final,during,rest,n,fn,inner,saved,value,bt,ft,k,v,split,fuelEq,lookup,shape,entry,
    bodySplit,nEq,valueEq,ordinary,listRun,finish,last⟩ := h
  obtain ⟨tailStart,pt,tt,mid,a,b,q,callFinal,ct,copyRest,callFuel,sourceSplit,prefixSplit,
    decl,hoistSplit,entered,popEq,tailRun⟩ := aggregateEntered k _ _ bt v ordinary listRun
  obtain ⟨an,ai,asaved,av,abt,aft,ak,al,start,readFinal,ob,od,oa,afuel,aggregateSplit,anEq,
    aentry,avEq,oracleSplit,readRun,returnRun,afinish⟩ := enteredOracle callFuel _ _ callFinal ct entered
  refine ⟨{
    n := ak, context := _, checked := rfl, start := start, final := readFinal,
    before := s.before++(a++ob), during := od, oracleTail := oa, aggregateFinish := aft,
    copyTail := copyRest, sourceTail := tt, collateralFinish := ft, publicTail := rest,
    split := ?_, read := readRun, listValue := al, returnRun := returnRun,
    saved := asaved, callFinal := callFinal, finishRun := ?_, sourceN := k,
    sourceContext := _, tailStart := tailStart, sourceValue := v, tailRun := tailRun,
    fn := fn, collateralSaved := saved, publicFinal := final, collateralRun := ?_,
    continuation := s.continuation, publicRun := last}⟩
  · calc
      trace = s.before ++ s.after := s.split
      _ = _ := by
        rw [split,bodySplit,sourceSplit,prefixSplit,hoistSplit,aggregateSplit,oracleSplit]
        simp only [List.append_assoc]
  · rwa [avEq] at afinish
  · rwa [valueEq] at finish

/-- Decode only the actual slice. No successful run, decoded value, or assignment
is supplied independently. `enough` is an explicit evaluator-fuel premise. -/
theorem closeSlice (trace : Interaction.Transcript) (out : Result) (s : Slice trace out)
    (d : Deployment s.context s.start) (enough : 2 ≤ s.n)
    (env : Inv48.MinimumSuccessWords.CanonicalOracle s.context s.start d.root (bytes d) s.during) :
    ∃ response x rest,
      s.during = {query := (.external (snapshotWorld s.context s.start.state)
        (.call (buildCallRequest s.context .staticcall d.root (bytes d) 0 none))),answer := response} :: rest ∧
      response.success = true ∧ x < Inv32Division.R ∧ Inv48.ExposureComparison.decoded response x ∧
      s.final = (Inv48.ExposureHeap.oracleNext s.context d.base
        (Inv48.CloneRead.runtimeCode d.implementation d.universeBytes d.token)
        (Inv48.CloneRead.decode d.universeBytes) d.root x response).popScope ∧
      s.final.lookupLocal? Inv03.Bodies.tmp = some (.word x) := by
  obtain ⟨n,eq⟩ := Nat.exists_eq_add_of_le' enough
  have read := s.read
  rw [eq] at read
  exact decodedRead n s.context s.start s.final s.during d env read
/-- Direct entry through the existing recoveredRead API. Deployment and response
conditions are applied to the runtime and transcript it actually recovers. The
stronger `recover` API above retains the separate return/tail continuations. -/
theorem fromRecoveredRead (fuel : Nat) (c : Context) (r : Runtime)
    (trace : Interaction.Transcript) (out : Result) (h : Recovered fuel c r trace out) :
    ∃ n context start final before during after,
      trace = before++(during++after) ∧ context.checked = true ∧
      Interaction.Executes (Stmt.eval n Inv48.CollateralMinimum.table context start
        (Inv48.Minima.readWord (Inv48.Minima.oracleData 2603245787 Inv48.CollateralMinimum.universeView)))
        during (.ok (.normal final)) ∧
      ∀ (d : Deployment context start), 2 ≤ n →
        Inv48.MinimumSuccessWords.CanonicalOracle context start d.root (bytes d) during →
        ∃ response x, Inv48.MinimumSuccessWords.OracleEvent context start d.root (bytes d) during response ∧
          response.success = true ∧ x < Inv32Division.R ∧ Inv48.ExposureComparison.decoded response x ∧
          final.lookupLocal? Inv03.Bodies.tmp = some (.word x) := by
  obtain ⟨n,context,start,final,before,during,after,split,checked,read⟩ :=
    Inv48.MinimumCollateralTrace.recoveredRead fuel c r trace out h
  refine ⟨n,context,start,final,before,during,after,split,checked,read,?_⟩
  intro d enough env
  obtain ⟨k,eq⟩ := Nat.exists_eq_add_of_le' enough
  rw [eq] at read
  obtain ⟨response,x,rest,split,success,fit,decoded,updated,captured⟩ :=
    decodedRead k context start final during d env read
  exact ⟨response,x,⟨rest,split⟩,success,fit,decoded,captured⟩
end Inv48.CollateralReadDecoded
