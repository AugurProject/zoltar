import Inv48CollateralReturnedMinimumSlice
open SolidCore.Solidity.Source EvmCompiler.Simulation
namespace Inv48.CollateralReturnedMinimum
open Inv48.CollateralCloneStage Inv48.CollateralMinimum Inv48.Minima
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000

theorem pureResult {α : Type} {a b : α} {tr : Interaction.Transcript}
    (h : Interaction.Executes (pure a : SolI α) tr (.ok b)) : tr = [] ∧ b = a := by
  cases h
  exact ⟨rfl,rfl⟩

/-- State after the first two `minimumToken1ReportAttoEth()` declarations: `operand` holds the
`minimumReportCollateral` value `base` and `tmp` is zero. -/
def baseState (r : Runtime) (base : Nat) :=
  (r.declareLocal operand (.word base)).declareLocal Inv03.Bodies.tmp (.word 0)

/-- Canonical immutable configuration at the actual pre-declaration snapshot. -/
structure BaseDeployment (s : Joined trace out) where
  /-- Value of the `minimumReportCollateral` immutable, in attoETH. -/
  base : Nat
  /-- The immutable value is below `2^256`. -/
  fit : base < Inv32Division.R
  /-- Compiler metadata for the `minimumReportCollateral` immutable. -/
  field : ImmutableField
  /-- The source context resolves `minimumReportCollateral` to `field`. -/
  found : s.sourceContext.immutableField? "minimumReportCollateral" = some field
  /-- Immutable storage at the pre-declaration snapshot holds `base`. -/
  stored : s.baseStart.state.immutable? "minimumReportCollateral" = some (.word base)
  /-- The immutable is declared `uint256`, so loading it needs no narrowing. -/
  type : field.ty = .uint256

theorem baseRecovered (s : Joined trace out) (d : BaseDeployment s) :
    s.mid = baseState s.baseStart d.base := by
  have first := baseDeclaration s.sourceN s.sourceContext s.baseStart d.field d.base
    d.found d.type d.stored d.fit
  have run := Inv48.CollateralCloneFuel.replayList (Nat.le_add_right s.sourceN 1) _ _ _ _ _ _ s.baseRun
  rw [Stmt.evalList,first] at run
  change Interaction.Executes (Stmt.evalList (s.sourceN+1) table s.sourceContext
    (s.baseStart.declareLocal operand (.word d.base)) [.varDecl .uint256 Inv03.Bodies.tmp none]) _ _ at run
  rw [Stmt.evalList,Inv48.CloneGetters.decl_none] at run
  simp only [Ty.defaultValue, Stmt.evalList] at run
  obtain ⟨_,eq⟩ := pureResult run
  exact (Result.normal.inj eq)

theorem aggregateReturn (s : Joined trace out) (x : Nat) (fit : x < Inv32Division.R)
    (X : s.final.lookupLocal? Inv03.Bodies.tmp = some (.word x)) :
    s.listValue = .returned s.final [.word x] ∧ s.oracleTail = [] := by
  have run := Inv48.CollateralCloneFuel.replayList (Nat.le_add_right s.n 1) _ _ _ _ _ _ s.returnRun
  have ret := Inv32CompareValues.retOne s.n table s.context s.final
    (.castOp .uintCleanup 256 (.var Inv03.Bodies.tmp)) x
    (Inv32Guards.clean _ _ _ _ _ fit (Inv32Guards.readWord _ _ _ _ _ X))
  rw [Stmt.evalList,ret] at run
  obtain ⟨empty,eq⟩ := pureResult run
  exact ⟨eq,empty⟩
end Inv48.CollateralReturnedMinimum
namespace Inv48.CollateralReturnedMinimum
open Inv48.CollateralCloneStage Inv48.CollateralMinimum Inv48.Minima

/-- Caller state after `aggregateExposureAttoEth()` returns: the callee's final runtime with its
three body scopes popped and the caller's locals restored. The value `x` is ignored; it only
aligns the signature with `assigned`. -/
def restored (s : Joined trace out) (x : Nat) :=
  Function.const Nat { s.final.popScope.popScope.popScope with locals := s.caller.locals } x
/-- `restored` with the returned exposure `x` written to the hoist target `aggregateRet` in a new
scope above the locals of `s.mid`, the `baseState` snapshot. -/
def assigned (s : Joined trace out) (x : Nat) :=
  { restored s x with locals := [(aggregateRet,.word x)] :: s.mid.locals }

theorem finishRecovered (s : Joined trace out) (d : BaseDeployment s) (x : Nat)
    (fit : x < Inv32Division.R)
    (X : s.final.lookupLocal? Inv03.Bodies.tmp = some (.word x)) :
    s.callFinal = assigned s x := by
  have ret := (aggregateReturn s x fit X).1
  have run := s.finishRun
  rw [ret] at run
  have canonical : internalCallFinish aggregateFn [aggregateRet] s.saved
      (((Result.returned s.final [.word x]).mapRuntime Runtime.popScope).mapRuntime Runtime.popScope |>.mapRuntime Runtime.popScope) =
      pure (.normal (assigned s x)) := by
    rw [s.savedEq,s.callerEq,baseRecovered s d]
    cases h : s.baseStart.locals <;>
      simp [internalCallFinish,aggregateFn,coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,
        Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,
        internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
        Runtime.assignLocal?,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?,LocalEnv.assign?,Frame.assign?,Value.coerceLike?,
        assigned,restored,s.callerEq,baseRecovered s d,baseState,
        Runtime.declareLocal,Runtime.pushScope,LocalEnv.declare,Result.mapRuntime,h,
        Bind.bind,Except.bind]
  rw [canonical] at run
  exact Result.normal.inj (pureResult run).2
end Inv48.CollateralReturnedMinimum
namespace Inv48.CollateralReturnedMinimum
open Inv48.CollateralCloneStage Inv48.CollateralMinimum Inv48.Minima

/-- `restored` after the hoist copies `x` into `tmp`: the `aggregateRet := x` scope above
`operand := base` and `tmp := x`. -/
def copiedState (s : Joined trace out) (base x : Nat) :=
  { restored s x with locals := [(aggregateRet,.word x)] ::
    ((s.baseStart.declareLocal operand (.word base)).declareLocal Inv03.Bodies.tmp (.word x)).locals }

theorem tailOperands (s : Joined trace out) (d : BaseDeployment s) (x : Nat)
    (fit : x < Inv32Division.R)
    (X : s.final.lookupLocal? Inv03.Bodies.tmp = some (.word x)) :
    s.tailStart.lookupLocal? Inv03.Bodies.tmp = some (.word x) ∧
    s.tailStart.lookupLocal? operand = some (.word d.base) := by
  have cf := finishRecovered s d x fit X
  have old : s.callFinal.lookupLocal? Inv03.Bodies.tmp = some (.word 0) := by
    rw [cf]
    cases h : s.baseStart.locals <;> simp [assigned,restored,baseRecovered s d,baseState,
      Runtime.lookupLocal?,Runtime.declareLocal,LocalEnv.lookup?,LocalEnv.declare,Frame.lookup?,h,
      aggregateRet,Inv03.Bodies.tmp,Inv32CeilFlags.h0,operand]
  have target : s.callFinal.lookupLocal? aggregateRet = some (.word x) := by
    rw [cf]; simp [assigned,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?]
  have put : s.callFinal.assignLocal? Inv03.Bodies.tmp (.word x) = some (copiedState s d.base x) := by
    rw [cf]
    cases h : s.baseStart.locals <;> simp [assigned,restored,baseRecovered s d,baseState,copiedState,
      Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,LocalEnv.lookup?,LocalEnv.declare,
      Frame.lookup?,LocalEnv.assign?,Frame.assign?,Value.coerceLike?,h,aggregateRet,Inv03.Bodies.tmp,Inv32CeilFlags.h0,operand]
  have copy := Inv48.CloneGetters.assign (s.sourceN-1) table s.sourceContext s.callFinal
    (copiedState s d.base x) Inv03.Bodies.tmp 0 x (.var aggregateRet) old
    (Inv32Guards.readWord _ _ _ _ _ target) put
  have run := Inv48.CollateralCloneFuel.replayList (Nat.le_add_right (s.sourceN-1) 1) _ _ _ _ _ _ s.copyRun
  rw [Stmt.evalList,copy] at run
  simp only [Stmt.evalList] at run
  have eq := Result.normal.inj (pureResult run).2
  rw [s.popEq,eq]
  cases h : s.baseStart.locals <;> simp [copiedState,Runtime.popScope,Runtime.lookupLocal?,
    Runtime.declareLocal,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?,h,operand,Inv03.Bodies.tmp,Inv32CeilFlags.h0]
end Inv48.CollateralReturnedMinimum
