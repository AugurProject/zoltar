import Inv48FundingMathTailMath
import Inv48PositiveRuns
open SolidCore.Solidity.Source Inv32Division EvmCompiler.Simulation
namespace Inv48.FundingMathTail
open Inv48.ExposureHeap Inv48.CloneRead Inv48.CloneGetters Inv48.CollateralMinimum
set_option maxRecDepth 65536
set_option maxHeartbeats 6000000

/-- External boundary only: bytecode, immutable root and canonical responder.
No heap frame or suffix result is assumed. -/
structure OracleInputs (c : Context) (r : Runtime) (rows : ScriptedResponder) where
  /-- Implementation address bytes embedded in the clone runtime code. -/
  implementation : List Nat
  /-- Universe identifier bytes embedded in the clone runtime code. -/
  universeBytes : List Nat
  /-- Token address bytes embedded in the clone runtime code. -/
  token : List Nat
  /-- Address of the `securityPool` immutable called for the exposure. -/
  root : Nat
  /-- Exposure word returned by the oracle call. -/
  exposure : Nat
  /-- Responder world that produces the oracle reply. -/
  world : OpenWorld
  /-- The implementation address has 20 bytes. -/
  hi : implementation.length=20
  /-- The universe identifier has 31 bytes. -/
  hu : universeBytes.length=31
  /-- The token address has 20 bytes. -/
  ht : token.length=20
  /-- Every universe identifier entry is a byte. -/
  cu : ∀ x ∈ universeBytes, x<256
  /-- Every token address entry is a byte. -/
  ct : ∀ x ∈ token, x<256
  /-- The executing contract address fits in a word. -/
  selfWord : c.self<Inv48.SymbolicClone.R
  /-- The executing contract's code is the clone runtime built from these bytes. -/
  boundary : r.state.envAccountCode {c with checked := true} c.self=runtimeCode implementation universeBytes token
  /-- The `securityPool` immutable reads as `root` at the oracle call stage. -/
  rootValue : (Expr.immutable "securityPool").evalWithRuntimeByContext {c with checked := true}
    (oracleStage (oracleEntry r) (runtimeCode implementation universeBytes token) (decode universeBytes)) =
    .ok (.word root,oracleStage (oracleEntry r) (runtimeCode implementation universeBytes token) (decode universeBytes))
  /-- The returned exposure fits in a word. -/
  exposureFits : exposure<R
  /-- The pool address fits in a word. -/
  rootFits : root<R
  /-- The pool is not the executing contract, so the call is external. -/
  away : wordEq root c.self=false
  /-- The responder answers the static exposure call with `exposure`. -/
  answer : rows.answerCall? (snapshotWorld {c with checked := true}
    (oracleStage (oracleEntry r) (runtimeCode implementation universeBytes token) (decode universeBytes)).state)
    (buildCallRequest {c with checked := true} .staticcall root
      (Inv12.wireBytes 2603245787 [decode universeBytes]) 0 none)=
        some (Inv48.Minima.wordResponse world exposure)

/-- Runtime after the aggregate exposure call returns, with the result in the hoisted temporary. -/
def aggregateOut {c r rows} (h : OracleInputs c r rows) :=
  continued {c with checked := true} r (runtimeCode h.implementation h.universeBytes h.token)
    (decode h.universeBytes) h.root h.exposure (Inv48.Minima.wordResponse h.world h.exposure)

/-- Runtime after the oracle segment: the exposure view, its ceiling quotient by 100 and the
`exposureEscalationHaltAttoEth` local are declared. -/
def oracleOut {c r rows} (h : OracleInputs c r rows) :=
  Inv32OneArg.store ((aggregateOut h).declareLocal "#view48072" (.word h.exposure))
    Inv03.Bodies.tmp (Inv03.ceilQuot h.exposure 100) |>.declareLocal
      "exposureEscalationHaltAttoEth" (.word (Inv03.ceilQuot h.exposure 100))

theorem aggregateStage (n c r rows id a b) (h : OracleInputs c r rows)
    (earlier : id<r.nextMemory) (before : Inv48.QuoteTailPreserve.Keeps r id a b) :
    (Stmt.eval (n+52) table c (r.declareLocal tmp (.word 0))
      (hoist aggregateRet aggregateKey)).runWith rows = .ok (.normal (aggregateOut h)) ∧
    (aggregateOut h).loadMemory? id = r.loadMemory? id ∧
    Inv48.QuoteTailPreserve.Keeps (aggregateOut h) id a b := by
  have stage := quote_stage n c r rows h.implementation h.universeBytes h.token h.root h.exposure
    id a b h.world h.hi h.hu h.ht h.cu h.ct h.selfWord h.boundary h.rootValue
    h.exposureFits h.rootFits h.away h.answer earlier before
  exact ⟨stage.1,stage.2.1,stage.2.2.1⟩

theorem oracleStageRun (n c r rows id a b) (h : OracleInputs c r rows)
    (earlier : id<r.nextMemory) (before : Inv48.QuoteTailPreserve.Keeps r id a b) :
    (Stmt.evalList (n+52) table c r (Inv48.WholeQuote.oracleP.map (·.value))).runWith rows =
      .ok (.normal (oracleOut h)) ∧
    (oracleOut h).loadMemory? id = r.loadMemory? id ∧
    Inv48.QuoteTailPreserve.Keeps (oracleOut h) id a b := by
  have stage := aggregateStage n c r rows id a b h earlier before
  let agg := aggregateOut h
  let view := agg.declareLocal "#view48072" (.word h.exposure)
  have read := continued_value {c with checked := true} r
    (runtimeCode h.implementation h.universeBytes h.token) (decode h.universeBytes)
    h.root h.exposure (Inv48.Minima.wordResponse h.world h.exposure)
  have decl := Inv32Temps.temp (n+51) table c agg "#view48072" tmp h.exposure h.exposureFits read
  have ceil := ceilCaller (n+36) c view "#view48072" h.exposure h.exposureFits
    (by cases H : agg.locals <;> simp [view,Inv32FloorHoist.start,Inv32OneArg.store,
        Runtime.declareLocal,Runtime.pushScope,LocalEnv.declare,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?,H,
        Inv03.Bodies.tmp,Inv32CeilFlags.h0])
  have ceilFit : Inv03.ceilQuot h.exposure 100<R := by
    by_cases z : h.exposure=0
    · simp [z,Inv03.ceilQuot]
    · have f := Inv48.MinimaCeil.scaledFactor h.exposure h.exposureFits
      dsimp only at f
      simp only [if_neg z,Nat.one_mul] at f
      exact f.2 ▸ f.1
  have last := Inv32Hoist.declEval (n+51) table c
    (Inv32OneArg.store view tmp (Inv03.ceilQuot h.exposure 100))
    "exposureEscalationHaltAttoEth" .uint256
    (.castOp .uintCleanup 256 (.castOp .uintCast 256 (.var tmp)))
    (Inv03.ceilQuot h.exposure 100)
    (Inv48.QuoteMemory.readHoist c _ _ ceilFit (by
      cases H : view.locals <;> simp [Inv32OneArg.store,Runtime.declareLocal,LocalEnv.declare,
        Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?,H])) (by rfl)
  simp only [Nat.add_assoc] at decl ceil last
  refine ⟨?_,stage.2.1,?_,?_⟩
  · change (Stmt.evalList (n+52) table c r
      [.varDecl .uint256 tmp none,hoist aggregateRet aggregateKey,
       .varDecl .uint256 "#view48072" (some (.castOp .uintCleanup 256 (.var tmp))),
       .varDecl .uint256 tmp none,(Inv48.MinimaCeil.code "#view48072").value,
       .varDecl .uint256 "exposureEscalationHaltAttoEth" (some (.castOp .uintCleanup 256 (.castOp .uintCast 256 (.var tmp))))]).runWith rows = _
    rw [Inv48.PositiveRuns.seq _ _ _ _ _ rows _ _ (by
      exact congrArg (SolI.runWith rows) (Inv32FloorStart.zero (n+51) table c r tmp))]
    rw [Inv48.PositiveRuns.seq _ _ _ _ _ rows _ _ stage.1]
    rw [Inv48.PositiveRuns.seq _ _ _ _ _ rows _ _ (by rw [decl]; rfl)]
    rw [Inv48.PositiveRuns.seq _ _ _ _ _ rows _ _ (by
      exact congrArg (SolI.runWith rows) (Inv32FloorStart.zero (n+51) table c view tmp))]
    rw [Inv48.PositiveRuns.seq _ _ _ _ _ rows _ _ (by exact congrArg (SolI.runWith rows) ceil)]
    rw [Inv48.PositiveRuns.seq _ _ _ _ _ rows _ _ (by rw [last]; rfl)]
    rw [Stmt.evalList]
    rfl
  · cases H : (aggregateOut h).locals <;>
      simpa [oracleOut,Inv03.Bodies.tmp,Inv32OneArg.store,Runtime.declareLocal,LocalEnv.declare,
        Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?,H] using stage.2.2.1
  · exact stage.2.2.2
end Inv48.FundingMathTail
