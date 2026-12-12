import QuoteWrapperArithmetic
import QuoteWrapperMath
import QuoteWrapperPrefix

set_option maxHeartbeats 6000000
set_option maxRecDepth 8192

namespace Inv54.QuoteWrapper

open SolidCore.Solidity SolidCore.Solidity.Source Inv54.QuoteRead Inv18.PublicView

/-- Kernel lookup premises for the three library calls used by the wrapper. -/
structure MinBinding (table : FunctionTable) : Prop where
  min : table.lookup? minKey = some minFunction
  ternary : table.lookup? ternaryKey = some ternaryFunction
  safeCast : table.lookup? safeCastKey = some safeCastFunction

private theorem then_pure {α β : Type} (value : α) (next : α → SolI β) :
    (pure value >>= next) = next value := rfl

private theorem caught_pure {α : Type} (value : α) :
    (pure value : SolI α).caught = pure (.ok value) := rfl

theorem block_of (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt : Runtime) (stmts : List Source.Stmt) (result : Result)
    (run : Stmt.evalList fuel table ctx rt.pushScope stmts = pure result) :
    Stmt.eval (fuel + 1) table ctx rt (.block stmts) =
      pure (result.mapRuntime Runtime.popScope) := by
  simp only [Stmt.eval, run, then_pure]

theorem next_of (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt after : Runtime) (stmt : Source.Stmt) (rest : List Source.Stmt)
    (run : Stmt.eval fuel table ctx rt stmt = pure (.normal after)) :
    Stmt.evalList fuel table ctx rt (stmt :: rest) = Stmt.evalList fuel table ctx after rest := by
  rw [Stmt.evalList, run]
  rfl

theorem declare_of (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt : Runtime) (ty : Source.Ty) (name : String) (expr : Source.Expr) (v : Source.Value)
    (read : expr.eval ctx rt = pure (v, rt)) (coerce : ty.coerceValue? v = some v) :
    Stmt.eval (fuel + 1) table ctx rt (.varDecl ty name (some expr)) =
      pure (.normal (rt.declareLocal name v)) := by
  simp only [Stmt.eval, read, caught_pure, then_pure, coerce]

private theorem resolve_word (ctx : Context) (rt : Runtime) (name : String) (word : Nat)
    (lookup : rt.lookupLocal? name = some (.word word)) :
    (LValue.var name).resolveWithRuntime ctx rt = pure (.local name, rt) := by
  change Source.Expr.resolveLValueFuel 2 ctx rt (.var name) = _
  simp [Source.Expr.resolveLValueFuel, Runtime.lookupStorageBase?, lookup]

private theorem assign_clean (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt : Runtime) (name : String) (word : Nat)
    (lookup : rt.lookupLocal? name = some (.word word))
    (read : (clean (.var name)).eval ctx rt = pure (.word word, rt))
    (same : ResolvedLValue.write ctx rt (.local name) (.word word) = .ok rt) :
    Stmt.eval (fuel + 1) table ctx rt (.assign (.var name) (clean (.var name))) =
      pure (.normal rt) := by
  simp only [Stmt.eval, clean] at read ⊢
  simp [LValue.wantsMemoryRefRhs, Runtime.lookupMemoryRef?, lookup, read, caught_pure, then_pure,
    resolve_word ctx rt name word lookup, same]

theorem assign_var (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt after : Runtime) (name source : String) (word : Nat)
    (target : rt.lookupLocal? name = some (.word 0))
    (rhs : rt.lookupLocal? source = some (.word word))
    (write : ResolvedLValue.write ctx rt (.local name) (.word word) = .ok after) :
    Stmt.eval (fuel + 1) table ctx rt (.assign (.var name) (.var source)) =
      pure (.normal after) := by
  have read : (Source.Expr.var source).eval ctx rt = pure (.word word, rt) := by
    change (Source.Expr.var source).evalFuel 2 ctx rt = _
    simp only [Source.Expr.evalFuel, Runtime.lookupStorageBase?, rhs]
    rfl
  simp [Stmt.eval, LValue.wantsMemoryRefRhs, Runtime.lookupMemoryRef?, Runtime.lookupStorageBase?,
    target, rhs, read, caught_pure, then_pure, resolve_word ctx rt name 0 target, write]

private theorem return_clean (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt : Runtime) (expr : Source.Expr) (word : Nat)
    (read : (clean expr).eval ctx rt = pure (.word word, rt)) :
    Stmt.eval (fuel + 1) table ctx rt (.returnValues [clean expr]) =
      pure (.returned rt [.word word]) := by
  have evaluated : Source.Expr.evalReturnList ctx rt [clean expr] = pure ([.word word], rt) := by
    unfold Source.Expr.evalReturnList
    change (do
      let (v, after) ← (clean expr).eval ctx rt
      pure ([v], after)) = _
    rw [read]
    rfl
  simp only [Stmt.eval, evaluated, caught_pure, then_pure]

private theorem capture_of (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt after : Runtime) (name target : String) (args : List Source.Expr)
    (values : List Source.Value) (fn : InternalFunction) (frame : Frame) (result : Result)
    (evaluated : Source.Expr.evalRefArgList ctx rt args = pure (values, rt))
    (lookup : table.lookup? name = some fn)
    (initial : fn.initialFrame? values = some frame)
    (body : Stmt.eval fuel table {ctx with checked := true}
      {rt with locals := [frame]} fn.body = pure result)
    (finish : internalCallFinish fn [target] rt.locals result = pure (.normal after)) :
    Stmt.eval (fuel + 2) table ctx rt (captureWordCall name args target) =
      pure (.normal after) := by
  unfold captureWordCall
  simp only [Stmt.eval, eval_framed_call fuel table ctx rt name args [target] values fn frame
    evaluated lookup initial, body, then_pure, finish]

private theorem clean_var (ctx : Context) (rt : Runtime) (name : String) (word : BitVec 256)
    (lookup : rt.lookupLocal? name = some (.word word.toNat)) :
    (clean (.var name)).eval ctx rt = pure (.word word.toNat, rt) := by
  apply eval_cleanup_word 2
  rw [Source.Expr.evalFuel]
  simp only [Runtime.lookupStorageBase?, lookup]
  rfl

private theorem eval_less (ctx : Context) (rt : Runtime) (a b : BitVec 256)
    (la : rt.lookupLocal? "a" = some (.word a.toNat))
    (lb : rt.lookupLocal? "b" = some (.word b.toNat)) :
    (Source.Expr.binary .lt (clean (.var "a")) (clean (.var "b"))).eval ctx rt =
      pure (.word (boolWord (decide (a.toNat < b.toNat))), rt) := by
  have operation : Source.BinaryOp.apply ctx.checked .lt (.word a.toNat) (.word b.toNat) =
        .ok (.word (boolWord (decide (a.toNat < b.toNat)))) := by
    simp only [Source.BinaryOp.apply, Source.Value.forceAbiLazy, Source.BinaryOp.applyWord,
      Source.BinaryOp.preservesFixedBytesWidth, Bind.bind, Except.bind]
    have val (word : BitVec 256) : (Shared.toEvmWord word.toNat).val.val = word.toNat := by
      change (word.toNat % 2^256) % 2^256 = word.toNat
      rw [Nat.mod_eq_of_lt word.isLt, Nat.mod_eq_of_lt word.isLt]
    have cmp : Shared.toEvmWord a.toNat < Shared.toEvmWord b.toNat ↔ a.toNat < b.toNat := by
      change (Shared.toEvmWord a.toNat).val.val < (Shared.toEvmWord b.toNat).val.val ↔ _
      rw [val, val]
    unfold Shared.ltWord Shared.liftEvmBinary EvmYul.UInt256.lt
    by_cases h : a.toNat < b.toNat
    · rw [decide_eq_true (cmp.mpr h), decide_eq_true h]
      rfl
    · rw [decide_eq_false (fun n => h (cmp.mp n)), decide_eq_false h]
      rfl
  change (Source.Expr.binary .lt (clean (.var "a")) (clean (.var "b"))).evalFuel 4 ctx rt = _
  rw [Source.Expr.evalFuel]
  · have aRead := clean_var ctx rt "a" a la
    have bRead := clean_var ctx rt "b" b lb
    change (clean (.var "a")).evalFuel 3 ctx rt = _ at aRead
    change (clean (.var "b")).evalFuel 3 ctx rt = _ at bRead
    simp only [aRead, bRead, then_pure, operation]
    rfl
  all_goals intro impossible; cases impossible

private theorem skip_of (fuel : Nat) (table : FunctionTable) (ctx : Context) (rt : Runtime) :
    Stmt.eval (fuel + 1) table ctx rt .skip = pure (.normal rt) := by
  simp only [Stmt.eval]

theorem default_word (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt : Runtime) (name : String) :
    Stmt.eval (fuel + 1) table ctx rt (.varDecl .uint256 name none) =
      pure (.normal (rt.declareLocal name (.word 0))) := by
  simp only [Stmt.eval, Source.Ty.defaultValue]

private theorem finish_word (fn : InternalFunction) (name : String) (rest : Frame)
    (tail : LocalEnv) (rt : Runtime) (word : Nat)
    (coerced : coerceReturnBindingsRef fn.returns rt [.word word] = .ok [.word word]) :
    internalCallFinish fn [name] (((name, .word 0) :: rest) :: tail)
      (.returned rt [.word word]) =
        pure (.normal {rt with locals := ((name, .word word) :: rest) :: tail}) := by
  simp [internalCallFinish, coerced, internalCallAssign, Runtime.assignNamedValuesRef?,
    Runtime.assignLocalRefAware?, Runtime.assignLocal?, Runtime.lookupLocal?,
    LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?, Source.Value.coerceLike?]

private def ternaryFrame (flag : Bool) (a b : BitVec 256) : Frame :=
  [("condition", .word (boolWord flag)), ("a", .word a.toNat), ("b", .word b.toNat),
    ("_ret0", .word 0)]

private def minFrame (a b : BitVec 256) : Frame :=
  [("a", .word a.toNat), ("b", .word b.toNat), ("_ret0", .word 0)]

private theorem coerce_word (word : Nat) :
    Source.Ty.uint256.coerceValue? (.word word) = some (.word word) := rfl

private theorem coerce_flag (flag : Bool) :
    Source.Ty.bool.coerceValue? (.word (boolWord flag)) = some (.word (boolWord flag)) := by
  have zero : wordEq 0 0 = true := by decide +kernel
  have one : wordEq 1 1 = true := by decide +kernel
  cases flag <;> simp [boolWord, Source.Ty.coerceValue?, zero, one]

private theorem safeCast_capture (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt : Runtime) (binding : MinBinding table) (flag : Bool) :
    let name := "_ret___library_SafeCast_toUint_0"
    let before := rt.withFrame [(name, .word 0), ("_ic_arg_0", .word (boolWord flag))]
    Stmt.eval (fuel + 8) table ctx before (captureWordCall safeCastKey [.var "_ic_arg_0"] name) =
      pure (.normal (rt.withFrame [(name, .word (boolWord flag)), ("_ic_arg_0", .word (boolWord flag))])) := by
  intro name before
  let frame : Frame := [("b", .word (boolWord flag)), ("u", .word 0)]
  let after := {before with locals := [[("b", .word (boolWord flag)), ("u", .word (boolWord flag))]]}
  have initial : safeCastFunction.initialFrame? [.word (boolWord flag)] = some frame := by
    simp [InternalFunction.initialFrame?, safeCastFunction, frame, BindingDecl.bindArgsRef?,
      BindingDecl.bindArgRef?, BindingDecl.bindArg?, coerce_flag, Bind.bind, Option.bind,
      InternalFunction.returnDefaultBindings, BindingDecl.defaultBinding, Source.Ty.defaultValue]
  refine capture_of (fuel + 6) table ctx before _ safeCastKey name _ _ safeCastFunction frame
    (.normal after) rfl binding.safeCast initial (eval_safeCast fuel table _ before flag) ?_
  simp [internalCallFinish, safeCastFunction, collectReturnBindingsRef, collectReturnBindingsRef.collect, after, before, name,
    Runtime.withFrame, Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?,
    Runtime.derefMemoryValueDeep, Runtime.derefMemoryValueWithFuel, Bind.bind, Except.bind,
    Source.Ty.coerceValue?, internalCallAssign, Runtime.assignNamedValuesRef?, Runtime.assignLocalRefAware?,
    Runtime.assignLocal?, LocalEnv.assign?, Frame.assign?, Source.Value.coerceLike?]

private theorem eval_ternary_body (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt : Runtime) (binding : MinBinding table) (a b : BitVec 256) :
    let flag := decide (a.toNat < b.toNat)
    let before := {rt with locals := [ternaryFrame flag a b]}
    Stmt.eval (fuel + 13) table ctx before ternaryFunction.body =
      pure (.returned before [.word (mathMin a b).toNat]) := by
  intro flag before
  let outer := before.pushScope
  let middle := outer.pushScope
  let inside := middle.pushScope
  let uncheckedCtx := {ctx with checked := false}
  let hoist := "_sol_hoist_0"
  let ret := "_ret___library_SafeCast_toUint_0"
  let zero := inside.declareLocal hoist (.word 0)
  let bit := boolWord flag
  let done := inside.declareLocal hoist (.word bit)
  let nested : Source.Stmt := .block [
    .varDecl .bool "_ic_arg_0" (some (.var "condition")),
    .varDecl .uint256 ret none,
    captureWordCall safeCastKey [.var "_ic_arg_0"] ret,
    .assign (.var hoist) (.var ret)]
  have declareFlag := declare_of (fuel + 7) table uncheckedCtx zero.pushScope .bool "_ic_arg_0"
    (.var "condition") (.word bit) rfl (coerce_flag flag)
  have assign := assign_var (fuel + 7) table uncheckedCtx
    (zero.withFrame [(ret, .word bit), ("_ic_arg_0", .word bit)])
    (done.withFrame [(ret, .word bit), ("_ic_arg_0", .word bit)]) hoist ret bit rfl rfl (by
      simp [zero, done, Runtime.withFrame, Runtime.declareLocal, LocalEnv.declare, inside,
        Runtime.pushScope, ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?,
        LocalEnv.lookup?, Frame.lookup?, LocalEnv.assign?, Frame.assign?, hoist, ret, Source.Value.coerceLike?])
  have nestedRun : Stmt.eval (fuel + 9) table uncheckedCtx zero nested = pure (.normal done) := by
    unfold nested
    refine block_of _ _ _ _ _ (.normal (done.withFrame [(ret, .word bit), ("_ic_arg_0", .word bit)])) ?_
    rw [next_of _ _ _ _ _ _ _ declareFlag,
      next_of _ _ _ _ _ _ _ (default_word (fuel + 7) table uncheckedCtx _ ret)]
    change Stmt.evalList (fuel + 8) table uncheckedCtx
      (zero.withFrame [(ret, .word 0), ("_ic_arg_0", .word bit)]) _ = _
    rw [next_of _ _ _ _ _ _ _ (safeCast_capture fuel table uncheckedCtx zero binding flag),
      next_of _ _ _ _ _ _ _ assign]
    simp only [Stmt.evalList]
  have expr := eval_min_ternary_expr uncheckedCtx done a b rfl rfl rfl rfl
  have retRun : Stmt.eval (fuel + 9) table uncheckedCtx done (.returnValues [ternaryExpr]) =
      pure (.returned done [.word (mathMin a b).toNat]) :=
    return_clean (fuel + 8) table uncheckedCtx done _ _ expr
  let body : Source.Stmt :=
    .block [.varDecl .uint256 hoist none, nested, .returnValues [ternaryExpr]]
  have bodyRun : Stmt.eval (fuel + 10) table uncheckedCtx middle body =
      pure (.returned middle [.word (mathMin a b).toNat]) := by
    unfold body
    refine block_of _ _ _ _ _ (.returned done [.word (mathMin a b).toNat]) ?_
    rw [next_of _ _ _ _ _ _ _ (default_word (fuel + 8) table uncheckedCtx inside hoist),
      next_of _ _ _ _ _ _ _ nestedRun]
    simp only [Stmt.evalList, retRun, then_pure]
  have uncheckedRun : Stmt.eval (fuel + 11) table ctx middle (.unchecked body) =
      pure (.returned middle [.word (mathMin a b).toNat]) := by
    rw [Stmt.eval]
    exact bodyRun
  have middleRun : Stmt.eval (fuel + 12) table ctx outer (.block [.unchecked body]) =
      pure (.returned outer [.word (mathMin a b).toNat]) := by
    refine block_of _ _ _ _ _ (.returned middle [.word (mathMin a b).toNat]) ?_
    change Stmt.evalList (fuel + 11) table ctx middle [.unchecked body] = _
    rw [Stmt.evalList, uncheckedRun]
    rfl
  change Stmt.eval (fuel + 13) table ctx before (.block [
    .skip, .assign (.var "a") (clean (.var "a")), .assign (.var "b") (clean (.var "b")),
    .skip, .block [.unchecked body]]) = _
  refine block_of _ _ _ _ _ (.returned outer [.word (mathMin a b).toNat]) ?_
  change Stmt.evalList (fuel + 12) table ctx outer _ = _
  have cleanA := assign_clean (fuel + 11) table ctx outer "a" a.toNat rfl
    (clean_var ctx outer "a" a rfl) (by
      simp [outer, before, Runtime.pushScope, ternaryFrame, ResolvedLValue.write,
        Runtime.assignLocal?, Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?,
        LocalEnv.assign?, Frame.assign?, Source.Value.coerceLike?])
  have cleanB := assign_clean (fuel + 11) table ctx outer "b" b.toNat rfl
    (clean_var ctx outer "b" b rfl) (by
      simp [outer, before, Runtime.pushScope, ternaryFrame, ResolvedLValue.write,
        Runtime.assignLocal?, Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?,
        LocalEnv.assign?, Frame.assign?, Source.Value.coerceLike?])
  rw [next_of _ _ _ _ _ _ _ (skip_of (fuel + 11) table ctx outer),
    next_of _ _ _ _ _ _ _ cleanA, next_of _ _ _ _ _ _ _ cleanB,
    next_of _ _ _ _ _ _ _ (skip_of (fuel + 11) table ctx outer), Stmt.evalList, middleRun]
  rfl

private theorem ternary_capture (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt : Runtime) (binding : MinBinding table) (a b : BitVec 256) :
    let flag := decide (a.toNat < b.toNat)
    let name := "_ret___library_Math_ternary_0"
    let args : Frame := [("_ic_arg_2", .word b.toNat), ("_ic_arg_1", .word a.toNat),
      ("_ic_arg_0", .word (boolWord flag))]
    Stmt.eval (fuel + 15) table ctx (rt.withFrame ((name, .word 0) :: args))
      (captureWordCall ternaryKey [.var "_ic_arg_0", .var "_ic_arg_1", .var "_ic_arg_2"] name) =
        pure (.normal (rt.withFrame ((name, .word (mathMin a b).toNat) :: args))) := by
  intro flag name args
  let before := rt.withFrame ((name, .word 0) :: args)
  let frame := ternaryFrame flag a b
  let result := Result.returned {before with locals := [frame]} [.word (mathMin a b).toNat]
  have initial : ternaryFunction.initialFrame? [.word (boolWord flag), .word a.toNat, .word b.toNat] =
      some frame := by
    simp [InternalFunction.initialFrame?, ternaryFunction, frame, ternaryFrame,
      BindingDecl.bindArgsRef?, BindingDecl.bindArgRef?, BindingDecl.bindArg?, coerce_flag,
      coerce_word, Bind.bind, Option.bind, InternalFunction.returnDefaultBindings,
      BindingDecl.defaultBinding, Source.Ty.defaultValue]
  refine capture_of (fuel + 13) table ctx before _ ternaryKey name _ _ ternaryFunction frame
    result rfl binding.ternary initial (eval_ternary_body fuel table _ before binding a b) ?_
  apply finish_word
  simp [ternaryFunction, coerceReturnBindingsRef, coerceReturnBindingsRef.coerce,
    Runtime.derefMemoryValueDeep, Runtime.derefMemoryValueWithFuel, Bind.bind, Except.bind,
    Source.Ty.coerceValue?]

private theorem eval_min_body (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt : Runtime) (binding : MinBinding table) (a b : BitVec 256) :
    let before := {rt with locals := [minFrame a b]}
    Stmt.eval (fuel + 18) table ctx before minFunction.body =
      pure (.returned before [.word (mathMin a b).toNat]) := by
  intro before
  let outer := before.pushScope
  let middle := outer.pushScope
  let hoist := "_sol_hoist_0"
  let ret := "_ret___library_Math_ternary_0"
  let zero := middle.declareLocal hoist (.word 0)
  let result := (mathMin a b).toNat
  let done := middle.declareLocal hoist (.word result)
  let flag := decide (a.toNat < b.toNat)
  let test := Source.Expr.binary .lt (clean (.var "a")) (clean (.var "b"))
  let args : Frame := [("_ic_arg_2", .word b.toNat), ("_ic_arg_1", .word a.toNat),
    ("_ic_arg_0", .word (boolWord flag))]
  let nested : Source.Stmt := .block [
    .varDecl .bool "_ic_arg_0" (some test),
    .varDecl .uint256 "_ic_arg_1" (some (clean (.var "a"))),
    .varDecl .uint256 "_ic_arg_2" (some (clean (.var "b"))),
    .varDecl .uint256 ret none,
    captureWordCall ternaryKey [.var "_ic_arg_0", .var "_ic_arg_1", .var "_ic_arg_2"] ret,
    .assign (.var hoist) (.var ret)]
  let one := zero.withFrame [("_ic_arg_0", .word (boolWord flag))]
  let two := one.declareLocal "_ic_arg_1" (.word a.toNat)
  have declTest := declare_of (fuel + 14) table ctx zero.pushScope .bool "_ic_arg_0" test
    (.word (boolWord flag)) (eval_less ctx zero.pushScope a b rfl rfl) (coerce_flag flag)
  have declA := declare_of (fuel + 14) table ctx one .uint256 "_ic_arg_1" (clean (.var "a"))
    (.word a.toNat) (clean_var ctx one "a" a rfl) rfl
  have declB := declare_of (fuel + 14) table ctx two .uint256 "_ic_arg_2" (clean (.var "b"))
    (.word b.toNat) (clean_var ctx two "b" b rfl) rfl
  have assign := assign_var (fuel + 14) table ctx
    (zero.withFrame ((ret, .word result) :: args))
    (done.withFrame ((ret, .word result) :: args)) hoist ret result rfl rfl (by
      simp [zero, done, Runtime.withFrame, Runtime.declareLocal, LocalEnv.declare, middle,
        Runtime.pushScope, ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?,
        args, hoist, ret, LocalEnv.lookup?, Frame.lookup?, LocalEnv.assign?, Frame.assign?,
        Source.Value.coerceLike?])
  have nestedRun : Stmt.eval (fuel + 16) table ctx zero nested = pure (.normal done) := by
    unfold nested
    refine block_of _ _ _ _ _ (.normal (done.withFrame ((ret, .word result) :: args))) ?_
    rw [next_of _ _ _ _ _ _ _ declTest]
    change Stmt.evalList (fuel + 15) table ctx one _ = _
    rw [next_of _ _ _ _ _ _ _ declA]
    change Stmt.evalList (fuel + 15) table ctx two _ = _
    rw [next_of _ _ _ _ _ _ _ declB,
      next_of _ _ _ _ _ _ _ (default_word (fuel + 14) table ctx _ ret)]
    change Stmt.evalList (fuel + 15) table ctx (zero.withFrame ((ret, .word 0) :: args)) _ = _
    rw [next_of _ _ _ _ _ _ _ (ternary_capture fuel table ctx zero binding a b),
      next_of _ _ _ _ _ _ _ assign]
    simp only [Stmt.evalList]
  have retRun := return_clean (fuel + 15) table ctx done (.var hoist) result
    (clean_var ctx done hoist (mathMin a b) rfl)
  let body : Source.Stmt := .block [
    .varDecl .uint256 hoist none, nested, .returnValues [clean (.var hoist)]]
  have bodyRun : Stmt.eval (fuel + 17) table ctx outer body =
      pure (.returned outer [.word result]) := by
    unfold body
    refine block_of _ _ _ _ _ (.returned done [.word result]) ?_
    rw [next_of _ _ _ _ _ _ _ (default_word (fuel + 15) table ctx middle hoist),
      next_of _ _ _ _ _ _ _ nestedRun]
    simp only [Stmt.evalList, retRun, then_pure]
  change Stmt.eval (fuel + 18) table ctx before (.block [
    .assign (.var "a") (clean (.var "a")), .assign (.var "b") (clean (.var "b")), .skip, body]) = _
  refine block_of _ _ _ _ _ (.returned outer [.word result]) ?_
  change Stmt.evalList (fuel + 17) table ctx outer _ = _
  have cleanA := assign_clean (fuel + 16) table ctx outer "a" a.toNat rfl
    (clean_var ctx outer "a" a rfl) (by
      simp [outer, before, Runtime.pushScope, minFrame, ResolvedLValue.write,
        Runtime.assignLocal?, Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?,
        LocalEnv.assign?, Frame.assign?, Source.Value.coerceLike?])
  have cleanB := assign_clean (fuel + 16) table ctx outer "b" b.toNat rfl
    (clean_var ctx outer "b" b rfl) (by
      simp [outer, before, Runtime.pushScope, minFrame, ResolvedLValue.write,
        Runtime.assignLocal?, Runtime.lookupLocal?, LocalEnv.lookup?, Frame.lookup?,
        LocalEnv.assign?, Frame.assign?, Source.Value.coerceLike?])
  rw [next_of _ _ _ _ _ _ _ cleanA, next_of _ _ _ _ _ _ _ cleanB,
    next_of _ _ _ _ _ _ _ (skip_of (fuel + 16) table ctx outer), Stmt.evalList, bodyRun]
  rfl

private theorem min_capture (fuel : Nat) (table : FunctionTable) (ctx : Context)
    (rt : Runtime) (binding : MinBinding table) (a b : BitVec 256) :
    let name := "_ret___library_Math_min_0"
    let args : Frame := [("_ic_arg_1", .word b.toNat), ("_ic_arg_0", .word a.toNat)]
    Stmt.eval (fuel + 20) table ctx (rt.withFrame ((name, .word 0) :: args))
      (captureWordCall minKey [.var "_ic_arg_0", .var "_ic_arg_1"] name) =
        pure (.normal (rt.withFrame ((name, .word (mathMin a b).toNat) :: args))) := by
  intro name args
  let before := rt.withFrame ((name, .word 0) :: args)
  let frame := minFrame a b
  let result := Result.returned {before with locals := [frame]} [.word (mathMin a b).toNat]
  have initial : minFunction.initialFrame? [.word a.toNat, .word b.toNat] = some frame := by
    simp [InternalFunction.initialFrame?, minFunction, frame, minFrame,
      BindingDecl.bindArgsRef?, BindingDecl.bindArgRef?, BindingDecl.bindArg?, Source.Ty.coerceValue?,
      Bind.bind, Option.bind, InternalFunction.returnDefaultBindings, BindingDecl.defaultBinding,
      Source.Ty.defaultValue]
  refine capture_of (fuel + 18) table ctx before _ minKey name _ _ minFunction frame
    result rfl binding.min initial (eval_min_body fuel table _ before binding a b) ?_
  apply finish_word
  simp [minFunction, coerceReturnBindingsRef, coerceReturnBindingsRef.coerce,
    Runtime.derefMemoryValueDeep, Runtime.derefMemoryValueWithFuel, Bind.bind, Except.bind,
    Source.Ty.coerceValue?]

def boundRuntime (contract : Contract) (state : State) (key : BitVec 256) : Runtime :=
  ((entryRuntime contract state key).pushScope.pushScope).declareLocal
    "bid" (.storageSlotRef (bidSlot key) bidLayout)

def minRuntime (contract : Contract) (state : State) (key : BitVec 256) (word : Nat) : Runtime :=
  (boundRuntime contract state key).declareLocal "_sol_hoist_0" (.word word)

def capacityRuntime (contract : Contract) (state : State) (key : BitVec 256) (word : Nat) : Runtime :=
  (minRuntime contract state key word).declareLocal "capacity" (.word word)

theorem capacity_preserves_caller (contract : Contract) (state : State) (key : BitVec 256) (word : Nat) :
    let ready := capacityRuntime contract state key word
    ready.state = (boundRuntime contract state key).state ∧
    ready.lookupStorageBase? "bid" =
      (boundRuntime contract state key).lookupStorageBase? "bid" ∧
    ready.lookupLocal? "capacity" = some (.word word) :=
  ⟨rfl, rfl, rfl⟩

/-- Evaluating the successful minimum block and capacity declaration updates
    only the two caller locals. The scoped arguments and return slots disappear. -/
theorem eval_capacity_stage (fuel : Nat) (model : TypeCheck.CheckedContract)
    (binding : WrapperBinding model) (library : MinBinding model.core.table)
    (state : State) (key : BitVec 256) (q : Nat)
    (division : checkedDiv true (readScalars (stateMemory state)).inventoryAttoRep.toNat
      (bidWord (stateMemory state) key 2).toNat = .ok q) :
    let limit := mathMin (readScalars (stateMemory state)).targetLots (BitVec.ofNat 256 q)
    let after := minRuntime model.core state key limit.toNat
    Stmt.eval (fuel + 21) model.core.table (entryContext model.core key)
      (minRuntime model.core state key 0) minBlock = pure (.normal after) ∧
    Stmt.eval (fuel + 21) model.core.table (entryContext model.core key)
      after capacityDecl = pure (.normal (capacityRuntime model.core state key limit.toNat)) := by
  intro limit after
  let ctx := entryContext model.core key
  let table := model.core.table
  let before := minRuntime model.core state key 0
  let a := (readScalars (stateMemory state)).targetLots
  let b := BitVec.ofNat 256 q
  let ret := "_ret___library_Math_min_0"
  let target := before.withFrame [("_ic_arg_0", .word a.toNat)]
  let args : Frame := [("_ic_arg_1", .word q), ("_ic_arg_0", .word a.toNat)]
  have qFits : q < 2 ^ 256 := by
    unfold checkedDiv at division
    split at division
    · cases division
    · cases division
      exact Nat.mod_lt _ (by decide)
  have bNat : b.toNat = q := Nat.mod_eq_of_lt qFits
  have declTarget := declare_of (fuel + 19) table ctx before.pushScope .uint256 "_ic_arg_0"
    (clean (scalar "targetLots")) (.word a.toNat)
    (eval_clean_scalar 1 ctx before.pushScope "targetLots" 2 (binding.target key)) rfl
  have aliasReady : target.lookupStorageBase? "bid" =
      some (.slot (mappingBase key (BitVec.ofNat 256 Inv51.Storage.bidsSlot)).toNat bidLayout) := by
    rw [model_slot]
    rfl
  have quotient := eval_min_quotient_arg ctx target key (binding.inventory key) aliasReady
  change (clean (clean quotientExpr)).eval ctx target =
    (match checkedDiv true (readScalars (stateMemory state)).inventoryAttoRep.toNat
      (bidWord (stateMemory state) key 2).toNat with
    | .ok word => pure (.word word, target)
    | .error err => throw (.revert err)) at quotient
  rw [division] at quotient
  have declQuotient := declare_of (fuel + 19) table ctx target .uint256 "_ic_arg_1"
    (clean (clean quotientExpr)) (.word q) quotient rfl
  have captured := min_capture fuel table ctx before library a b
  change Stmt.eval (fuel + 20) table ctx
    (before.withFrame [(ret, .word 0), ("_ic_arg_1", .word b.toNat), ("_ic_arg_0", .word a.toNat)]) _ =
      pure (.normal (before.withFrame
        [(ret, .word limit.toNat), ("_ic_arg_1", .word b.toNat), ("_ic_arg_0", .word a.toNat)])) at captured
  rw [bNat] at captured
  have assign := assign_var (fuel + 19) table ctx
    (before.withFrame ((ret, .word limit.toNat) :: args))
    (after.withFrame ((ret, .word limit.toNat) :: args))
    "_sol_hoist_0" ret limit.toNat rfl rfl (by
      simp [before, after, minRuntime, boundRuntime, Runtime.withFrame, Runtime.declareLocal,
        LocalEnv.declare, Runtime.pushScope, ResolvedLValue.write, Runtime.assignLocal?,
        Runtime.lookupLocal?, args, ret, LocalEnv.lookup?, Frame.lookup?, LocalEnv.assign?,
        Frame.assign?, Source.Value.coerceLike?])
  constructor
  · unfold minBlock
    refine block_of _ _ _ _ _ (.normal (after.withFrame ((ret, .word limit.toNat) :: args))) ?_
    rw [next_of _ _ _ _ _ _ _ declTarget]
    change Stmt.evalList (fuel + 20) table ctx target _ = _
    rw [next_of _ _ _ _ _ _ _ declQuotient,
      next_of _ _ _ _ _ _ _ (default_word (fuel + 19) table ctx _ ret)]
    change Stmt.evalList (fuel + 20) table ctx (before.withFrame ((ret, .word 0) :: args)) _ = _
    rw [next_of _ _ _ _ _ _ _ captured, next_of _ _ _ _ _ _ _ assign]
    simp only [Stmt.evalList]
  · exact eval_capacity_decl (fuel + 20) table ctx after limit rfl

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.capacity_preserves_caller
#print axioms Inv54.QuoteWrapper.eval_capacity_stage
