import Inv40MainArithmetic
import Inv32CompareValues

set_option autoImplicit false

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division

namespace Inv40.Main

abbrev firstTmp := "_sol_hoist_0"
abbrev viewName := "#view3150"
abbrev helperKey := "__internal__forkThresholdAttoRep(uint256)#[SolidCore.Solidity.Ty.uint 256]"
abbrev helperRet := "_ret__forkThresholdAttoRep_0"
abbrev supplyKey := "__internal_getUniverseTheoreticalSupplyAttoRep(uint248)#[SolidCore.Solidity.Ty.uint 248]"
abbrev supplyRet := "_ret_getUniverseTheoreticalSupplyAttoRep_0"
private abbrev uid := "universeId"
private def arg := Expr.castOp .uintCleanup 248 (.var uid)
private def word (name : String) := Expr.castOp .uintCleanup 256 (.var name)
private def fetch := Inv32OneArg.code firstTmp supplyRet supplyKey .uint256 .uint256 arg
private def compute := Inv32OneArg.code firstTmp helperRet helperKey .uint256 .uint256 (word viewName)
private def steps : List Source.Stmt := [.varDecl .uint256 firstTmp none, fetch,
  .varDecl .uint256 viewName (some (word firstTmp)), .varDecl .uint256 firstTmp none,
  compute, .returnValues [word firstTmp]]
def getterBody : Source.Stmt := .block [.assign (.var uid) arg, .skip, .block [.block steps]]

def providerInner (r : Runtime) (i : Nat) := (entry r i).pushScope.pushScope.pushScope

def providerFrame (r : Runtime) (i : Nat) := Inv32OneArg.temps (providerInner r i) firstTmp supplyRet 0 i 0

def providerReturns (n : Nat) (t : FunctionTable) (c : Context)
    (r after : Runtime) (i v : Nat) (events : Trace) :=
  ∃ result, internalCallAssign (providerFrame after i) [supplyRet] [.word v] = pure result ∧
    Yields (Stmt.eval (n+1) t c (providerFrame r i)
      (.internalCall [supplyRet] supplyKey [.var Inv32OneArg.argName])) events result

def HelperLinked (t : FunctionTable) : Prop :=
  ∃ fn, t.lookup? helperKey = some fn ∧
    fn.params = Inv32Internal.wordBindings ["theoreticalSupplyAttoRep"] ∧
    fn.returns = Inv32Internal.wordBindings ["_ret0"] ∧ fn.body = arithmeticBody .forkThreshold

private theorem cleanId (c : Context) (r : Runtime) (i : Nat) (hi : i < 2^248)
    (look : r.lookupLocal? uid = some (.word i)) : Expr.eval c r arg = pure (.word i, r) := by
  have fit : i < R := lt_trans hi (by decide)
  have cast : uintCleanup? c.checked 248 (.word i) = .ok (.word i) := by
    norm_num at hi
    simp [uintCleanup?, uintCast?, Value.forceAbiLazy, Value.asStorageWord?,
      show Shared.norm i = i from Nat.mod_eq_of_lt fit, Nat.not_le_of_gt hi,
      Nat.mod_eq_of_lt hi, Bind.bind, Except.bind]
  change Expr.evalFuel (2+1) c r (.castOp .uintCleanup 248 (.var uid)) = _
  rw [Expr.evalFuel, Inv32Guards.readWord _ _ _ _ _ look]
  change (do let v ← liftM (uintCleanup? c.checked 248 (.word i)); pure (v, r) : SolI (Value × Runtime)) = _
  rw [cast]
  rfl

private theorem fetch_exec (n : Nat) (t : FunctionTable) (c : Context)
    (r after : Runtime) (i v : Nat) (hi : i < 2^248)
    (events : Trace) (provider : providerReturns n t c r after i v events) :
    Yields (Stmt.eval (n+3) t c ((providerInner r i).declareLocal firstTmp (.word 0)) fetch) events
      (.normal ((providerInner after i).declareLocal firstTmp (.word v))) := by
  let start := (providerInner r i).declareLocal firstTmp (.word 0)
  let withArg := start.pushScope.declareLocal Inv32OneArg.argName (.word i)
  let ready := providerFrame after i
  let result := Inv32OneArg.temps (providerInner after i) firstTmp supplyRet 0 i v
  let copied := Inv32OneArg.temps (providerInner after i) firstTmp supplyRet v i v
  have D := Inv32Hoist.declEval (n+1) t c start.pushScope Inv32OneArg.argName .uint256 arg i
    (cleanId c _ i hi rfl) rfl
  have Z := Inv32FloorStart.zero (n+1) t c withArg supplyRet
  have assign : ready.assignLocal? supplyRet (.word v) = some result := by
    simp [ready, result, providerFrame, Inv32OneArg.temps, Inv32OneArg.store,
      Runtime.assignLocal?, Runtime.declareLocal,
      Runtime.pushScope, LocalEnv.declare, LocalEnv.assign?, Frame.assign?, Value.coerceLike?,
      Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?, providerInner, entry, Runtime.withFrame, supplyRet]
  obtain ⟨out, assigned, returned⟩ := provider
  have A : internalCallAssign ready [supplyRet] [.word v] = pure (.normal result) := by
    simp [internalCallAssign, Runtime.assignNamedValuesRef?, Runtime.assignLocalRefAware?, assign]
  have same : out = .normal result := by rw [A] at assigned; cases assigned; rfl
  subst out
  have captured : Yields (Stmt.eval (n+2) t c (providerFrame r i)
      (.captureReturn [supplyRet] (.internalCall [supplyRet] supplyKey [.var Inv32OneArg.argName]))) events
      (.normal result) := by
    rw [Stmt.eval]
    exact finishTrace returned rfl
  have copy : Stmt.evalList (n+2) t c result [.assign (.var firstTmp) (.var supplyRet)] =
      pure (.normal copied) := by
    apply Inv32Hoist.lastCopy _ _ _ _ _ _ _ 0 v
    all_goals first | rfl | simp [copied, result, providerInner, entry,
      Inv32OneArg.temps, Inv32OneArg.store, Runtime.assignLocal?, Runtime.declareLocal, Runtime.pushScope, Runtime.withFrame,
      LocalEnv.declare, LocalEnv.assign?, Frame.assign?, Value.coerceLike?,
      Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?, firstTmp, Inv32OneArg.argName, supplyRet]
  apply blockTrace (v := .normal copied)
  rw [Inv32FloorStart.seqStep _ _ _ _ _ _ _ D, Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z]
  exact nextTrace captured copy

private theorem pb {α β : Type} (a : α) (k : α → SolI β) : pure a >>= k = k a := rfl

private theorem helper_call (n : Nat) (t : FunctionTable) (linked : HelperLinked t)
    (c : Context) (r : Runtime) (s d : Nat) (hs : s < R) (hd : d < R) (positive : 0 < d)
    (input : r.lookupLocal? Inv32OneArg.argName = some (.word s))
    (divisor : r.loadImmutableField c "forkThresholdDivisor" = pure (.word d)) :
    Stmt.eval (n+4) t c r (.internalCall [helperRet] helperKey [.var Inv32OneArg.argName]) =
      internalCallAssign r [helperRet] [.word (fork s d)] := by
  obtain ⟨fn, found, params, returns, body⟩ := linked
  let inner := arithmeticFrame .forkThreshold {r with locals := []} s
  have enter : internalCallEnter? fn [.word s] r = some (inner, r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [params, returns]
    simp [Inv32Internal.wordBindings, BindingDecl.bindArgsRef?, BindingDecl.bindArgRef?,
      BindingDecl.bindArg?, BindingDecl.defaultBinding, Ty.coerceValue?, Ty.defaultValue,
      inner, arithmeticFrame, Getter.slot, Runtime.withFrame]
  have args : Expr.evalRefArgList c r [.var Inv32OneArg.argName] = pure ([.word s], r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var Inv32OneArg.argName] = _
    simp only [Expr.orderFuel, Expr.listEvalFuel, Nat.reduceAdd, Expr.evalRefArgListFuel,
      Inv32ProductCall.wordArg _ _ _ _ input, pb]
  have run := fork_helper_run n t {c with checked := true} {r with locals := []} s d hs hd positive divisor
  rw [← body] at run
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter run]
  change internalCallFinish fn [helperRet] r.locals (.returned inner [.word (fork s d)]) = _
  have restore : {inner with locals := r.locals} = r := rfl
  have value : coerceReturnBindingsRef fn.returns inner [.word (fork s d)] = .ok [.word (fork s d)] := by
    rw [returns]
    simp [coerceReturnBindingsRef, coerceReturnBindingsRef.coerce, Inv32Internal.wordBindings,
      Runtime.derefMemoryValueDeep, Runtime.derefMemoryValueWithFuel, Ty.coerceValue?, Bind.bind, Except.bind]
  simp only [internalCallFinish, List.isEmpty_cons, Bool.false_eq_true, ite_false, value, restore]

/-- The current public getter obtains supply, then invokes the private arithmetic
    helper. Preserve every interaction and the supply read's post-call runtime. -/
theorem getter_run (n : Nat) (t : FunctionTable) (linked : HelperLinked t) (c : Context)
    (r after : Runtime) (i s d : Nat) (hi : i < 2^248) (hs : s < R) (hd : d < R) (positive : 0 < d)
    (events : Trace) (supply : providerReturns (n+3) t c r after i s events)
    (divisor : after.loadImmutableField c "forkThresholdDivisor" = pure (.word d)) :
    Yields (Stmt.eval (n+9) t c (entry r i) getterBody) events (.returned (entry after i) [.word (fork s d)]) := by
  let pre := providerInner r i
  let first := (providerInner after i).declareLocal firstTmp (.word s)
  let saved := first.declareLocal viewName (.word s)
  let last := saved.declareLocal firstTmp (.word (fork s d))
  have upstream := fetch_exec (n+3) t c r after i s hi events supply
  have helper := helper_call n t linked c (Inv32OneArg.temps saved firstTmp helperRet 0 s 0)
    s d hs hd positive rfl divisor
  have computation := Inv32OneArg.execute (n+3) t c saved firstTmp helperRet helperKey .uint256 .uint256
    (word viewName) s (fork s d) (by decide) (by decide) (by rw [Ty.coerceValue?]) (by rw [Ty.defaultValue])
    (Inv32Guards.clean _ _ _ _ _ hs (Inv32Guards.readWord _ _ _ _ _ rfl)) helper
  have copied := Inv32Temps.temp (n+5) t c first viewName firstTmp s hs rfl
  have result := Inv32CompareValues.retOne (n+5) t c last (word firstTmp) (fork s d)
    (Inv32Guards.clean _ _ _ _ _ (fork_fits s d hs positive) (Inv32Guards.readWord _ _ _ _ _ rfl))
  have suffix := (Inv32FloorStart.seqStep _ _ _ _ _ _ _ copied).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ (Inv32FloorStart.zero (n+5) t c saved firstTmp)).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ computation).trans
      (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ result)))
  have inside : Yields (Stmt.eval (n+7) t c (entry r i).pushScope.pushScope (.block steps)) events
      (.returned (entry after i).pushScope.pushScope [.word (fork s d)]) := by
    apply blockTrace (v := .returned last [.word (fork s d)])
    exact pureHead (Inv32FloorStart.zero (n+5) t c pre firstTmp) (nextTrace upstream suffix)
  have middle : Yields (Stmt.eval (n+8) t c (entry r i).pushScope (.block [.block steps])) events
      (.returned (entry after i).pushScope [.word (fork s d)]) := by
    apply blockTrace (v := .returned (entry after i).pushScope.pushScope [.word (fork s d)])
    exact stopTrace inside []
  let outer := (entry r i).pushScope
  have normalize := Inv32Assign.scalarCast (n+7) t c outer outer uid i i .uintCleanup 248 (.var uid)
    rfl (cleanId c outer i hi rfl) (by
      simp [outer, entry, Runtime.withFrame, Runtime.pushScope, Runtime.assignLocal?, Runtime.lookupLocal?,
        LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?, Value.coerceLike?])
  have skip : Stmt.eval (n+8) t c outer .skip = pure (.normal outer) := by rw [Stmt.eval]
  apply blockTrace (v := .returned (entry after i).pushScope [.word (fork s d)])
  exact pureHead normalize (pureHead skip (stopTrace middle []))

end Inv40.Main
