import PrefixReturn

set_option autoImplicit false
set_option maxRecDepth 8192
set_option maxHeartbeats 600000

namespace Inv54.PrefixExecution

open SolidCore.Solidity hiding Word Expr Stmt Ty
open SolidCore.Solidity.Source hiding Word
open Inv54.BidPrefix Inv54.QuoteRead Inv51.Storage

def calleeFrame (state : State) (target : Id) : Runtime :=
  { Runtime.ofState state with locals := [[("target", .word target.toNat), ("lots", .word 0)]] }

private theorem evalList_normal (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime next : Runtime) (stmt : Stmt) (rest : List Stmt)
    (step : Stmt.eval fuel table context runtime stmt = pure (.normal next)) :
    Stmt.evalList fuel table context runtime (stmt :: rest) =
      Stmt.evalList fuel table context next rest := by
  rw [Stmt.evalList, step]
  rfl

private theorem evalList_returned (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime next : Runtime) (stmt : Stmt) (rest : List Stmt) (values : List Value)
    (step : Stmt.eval fuel table context runtime stmt = pure (.returned next values)) :
    Stmt.evalList fuel table context runtime (stmt :: rest) = pure (.returned next values) := by
  rw [Stmt.evalList, step]
  rfl

theorem eval_prefixBody (fuel : Nat) (table : FunctionTable) (context : Context)
    (state : State) (target : Id) (lots ahead : Nat)
    (checkedContext : context.checked = true)
    (rootMeta : context.storageField? "root" = some rootMetadata)
    (nodesMeta : context.storageField? "nodes" = some nodesMetadata)
    (loop : Stmt.evalWhile (fuel+1) table context
      (cursorFrame state target (rootId (stateMemory state)) 0) cursorTest prefixIteration =
      pure (.normal (cursorFrame state target target lots)))
    (sum : add256 lots (rawLots mappingBase (stateMemory state)
      (leftId mappingBase (stateMemory state) target)) = some ahead) :
    Stmt.eval (fuel+4) table context (calleeFrame state target) prefixBody =
      pure (.returned ((cursorFrame state target target lots).popScope.popScope) [.word ahead]) := by
  let outer := (calleeFrame state target).pushScope
  let inner := outer.pushScope
  let root := rootId (stateMemory state)
  let read := Expr.storageRead .ref "root" []
  have rootRead (n : Nat) : Expr.evalFuel (n+1) context inner read =
      pure (.word root.toNat, inner) := by
    have load := load_root context inner rootMeta
    change inner.loadStorageField context "root" = .ok (.word root.toNat) at load
    change (do let value ← inner.loadStorageField context "root"
               pure (value, inner) : SolI (Value × Runtime)) = _
    rw [load]
    rfl
  have declareRoot : Stmt.eval (fuel+2) table context inner
      (.varDecl .uint256 "id" (some (clean read))) =
      pure (.normal (cursorFrame state target root 0)) := by
    rw [Stmt.eval.eq_def]
    have readClean : Expr.eval context inner (clean read) = pure (.word root.toNat, inner) :=
      eval_clean_word 3 context inner read root.toNat (rootRead 2) (cursor_small root)
    change (do
      match ← (Expr.eval context inner (clean read)).caught with
      | .ok (value, rt) =>
        match Ty.coerceValue? .uint256 value with
        | some v => pure (.normal (rt.declareLocal "id" v))
        | none => pure (Result.reverted inner .typeMismatch)
      | .error err => pure (Result.reverted inner err) : SolI Result) = _
    rw [readClean]
    change ((match Ty.coerceValue? .uint256 (.word root.toNat) with
      | some v => pure (Result.normal (inner.declareLocal "id" v))
      | none => pure (Result.reverted inner .typeMismatch)) : SolI Result) = _
    have coerce : Ty.coerceValue? .uint256 (.word root.toNat) = some (.word root.toNat) := by
      rw [Ty.coerceValue?]
    rw [coerce]
    rfl
  have cleanTarget : Stmt.eval (fuel+3) table context outer (cleanVar "target") =
      pure (.normal outer) := by
    have readTarget : Expr.eval context outer (clean (.var "target")) =
        pure (.word target.toNat, outer) :=
      eval_clean_word 2 context outer (.var "target") target.toNat rfl (cursor_small target)
    rw [cleanVar, Stmt.eval.eq_def]
    change (do
      match ← (Expr.eval context outer (clean (.var "target"))).caught with
      | .ok (value, rt) =>
        match ← ((LValue.var "target").resolveWithRuntime context rt).caught with
        | .ok (ref, rt') =>
          match ref.write context rt' value with
          | .ok updated => pure (.normal updated)
          | .error err => pure (Result.reverted outer err)
        | .error err => pure (Result.reverted outer err)
      | .error err => pure (Result.reverted outer err) : SolI Result) = _
    rw [readTarget]
    have resolve : (LValue.var "target").resolveWithRuntime context outer =
        pure (.local "target", outer) := by
      change Expr.resolveLValueFuel 2 context outer (.var "target") = _
      rw [Expr.resolveLValueFuel.eq_def]
      rfl
    change (do
      match ← ((LValue.var "target").resolveWithRuntime context outer).caught with
      | .ok (ref, rt) =>
        match ref.write context rt (.word target.toNat) with
        | .ok updated => pure (.normal updated)
        | .error err => pure (Result.reverted outer err)
      | .error err => pure (Result.reverted outer err) : SolI Result) = _
    rw [resolve]
    have write : (ResolvedLValue.local "target").write context outer (.word target.toNat) = .ok outer := by
      simp [ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?, outer, calleeFrame,
        Runtime.pushScope, LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?, Value.coerceLike?]
    change (match (ResolvedLValue.local "target").write context outer (.word target.toNat) with
      | .ok updated => pure (f := SolI) (Result.normal updated)
      | .error err => pure (Result.reverted outer err)) = _
    rw [write]
  have skip : Stmt.eval (fuel+3) table context outer .skip = pure (.normal outer) := by
    rw [Stmt.eval]
  have whileStmt : Stmt.eval (fuel+2) table context (cursorFrame state target root 0)
      (.whileLoop cursorTest prefixIteration) =
        pure (.normal (cursorFrame state target target lots)) := by
    rw [Stmt.eval.eq_def]
    exact loop
  have ret := eval_prefixReturn (fuel+1) table context state target lots ahead checkedContext nodesMeta sum
  have innerBlock : Stmt.eval (fuel+3) table context outer (.block [
      .varDecl .uint256 "id" (some (clean read)), .whileLoop cursorTest prefixIteration, prefixReturn]) =
      pure (.returned (cursorFrame state target target lots).popScope [.word ahead]) := by
    rw [Stmt.eval.eq_def]
    change (do
      let result ← Stmt.evalList (fuel+2) table context inner
        [.varDecl .uint256 "id" (some (clean read)), .whileLoop cursorTest prefixIteration, prefixReturn]
      pure (result.mapRuntime Runtime.popScope)) = _
    rw [evalList_normal _ _ _ _ _ _ _ declareRoot, evalList_normal _ _ _ _ _ _ _ whileStmt,
      evalList_returned _ _ _ _ _ _ _ _ ret]
    rfl
  rw [prefixBody, Stmt.eval.eq_def]
  change (do
    let result ← Stmt.evalList (fuel+3) table context outer
      [cleanVar "target", .skip, .block [
        .varDecl .uint256 "id" (some (clean read)), .whileLoop cursorTest prefixIteration, prefixReturn]]
    pure (result.mapRuntime Runtime.popScope)) = _
  rw [evalList_normal _ _ _ _ _ _ _ cleanTarget, evalList_normal _ _ _ _ _ _ _ skip,
    evalList_returned _ _ _ _ _ _ _ _ innerBlock]
  rfl

/-- Checked table entries and packed-layout metadata used by the execution proof. -/
structure CheckedBinding (model : TypeCheck.CheckedContract) : Prop where
  checkedModel : checked.toOption = some model
  bidPrefix : model.core.table.lookup? prefixKey = some prefixFunction
  before : model.core.table.lookup? beforeKey = some beforeFunction
  root : model.core.context.storageField? "root" = some rootMetadata
  nodes : model.core.context.storageField? "nodes" = some nodesMetadata
  bids : model.core.context.storageField? "bids" = some bidsMetadata

theorem observed_of_body (model : TypeCheck.CheckedContract) (binding : CheckedBinding model)
    (fuel : Nat) (state : State) (target : Id) (lots ahead : Nat)
    (fits : ahead < 2^256)
    (body : Stmt.eval fuel model.core.table { model.core.context with checked := true }
      (calleeFrame state target) prefixBody =
      pure (.returned (cursorFrame state target target lots).popScope.popScope [.word ahead])) :
    observedPrefix (fuel+1) state target.toNat = some ahead := by
  let runtime := (Runtime.ofState state).withFrame [("ahead", .word 0)]
  have normTarget : Shared.norm target.toNat = target.toNat := Nat.mod_eq_of_lt (cursor_small target)
  have normAhead : Shared.norm ahead = ahead := Nat.mod_eq_of_lt fits
  have enter : internalCallEnter? prefixFunction [.word (Shared.norm target.toNat)] runtime =
      some (calleeFrame state target, runtime.locals) := by
    rw [internalCallEnter?, InternalFunction.initialFrame?]
    simp only [prefixFunction, BindingDecl.bindArgsRef?, BindingDecl.bindArgRef?, BindingDecl.bindArg?,
      Ty.coerceValue?, Bind.bind, Option.bind, InternalFunction.returnDefaultBindings,
      List.map_cons, List.map_nil, BindingDecl.defaultBinding, Ty.defaultValue]
    change some ({ runtime with locals := [[("target", .word (Shared.norm target.toNat)),
      ("lots", .word 0)]] }, runtime.locals) = _
    rw [normTarget]
    rfl
  have args : Expr.evalRefArgList model.core.context runtime [.word target.toNat] =
      pure ([.word (Shared.norm target.toNat)], runtime) := rfl
  have evalCall : Stmt.eval (fuel+1) model.core.table model.core.context runtime
      (.internalCall ["ahead"] prefixKey [.word target.toNat]) =
      pure (.normal ((Runtime.ofState state).withFrame [("ahead", .word ahead)])) := by
    rw [Stmt.eval.eq_def]
    change (do
      match ← (Expr.evalRefArgList model.core.context runtime [.word target.toNat]).caught with
      | .error err => pure (Result.reverted runtime err)
      | .ok (values, after) =>
        match model.core.table.lookup? prefixKey with
        | none => pure (Result.reverted after .typeMismatch)
        | some fn =>
          match internalCallEnter? fn values after with
          | none => pure (Result.reverted after .typeMismatch)
          | some (callee, saved) => do
            let r ← Stmt.eval fuel model.core.table { model.core.context with checked := true } callee fn.body
            internalCallFinish fn ["ahead"] saved r) = _
    rw [args, binding.bidPrefix]
    change (match internalCallEnter? prefixFunction [.word (Shared.norm target.toNat)] runtime with
      | none => pure (Result.reverted runtime .typeMismatch)
      | some (callee, saved) => do
        let r ← Stmt.eval fuel model.core.table { model.core.context with checked := true } callee prefixBody
        internalCallFinish prefixFunction ["ahead"] saved r) = _
    rw [enter]
    change (do
      let r ← Stmt.eval fuel model.core.table { model.core.context with checked := true }
        (calleeFrame state target) prefixBody
      internalCallFinish prefixFunction ["ahead"] runtime.locals r) = _
    rw [body]
    change internalCallFinish prefixFunction ["ahead"] runtime.locals
      (.returned (cursorFrame state target target lots).popScope.popScope [.word ahead]) = _
    rw [internalCallFinish]
    have coerce : coerceReturnBindingsRef prefixFunction.returns
        (cursorFrame state target target lots).popScope.popScope [.word ahead] =
          .ok [.word ahead] := by
      simp only [prefixFunction, coerceReturnBindingsRef, coerceReturnBindingsRef.coerce,
        Runtime.derefMemoryValueDeep, Runtime.derefMemoryValueWithFuel, Bind.bind, Except.bind, Ty.coerceValue?]
    simp only [coerce, List.isEmpty_cons, Bool.false_eq_true, ite_false]
    simp [internalCallAssign, Runtime.assignNamedValuesRef?, Runtime.assignLocalRefAware?,
      Runtime.assignLocal?, Runtime.lookupLocal?, Runtime.withFrame, Runtime.popScope, cursorFrame,
      runtime, LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?, Value.coerceLike?]
  unfold observedPrefix
  rw [binding.checkedModel]
  change ((Stmt.eval (fuel+1) model.core.table model.core.context runtime
    (.internalCall ["ahead"] prefixKey [.word target.toNat])).runWith []).toOption.bind _ = _
  rw [evalCall]
  change some (Shared.norm ahead) = _
  simp only [normAhead]

/-- The one-step obligations for the two branches of the checked loop body.
The cursor test, loop induction, setup, return and outer internal call are
proved independently of these obligations. -/
structure IterationSteps (table : FunctionTable) (context : Context) (state : State) : Prop where
  left (fuel : Nat) (target cursor : Id) (lots : Nat) :
    8 ≤ fuel → lots < 2^256 → cursor ≠ target → isEarlier state target cursor →
    Stmt.eval fuel table { context with checked := true }
      (cursorFrame state target cursor lots) prefixIteration =
      pure (.normal (cursorFrame state target (leftId mappingBase (stateMemory state) cursor) lots))
  right (fuel : Nat) (target cursor : Id) (lots nextLots : Nat) :
    8 ≤ fuel → cursor ≠ target → ¬ isEarlier state target cursor →
    rightLots state cursor lots = some nextLots →
    Stmt.eval fuel table { context with checked := true }
      (cursorFrame state target cursor lots) prefixIteration =
      pure (.normal (cursorFrame state target (rightId mappingBase (stateMemory state) cursor) nextLots))

theorem observedPrefix_rank_of_iterations {model : TypeCheck.CheckedContract} (binding : CheckedBinding model)
    {state : State} (iterations : IterationSteps model.core.table model.core.context state)
    {book : Inv51.Auction} (reachable : Inv51.Reachable book)
    (represented : Represents mappingBase (stateMemory state)
      (rootId (stateMemory state)) book.root.erase)
    (bid : Inv51.Entry) (member : bid ∈ book.root.erase.entries) (target : Id)
    (key : target.toNat = bid.1) (fuel : Nat) (enough : 149 ≤ fuel) :
    observedPrefix fuel state (QuoteCut.fullId target).toNat = some (rank bid book.root.erase.entries) := by
  have fuelEq : fuel = (fuel - 5) + 5 := by omega
  rw [fuelEq]
  let code := loopCode model.core.table model.core.context
  have steps : LoopSteps code state 8 :=
    ⟨eval_cursorTest code.context state, iterations.left, iterations.right⟩
  let ahead := rank bid book.root.erase.entries
  have found := represented_prefix reachable represented bid member target key 137 (by decide)
  obtain ⟨exitLots, loop, sum⟩ := loop_of_run steps target 137 ((fuel-5)+1) _ 0 ahead
    (by omega) (by decide) found
  have body := eval_prefixBody (fuel-5) code.table code.context state target exitLots ahead
    rfl binding.root binding.nodes loop sum
  have fits : ahead < 2^256 := by
    unfold add256 at sum
    split at sum
    · have eq := Option.some.inj sum
      omega
    · contradiction
  have full : (QuoteCut.fullId target).toNat = target.toNat := by
    simpa only [QuoteCut.fullId, BitVec.zeroExtend, BitVec.toNat_setWidth] using
      (Nat.mod_eq_of_lt (cursor_small target))
  rw [full]
  exact observed_of_body model binding ((fuel-5)+4) state target exitLots ahead fits body

theorem prefixBridge_of_iterations {model : TypeCheck.CheckedContract} (binding : CheckedBinding model)
    {state : State} (iterations : IterationSteps model.core.table model.core.context state)
    {book : Inv51.Auction} (reachable : Inv51.Reachable book)
    (represented : Represents mappingBase (stateMemory state)
      (rootId (stateMemory state)) book.root.erase)
    (bid : Inv51.Entry) (member : bid ∈ book.root.erase.entries) (target : Id)
    (key : target.toNat = bid.1) (fuel : Nat) (enough : 149 ≤ fuel) :
    PrefixBridge fuel state (QuoteCut.fullId target) := by
  intro _
  rw [packedPrefix_rank reachable represented bid member target key]
  exact observedPrefix_rank_of_iterations binding iterations reachable represented bid member target key fuel enough

end Inv54.PrefixExecution

#print axioms Inv54.PrefixExecution.eval_prefixBody
#print axioms Inv54.PrefixExecution.observed_of_body
#print axioms Inv54.PrefixExecution.observedPrefix_rank_of_iterations
#print axioms Inv54.PrefixExecution.prefixBridge_of_iterations
