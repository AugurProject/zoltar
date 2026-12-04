import Inv48CollateralMinimumWrap
open SolidCore.Solidity.Source
namespace Inv48.CollateralMinimum
open Inv48.SymbolicClone Inv48.CloneRead
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000
/-- Assumptions under which the `aggregateExposureAttoEth()` body reads `exposure` from the security pool and stores it in the shared temporary, ending in `next`. -/
structure OracleAssumptions (c : Context) (r next : Runtime) (rows : ScriptedResponder)
    (implementation universeBytes token : List Nat) (root exposure : Nat)
    (out : EvmCompiler.Simulation.CallResponse) : Prop where
  /-- The clone implementation address has 20 bytes. -/
  hi : implementation.length=20
  /-- The immutable universe-id argument has 31 bytes. -/
  hu : universeBytes.length=31
  /-- The immutable token argument has 20 bytes. -/
  ht : token.length=20
  /-- Every universe-id byte is below 256. -/
  cu : ∀ b ∈ universeBytes, b<256
  /-- Every token byte is below 256. -/
  ct : ∀ b ∈ token, b<256
  /-- The executing address is a word. -/
  selfWord : c.self<R
  /-- The executing account runs the clone runtime built from these immutable arguments. -/
  boundary : r.state.envAccountCode c c.self=runtimeCode implementation universeBytes token
  /-- Reading the `securityPool` immutable at the oracle stage yields `root` without changing the runtime. -/
  rootValue : (Expr.immutable "securityPool").evalWithRuntimeByContext c
    (oracleStage r (runtimeCode implementation universeBytes token) (decode universeBytes)) = .ok (.word root,oracleStage r (runtimeCode implementation universeBytes token) (decode universeBytes))
  /-- The decoded exposure is a word. -/
  exposureFits : exposure<Inv32Division.R
  /-- The security-pool address is a word. -/
  rootFits : root<Inv32Division.R
  /-- The security pool is not the executing contract. -/
  away : wordEq root c.self=false
  /-- The oracle `staticcall` succeeds. -/
  success : out.success=true
  /-- The responder answers the selector-`2603245787` `staticcall` on the decoded universe id with `out`. -/
  answer : rows.answerCall? (snapshotWorld c (oracleStage r (runtimeCode implementation universeBytes token) (decode universeBytes)).state)
    (buildCallRequest c .staticcall root (Inv12.wireBytes 2603245787 [decode universeBytes]) 0 none)=some out
  /-- The return data decodes as the single word `exposure`. -/
  decoded : abiDecodeValuesExcept? [.uint256] ((byteArrayToBytes out.returnData).map normByte)=.ok [.word exposure]
  /-- Assigning the decoded exposure to the shared temporary inside the call frame yields `next`. -/
  written : ((Inv48.Minima.wordReply c (oracleStage r (runtimeCode implementation universeBytes token) (decode universeBytes)) root (Inv12.wireBytes 2603245787 [decode universeBytes]) out).withFrame [("__ext0",.word exposure)]).assignLocal? tmp (.word exposure)=some next
  /-- After the call frame pops, the shared temporary holds the exposure. -/
  captured : next.popScope.lookupLocal? tmp=some (.word exposure)

/-- Clone-code and oracle-response assumptions for the `aggregateExposureAttoEth()` read, without the final local-assignment facts. -/
structure OracleResponseAssumptions (c : Context) (r : Runtime) (rows : ScriptedResponder)
    (implementation universeBytes token : List Nat) (root exposure : Nat)
    (out : EvmCompiler.Simulation.CallResponse) : Prop where
  /-- The clone implementation address has 20 bytes. -/
  hi : implementation.length=20
  /-- The immutable universe-id argument has 31 bytes. -/
  hu : universeBytes.length=31
  /-- The immutable token argument has 20 bytes. -/
  ht : token.length=20
  /-- Every universe-id byte is below 256. -/
  cu : ∀ b ∈ universeBytes, b<256
  /-- Every token byte is below 256. -/
  ct : ∀ b ∈ token, b<256
  /-- The executing address is a word. -/
  selfWord : c.self<R
  /-- The executing account runs the clone runtime built from these immutable arguments. -/
  boundary : r.state.envAccountCode c c.self=runtimeCode implementation universeBytes token
  /-- Reading the `securityPool` immutable at the oracle stage yields `root` without changing the runtime. -/
  rootValue : (Expr.immutable "securityPool").evalWithRuntimeByContext c
    (oracleStage r (runtimeCode implementation universeBytes token) (decode universeBytes)) = .ok (.word root,oracleStage r (runtimeCode implementation universeBytes token) (decode universeBytes))
  /-- The decoded exposure is a word. -/
  exposureFits : exposure<Inv32Division.R
  /-- The security-pool address is a word. -/
  rootFits : root<Inv32Division.R
  /-- The security pool is not the executing contract. -/
  away : wordEq root c.self=false
  /-- The oracle `staticcall` succeeds. -/
  success : out.success=true
  /-- The responder answers the selector-`2603245787` `staticcall` on the decoded universe id with `out`. -/
  answer : rows.answerCall? (snapshotWorld c (oracleStage r (runtimeCode implementation universeBytes token) (decode universeBytes)).state)
    (buildCallRequest c .staticcall root (Inv12.wireBytes 2603245787 [decode universeBytes]) 0 none)=some out
  /-- The return data decodes as the single word `exposure`. -/
  decoded : abiDecodeValuesExcept? [.uint256] ((byteArrayToBytes out.returnData).map normByte)=.ok [.word exposure]

theorem aggregateBodyRun (n : Nat) (c : Context) (r next : Runtime) (rows : ScriptedResponder)
    (implementation universeBytes token : List Nat) (root exposure : Nat)
    (out : EvmCompiler.Simulation.CallResponse)
    (h : OracleAssumptions c r.pushScope.pushScope.pushScope next rows implementation universeBytes token root exposure out) :
    (Stmt.eval (n+49) table c r aggregateBody).runWith rows =
      .ok (.returned next.popScope.popScope.popScope.popScope [.word exposure]) := by
  exact wrapRun (n+45) c r next.popScope rows aggregateList [.word exposure]
    (aggregateListRun n c r.pushScope.pushScope.pushScope next rows implementation universeBytes token root exposure out
      h.hi h.hu h.ht h.cu h.ct h.selfWord h.boundary h.rootValue h.exposureFits h.rootFits h.away h.success h.answer h.decoded h.written h.captured)

/-- Runtime with a single frame binding the `_ret0` return local to zero, as on entry to a one-word getter. -/
def scalarFrame (r : Runtime) : Runtime := {r with locals := [[("_ret0",.word 0)]]}
/-- Runtime after popping the four scopes entered by the `aggregateExposureAttoEth()` body. -/
def aggregateFinal (next : Runtime) := next.popScope.popScope.popScope.popScope

theorem aggregateCallRun (n : Nat) (c : Context) (r next assigned : Runtime) (rows : ScriptedResponder)
    (target : String) (implementation universeBytes token : List Nat) (root exposure : Nat)
    (out : EvmCompiler.Simulation.CallResponse)
    (h : OracleAssumptions {c with checked := true} (scalarFrame r).pushScope.pushScope.pushScope next rows implementation universeBytes token root exposure out)
    (put : ({aggregateFinal next with locals := r.locals}).assignNamedValuesRef? [target] [.word exposure] = some assigned) :
    (Stmt.eval (n+50) table c r (.internalCall [target] aggregateKey [])).runWith rows = .ok (.normal assigned) := by
  have body := aggregateBodyRun n {c with checked := true} (scalarFrame r) next rows implementation universeBytes token root exposure out h
  have call := Inv48.Minima.callRun (n+49) table c r r (scalarFrame r) rows aggregateKey aggregateFn [] [] [target] r.locals
    (.returned (aggregateFinal next) [.word exposure]) rfl aggregateLookup
    (by simp [internalCallEnter?,InternalFunction.initialFrame?,aggregateFn,InternalFunction.returnDefaultBindings,BindingDecl.bindArgsRef?,BindingDecl.defaultBinding,Ty.defaultValue,scalarFrame]) body
  rw [call,finishWord aggregateFn target r.locals (aggregateFinal next) assigned exposure rfl put]
  rfl
end Inv48.CollateralMinimum
