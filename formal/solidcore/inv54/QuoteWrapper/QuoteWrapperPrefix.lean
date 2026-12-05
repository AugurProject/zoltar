import QuoteWrapperBody

set_option maxHeartbeats 3000000
set_option maxRecDepth 8192

namespace Inv54.QuoteWrapper

open SolidCore.Solidity SolidCore.Solidity.Source Inv54.QuoteRead

private theorem then_pure {α β : Type} (value : α) (next : α → SolI β) :
    (pure value >>= next) = next value := rfl

private theorem caught_pure {α : Type} (value : α) :
    (pure value : SolI α).caught = pure (.ok value) := rfl

theorem eval_framed_call (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (name : String) (args : List Source.Expr) (targets : List String)
    (values : List Source.Value) (fn : InternalFunction) (frame : Frame)
    (evaluated : Source.Expr.evalRefArgList context runtime args = pure (values, runtime))
    (lookup : table.lookup? name = some fn)
    (initial : fn.initialFrame? values = some frame) :
    Stmt.eval (fuel + 1) table context runtime (.internalCall targets name args) =
      (do
        let result ← Stmt.eval fuel table { context with checked := true }
          { runtime with locals := [frame] } fn.body
        internalCallFinish fn targets runtime.locals result) := by
  rw [Stmt.eval]
  simp only [evaluated, caught_pure, then_pure, lookup, internalCallEnter?, initial]

theorem eval_prefix_args (context : Context) (runtime : Runtime) (key : BitVec 256)
    (localWord : runtime.lookupLocal? "_ic_arg_0" = some (.word key.toNat)) :
    Source.Expr.evalRefArgList context runtime [.var "_ic_arg_0"] =
      pure ([.word key.toNat], runtime) := by
  have wordRead : Source.Expr.evalFuel 2 context runtime (.var "_ic_arg_0") =
      pure (.word key.toNat, runtime) := by
    rw [Source.Expr.evalFuel]
    simp only [Runtime.lookupStorageBase?, localWord]
    rfl
  have arg : Source.Expr.evalRefArg context runtime (.var "_ic_arg_0") =
      pure (.word key.toNat, runtime) := by
    unfold Source.Expr.evalRefArg
    simp only [Runtime.lookupStorageBase?, Runtime.lookupMemoryRef?, localWord]
    exact wordRead
  unfold Source.Expr.evalRefArgList
  change (do
    let (value, after) ← Source.Expr.evalRefArg context runtime (.var "_ic_arg_0")
    pure ([value], after)) = _
  rw [arg]
  rfl


def prefixFrame (key : BitVec 256) : Frame :=
  [("target", .word key.toNat), ("lots", .word 0)]

theorem prefix_frame (fn : InternalFunction) (key : BitVec 256)
    (params : fn.params = [{ name := "target", ty := .uint256 }])
    (returns : fn.returns = [{ name := "lots", ty := .uint256 }]) :
    fn.initialFrame? [.word key.toNat] = some (prefixFrame key) := by
  simp [InternalFunction.initialFrame?, params, returns, BindingDecl.bindArgsRef?,
    BindingDecl.bindArgRef?, BindingDecl.bindArg?, Ty.coerceValue?, Bind.bind, Option.bind,
    InternalFunction.returnDefaultBindings, BindingDecl.defaultBinding, Ty.defaultValue, prefixFrame]

/-- Feed the real call and the isolated call from a common callee result.
    The two body premises express the remaining context and state transport
    at the callee boundary. They refer only to the prefix function. -/
theorem observed_prefix_at_capture (fuel : Nat) (model : TypeCheck.CheckedContract)
    (binding : WrapperBinding model) (state : State) (key : BitVec 256)
    (caller : Runtime) (tail : LocalEnv) (fn : InternalFunction) (frame : Frame)
    (callerLocals : caller.locals =
      [("_ret__bidPrefix_0", .word 0), ("_ic_arg_0", .word key.toNat)] :: tail)
    (lookup : model.core.table.lookup? wrapperPrefixKey = some fn)
    (initial : fn.initialFrame? [.word key.toNat] = some frame)
    (returns : fn.returns = [{ name := "lots", ty := .uint256 }])
    (ahead : BitVec 256) (actual isolated : Runtime)
    (actualBody : Stmt.eval fuel model.core.table { entryContext model.core key with checked := true }
      { caller with locals := [frame] } fn.body = pure (.returned actual [.word ahead.toNat]))
    (isolatedBody : Stmt.eval fuel model.core.table { model.core.context with checked := true }
      { Runtime.ofState state with locals := [frame] } fn.body =
        pure (.returned isolated [.word ahead.toNat])) :
    observedPrefix (fuel + 1) state key.toNat = some ahead.toNat ∧
    Stmt.eval (fuel + 2) model.core.table (entryContext model.core key) caller
      (captureWordCall wrapperPrefixKey [.var "_ic_arg_0"] "_ret__bidPrefix_0") =
        pure (.normal { actual with locals :=
          [("_ret__bidPrefix_0", .word ahead.toNat), ("_ic_arg_0", .word key.toNat)] :: tail }) := by
  let runtime := (Runtime.ofState state).withFrame [("ahead", .word 0)]
  have norm : Shared.norm ahead.toNat = ahead.toNat := Nat.mod_eq_of_lt ahead.isLt
  have callerKey : caller.lookupLocal? "_ic_arg_0" = some (.word key.toNat) := by
    simp [Runtime.lookupLocal?, callerLocals, LocalEnv.lookup?, Frame.lookup?]
  have isoArgs : Source.Expr.evalRefArgList model.core.context runtime [.word key.toNat] =
      pure ([.word key.toNat], runtime) := by
    change (pure ([Source.Value.word (Shared.norm key.toNat)], runtime) : SolI _) = _
    rw [show Shared.norm key.toNat = key.toNat from Nat.mod_eq_of_lt key.isLt]
  have actualArgs := eval_prefix_args (entryContext model.core key) caller key callerKey
  have isoCall := eval_framed_call fuel model.core.table model.core.context
    runtime wrapperPrefixKey [.word key.toNat] ["ahead"] _ fn frame isoArgs lookup initial
  have actCall := eval_framed_call fuel model.core.table (entryContext model.core key)
    caller wrapperPrefixKey [.var "_ic_arg_0"] ["_ret__bidPrefix_0"] _ fn frame actualArgs lookup initial
  have finish (after : Runtime) (name : String) (rest : Frame) (more : LocalEnv) :
      internalCallFinish fn [name] (((name, .word 0) :: rest) :: more)
        (.returned after [.word ahead.toNat]) =
        pure (.normal { after with locals := ((name, .word ahead.toNat) :: rest) :: more }) := by
    simp [internalCallFinish, returns, coerceReturnBindingsRef, coerceReturnBindingsRef.coerce,
      Runtime.derefMemoryValueDeep, Runtime.derefMemoryValueWithFuel, Bind.bind, Except.bind,
      Ty.coerceValue?, internalCallAssign, Runtime.assignNamedValuesRef?, Runtime.assignLocalRefAware?,
      Runtime.assignLocal?, Runtime.lookupLocal?, LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?,
      Frame.assign?, Value.coerceLike?]
  constructor
  · unfold observedPrefix
    rw [binding.checkedModel]
    change (((Stmt.eval (fuel + 1) model.core.table model.core.context runtime
      (.internalCall ["ahead"] wrapperPrefixKey [.word key.toNat])).runWith []).toOption.bind _) = _
    rw [isoCall]
    change ((do
      let result ← Stmt.eval fuel model.core.table { model.core.context with checked := true }
        { Runtime.ofState state with locals := [frame] } fn.body
      internalCallFinish fn ["ahead"] [[("ahead", .word 0)], []] result : SolI Result).runWith []).toOption.bind _ = _
    rw [isolatedBody, then_pure, finish]
    change some (Shared.norm ahead.toNat) = _
    rw [norm]
  · unfold captureWordCall
    rw [Stmt.eval]
    change (do
      let result ← Stmt.eval (fuel + 1) model.core.table (entryContext model.core key) caller
        (.internalCall ["_ret__bidPrefix_0"] wrapperPrefixKey [.var "_ic_arg_0"])
      match result with
      | .returned after values =>
        if values.isEmpty || (["_ret__bidPrefix_0"] : List String).isEmpty then
          pure (Result.normal after)
        else
          match after.assignNamedValues? ["_ret__bidPrefix_0"] values with
          | some updated => pure (Result.normal updated)
          | none => pure (Result.reverted after .typeMismatch)
      | result => pure result) = _
    rw [actCall, actualBody, then_pure, callerLocals, finish]
    rfl

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.eval_framed_call
#print axioms Inv54.QuoteWrapper.eval_prefix_args
#print axioms Inv54.QuoteWrapper.observed_prefix_at_capture

#print axioms Inv54.QuoteWrapper.prefix_frame
