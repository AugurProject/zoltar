import PrefixBefore
import PrefixBridge

set_option autoImplicit false
set_option maxRecDepth 32768
set_option maxHeartbeats 1500000

namespace Inv54.PrefixExecution

open SolidCore.Solidity hiding Word Expr Stmt Ty BinaryOp
open SolidCore.Solidity.Source hiding Word
open Inv54.BidPrefix Inv54.QuoteRead Inv51.Storage

private theorem pure_bind {α β : Type} (x : α) (f : α → SolI β) :
    (pure x >>= f : SolI β) = f x := rfl

private theorem caught_pure {α : Type} (x : α) :
    (pure x : SolI α).caught = pure (.ok x) := rfl

private theorem eval_assign (n : Nat) (table : FunctionTable) (context : Context)
    (rt next : Runtime) (name : String) (expr : Expr) (value : Value)
    (read : Expr.eval context rt (clean expr) = pure (value, rt))
    (plain : (LValue.var name).wantsMemoryRefRhs rt = false)
    (resolve : (LValue.var name).resolveWithRuntime context rt = pure (.local name, rt))
    (write : (ResolvedLValue.local name).write context rt value = .ok next) :
    Stmt.eval (n+1) table context rt (.assign (.var name) (clean expr)) = pure (.normal next) := by
  rw [Stmt.eval.eq_def]
  change (do
    match ← (if (LValue.var name).wantsMemoryRefRhs rt then
      Expr.evalMemoryRefPreserving context rt (clean expr)
      else Expr.eval context rt (clean expr)).caught with
    | .ok (v, after) =>
      match ← ((LValue.var name).resolveWithRuntime context after).caught with
      | .ok (ref, final) =>
        match ref.write context final v with
        | .ok updated => pure (.normal updated)
        | .error err => pure (Result.reverted rt err)
      | .error err => pure (Result.reverted rt err)
    | .error err => pure (Result.reverted rt err) : SolI Result) = _
  simp only [plain, Bool.false_eq_true, ite_false, read, caught_pure, pure_bind, resolve, write]

private theorem eval_decl (n : Nat) (table : FunctionTable) (context : Context)
    (rt : Runtime) (ty : Ty) (name : String) (expr : Expr) (value bound : Value)
    (read : Expr.eval context rt expr = pure (value, rt))
    (coerce : ty.coerceValue? value = some bound) :
    Stmt.eval (n+1) table context rt (.varDecl ty name (some expr)) =
      pure (.normal (rt.declareLocal name bound)) := by
  rw [Stmt.eval.eq_def]
  dsimp only
  simp only [caught_pure, pure_bind, read, coerce]

private def beforeFrame (state : State) (target cursor : Id) : Runtime :=
  { Runtime.ofState state with locals :=
    [[("a", .word target.toNat), ("b", .word cursor.toNat), ("_ret0", .word 0)]] }

private theorem eval_beforeBody (n : Nat) (table : FunctionTable) (context : Context)
    (state : State) (target cursor : Id)
    (bidsMeta : context.storageField? "bids" = some bidsMetadata) :
    Stmt.eval (n+3) table context (beforeFrame state target cursor) beforeBody =
      pure (.returned (beforeFrame state target cursor)
        [.word (boolWord (decide (isEarlier state target cursor)))]) := by
  let outer := (beforeFrame state target cursor).pushScope
  let inner := outer.pushScope
  let first := inner.declareLocal "first" (.word (price mappingBase (stateMemory state) target))
  have aRead : Expr.eval context outer (clean (.var "a")) = pure (.word target.toNat, outer) :=
    eval_clean_word 2 context outer _ _ rfl (cursor_small target)
  have bRead : Expr.eval context outer (clean (.var "b")) = pure (.word cursor.toNat, outer) :=
    eval_clean_word 2 context outer _ _ rfl (cursor_small cursor)
  have a := eval_assign (n+1) table context outer outer "a" _ _ aRead rfl rfl (by simp [ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?, outer, beforeFrame, Runtime.pushScope, LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?, Value.coerceLike?])
  have b := eval_assign (n+1) table context outer outer "b" _ _ bRead rfl rfl (by simp [ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?, outer, beforeFrame, Runtime.pushScope, LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?, Value.coerceLike?])
  have firstStep : Stmt.eval (n+1) table context inner
      (.varDecl .uint256 "first" (some (bidMinimum "a"))) = pure (.normal first) :=
    eval_decl n table context inner _ _ _ _ _
      (eval_bidMinimum context inner "a" target bidsMeta rfl) rfl
  have secondStep : Stmt.eval (n+1) table context first
      (.varDecl .uint256 "second" (some (bidMinimum "b"))) =
        pure (.normal (comparisonFrame state target cursor)) :=
    eval_decl n table context first .uint256 "second" _ _ (.word (price mappingBase (stateMemory state) cursor))
      (eval_bidMinimum context first "b" cursor bidsMeta rfl) rfl
  have ret : Stmt.eval (n+1) table context (comparisonFrame state target cursor)
      (.returnValues [beforeCompare]) =
        pure (.returned (comparisonFrame state target cursor)
          [.word (boolWord (decide (isEarlier state target cursor)))]) := by
    rw [Stmt.eval.eq_def]
    dsimp only
    have read : Expr.evalReturnValue context (comparisonFrame state target cursor) beforeCompare = _ :=
      eval_beforeCompare context state target cursor
    simp only [Expr.evalReturnList, Expr.evalReturnListFuel, Expr.listEvalFuel,
      read, pure_bind, caught_pure]
  have block : Stmt.eval (n+2) table context outer (.block [
      .varDecl .uint256 "first" (some (bidMinimum "a")),
      .varDecl .uint256 "second" (some (bidMinimum "b")), .returnValues [beforeCompare]]) =
        pure (.returned outer [.word (boolWord (decide (isEarlier state target cursor)))]) := by
    rw [Stmt.eval.eq_def]
    change (do
      let result ← Stmt.evalList (n+1) table context inner _
      pure (result.mapRuntime Runtime.popScope)) = _
    simp only [Stmt.evalList, firstStep, secondStep, ret, pure_bind]
    rfl
  rw [beforeBody, Stmt.eval.eq_def]
  change (do
    let result ← Stmt.evalList (n+2) table context outer _
    pure (result.mapRuntime Runtime.popScope)) = _
  have skip : Stmt.eval (n+2) table context outer .skip = pure (.normal outer) := by
    rw [Stmt.eval.eq_def]
  simp only [Stmt.evalList, cleanVar, a, b, skip, block, pure_bind]
  rfl


private def nodeSlot (cursor : Id) : Nat := mappingStorageSlot 17 cursor.toNat

private def nodeFrame (state : State) (target cursor : Id) (lots : Nat) : Runtime :=
  (cursorFrame state target cursor lots).pushScope.declareLocal "node"
    (.storageSlotRef (nodeSlot cursor) nodeLayout)

private theorem eval_alias (n : Nat) (table : FunctionTable) (context : Context)
    (state : State) (target cursor : Id) (lots : Nat)
    (nodesMeta : context.storageField? "nodes" = some nodesMetadata) :
    Stmt.eval (n+1) table context (cursorFrame state target cursor lots).pushScope
      (.storageAliasPath "node" "nodes" [.var "id"]) =
      pure (.normal (nodeFrame state target cursor lots)) := by
  let rt := (cursorFrame state target cursor lots).pushScope
  have indexes : Expr.evalList context rt [.var "id"] = pure ([.word cursor.toNat], rt) := rfl
  have bind : rt.bindStorageRef context (.field "nodes") [.word cursor.toNat] =
      .ok (.storageSlotRef (nodeSlot cursor) nodeLayout) := by
    have anchor : rt.storageBaseAnchor context (.field "nodes") [.word cursor.toNat] =
        .ok (17, .mapping .uint256 nodeLayout) := by
      simp only [Runtime.storageBaseAnchor]
      rw [nodesMeta]
      rfl
    have normalized : Shared.norm cursor.toNat = cursor.toNat := Nat.mod_eq_of_lt (cursor_small cursor)
    unfold Runtime.bindStorageRef Runtime.resolveStorageBasePath
    rw [anchor]
    change (do
      let (slot, layout) ← State.resolveStoragePathSlot state 17 (.mapping .uint256 nodeLayout) [.word cursor.toNat]
      pure (.storageSlotRef slot layout) : Except RevertData Value) = _
    rw [State.resolveStoragePathSlot]
    change (do
      let (slot, layout) ← State.resolveStoragePathSlot state
        (mappingStorageSlot 17 (Shared.norm cursor.toNat)) nodeLayout []
      pure (.storageSlotRef slot layout) : Except RevertData Value) = _
    rw [normalized]
    rfl
  rw [Stmt.eval.eq_def]
  change (do
    match ← (Expr.evalList context rt [.var "id"]).caught with
    | .ok (values, after) =>
      match after.bindStorageRef context (.field "nodes") values with
      | .ok ref => pure (.normal (after.declareLocal "node" ref))
      | .error err => pure (Result.reverted rt err)
    | .error err => pure (Result.reverted rt err) : SolI Result) = _
  simp only [indexes, caught_pure, pure_bind, bind]
  rfl

private theorem coerce_bool (b : Bool) :
    Ty.coerceValue? .bool (.word (boolWord b)) = some (.word (boolWord b)) := by
  cases b <;> rfl

private def hoistFrame (state : State) (target cursor : Id) (lots : Nat) (value : Nat) : Runtime :=
  (nodeFrame state target cursor lots).withFrame [("_sol_hoist_0", .word value)]

private def argFrame (state : State) (target cursor : Id) (lots result : Nat) : Runtime :=
  (hoistFrame state target cursor lots 0).withFrame [
    ("_ret__before_0", .word result), ("_ic_arg_1", .word cursor.toNat),
    ("_ic_arg_0", .word target.toNat)]

private theorem eval_beforeCall (n : Nat) (table : FunctionTable) (context : Context)
    (state : State) (target cursor : Id) (lots : Nat)
    (lookup : table.lookup? beforeKey = some beforeFunction)
    (bidsMeta : context.storageField? "bids" = some bidsMetadata) :
    Stmt.eval (n+4) table context (argFrame state target cursor lots 0)
      (.internalCall ["_ret__before_0"] beforeKey [.var "_ic_arg_0", .var "_ic_arg_1"]) =
        pure (.normal (argFrame state target cursor lots
          (boolWord (decide (isEarlier state target cursor))))) := by
  let rt := argFrame state target cursor lots 0
  let args := [Expr.var "_ic_arg_0", Expr.var "_ic_arg_1"]
  let values := [Value.word target.toNat, Value.word cursor.toNat]
  have argsRead : Expr.evalRefArgList context rt args = pure (values, rt) := rfl
  have enter : internalCallEnter? beforeFunction values rt =
      some (beforeFrame state target cursor, rt.locals) := by
    rw [internalCallEnter?, InternalFunction.initialFrame?]
    simp only [values, beforeFunction, BindingDecl.bindArgsRef?, BindingDecl.bindArgRef?, BindingDecl.bindArg?,
      Ty.coerceValue?, Bind.bind, Option.bind, InternalFunction.returnDefaultBindings,
      List.map_cons, List.map_nil, BindingDecl.defaultBinding, Ty.defaultValue]
    rfl
  have body := eval_beforeBody n table { context with checked := true } state target cursor bidsMeta
  have finish (b : Bool) : internalCallFinish beforeFunction ["_ret__before_0"] rt.locals
      (.returned (beforeFrame state target cursor) [.word (boolWord b)]) =
        pure (.normal (argFrame state target cursor lots (boolWord b))) := by
    rw [internalCallFinish]
    have coerce : coerceReturnBindingsRef beforeFunction.returns (beforeFrame state target cursor)
        [.word (boolWord b)] = .ok [.word (boolWord b)] := by
      simp only [beforeFunction, coerceReturnBindingsRef, coerceReturnBindingsRef.coerce,
        Runtime.derefMemoryValueDeep, Runtime.derefMemoryValueWithFuel, Bind.bind, Except.bind, coerce_bool]
    simp only [List.isEmpty_cons, Bool.false_eq_true, ite_false, coerce]
    simp [internalCallAssign, Runtime.assignNamedValuesRef?, Runtime.assignLocalRefAware?,
      Runtime.assignLocal?, Runtime.lookupLocal?, rt, argFrame, hoistFrame, nodeFrame, beforeFrame,
      Runtime.pushScope, Runtime.withFrame, Runtime.declareLocal, cursorFrame, LocalEnv.declare,
      LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?, Value.coerceLike?]
  rw [Stmt.eval.eq_def]
  change (do
    match ← (Expr.evalRefArgList context rt args).caught with
    | .error err => pure (Result.reverted rt err)
    | .ok (values, after) =>
      match table.lookup? beforeKey with
      | none => pure (Result.reverted after .typeMismatch)
      | some fn =>
        match internalCallEnter? fn values after with
        | none => pure (Result.reverted after .typeMismatch)
        | some (callee, saved) => do
          let r ← Stmt.eval (n+3) table { context with checked := true } callee fn.body
          internalCallFinish fn ["_ret__before_0"] saved r) = _
  simp only [argsRead, caught_pure, pure_bind, lookup, enter]
  change (do
    let r ← Stmt.eval (n+3) table { context with checked := true } (beforeFrame state target cursor) beforeBody
    internalCallFinish beforeFunction ["_ret__before_0"] rt.locals r) = _
  rw [body, pure_bind]
  exact finish _


private def viewFrame (state : State) (target anchor cursor : Id) (lots : Nat) (b : Bool) : Runtime :=
  (cursorFrame state target cursor lots).withFrame
    [("node", .storageSlotRef (nodeSlot anchor) nodeLayout)] |>.withFrame
      [("#view5744", .word (boolWord b)), ("_sol_hoist_0", .word (boolWord b))]

private theorem mapping_path (state : State) (cursor : Id) (slot index : Nat)
    (key : mappingStorageSlotForKey 17 .uint256 (.word cursor.toNat) = .ok slot) :
    State.resolveStoragePathSlot state 17 (.mapping .uint256 nodeLayout)
      [.word cursor.toNat, .word index] =
        State.resolveStoragePathSlot state slot nodeLayout [.word index] := by
  rw [State.resolveStoragePathSlot.eq_2, key]
  rfl

private theorem resolve_anchor (context : Context) (rt : Runtime) (base : StorageBase)
    (indexes : List Value) (slot : Nat) (layout : StorageLayout)
    (anchor : rt.storageBaseAnchor context base indexes = .ok (slot, layout)) :
    rt.resolveStorageBasePath context base indexes =
      State.resolveStoragePathSlot rt.state slot layout indexes := by
  unfold Runtime.resolveStorageBasePath
  rw [anchor]
  rfl

private theorem bound_path (context : Context) (rt : Runtime) (slot index : Nat) :
    rt.resolveStorageBasePath context (.slot slot nodeLayout) [.word index] =
      State.resolveStoragePathSlot rt.state slot nodeLayout [.word index] := rfl

private theorem load_bound_at (context : Context) (rt : Runtime) (cursor : Id) (slot index : Nat)
    (key : mappingStorageSlotForKey 17 .uint256 (.word cursor.toNat) = .ok slot)
    (nodesMeta : context.storageField? "nodes" = some nodesMetadata) :
    rt.loadStorageBasePath context (.slot slot nodeLayout) [.word index] =
      rt.loadStoragePath context "nodes" [.word cursor.toNat, .word index] := by
  have anchor : rt.storageBaseAnchor context (.field "nodes") [.word cursor.toNat, .word index] =
      .ok (17, .mapping .uint256 nodeLayout) := by
    simp only [Runtime.storageBaseAnchor]
    rw [nodesMeta]
    rfl
  unfold Runtime.loadStoragePath Runtime.loadStorageBasePath
  rw [bound_path, resolve_anchor _ _ _ _ _ _ anchor, mapping_path rt.state cursor slot index key]

private theorem load_bound (context : Context) (rt : Runtime) (cursor : Id) (index : Nat)
    (nodesMeta : context.storageField? "nodes" = some nodesMetadata) :
    rt.loadStorageBasePath context (.slot (nodeSlot cursor) nodeLayout) [.word index] =
      rt.loadStoragePath context "nodes" [.word cursor.toNat, .word index] := by
  apply load_bound_at context rt cursor _ index _ nodesMeta
  change Except.ok (mappingStorageSlot 17 (Shared.norm cursor.toNat)) = _
  rw [show Shared.norm cursor.toNat = cursor.toNat from Nat.mod_eq_of_lt (cursor_small cursor)]
  rfl

private theorem eval_bound (n : Nat) (context : Context) (rt : Runtime) (cursor : Id)
    (index value : Nat)
    (nodeRef : rt.lookupStorageBase? "node" = some (.slot (nodeSlot cursor) nodeLayout))
    (read : rt.loadStorageBasePath context (.slot (nodeSlot cursor) nodeLayout)
      [.word (Shared.norm index)] = .ok (.word value)) :
    Expr.evalFuel (n+3) context rt (boundMember index) = pure (.word value, rt) := by
  have resolve : Expr.resolveLValueFuel (n+2) context rt (.index (.var "node") (.word index)) =
      pure (.storageSlotPath (nodeSlot cursor) nodeLayout [.word (Shared.norm index)], rt) := by
    have base : Expr.resolveLValueFuel (n+1) context rt (.var "node") =
        pure (.storageSlotPath (nodeSlot cursor) nodeLayout [], rt) := by
      rw [Expr.resolveLValueFuel.eq_def]
      dsimp only
      rw [nodeRef]
    have key : Expr.evalFuel (n+1) context rt (.word index) =
        pure (.word (Shared.norm index), rt) := rfl
    rw [Expr.resolveLValueFuel.eq_def]
    dsimp only
    simp only [base, key, pure_bind]
    rfl
  rw [boundMember, Expr.evalFuel.eq_def]
  have ref : (Expr.var "node").hasStorageRefRoot rt = true := by
    simp [Expr.hasStorageRefRoot, nodeRef]
  change (if (Expr.var "node").hasStorageRefRoot rt then
      (do
        let (path, after) ← Expr.resolveLValueFuel (n+2) context rt (.index (.var "node") (.word index))
        let v ← path.read context after
        pure (v, after) : SolI (Value × Runtime))
    else _) = _
  rw [ite_eq_left ref, resolve]
  change (do
    let v ← (ResolvedLValue.storageSlotPath (nodeSlot cursor) nodeLayout
      [.word (Shared.norm index)]).read context rt
    pure (v, rt) : SolI (Value × Runtime)) = _
  have valueRead : (ResolvedLValue.storageSlotPath (nodeSlot cursor) nodeLayout
      [.word (Shared.norm index)]).read context rt = .ok (.word value) := by
    rw [ResolvedLValue.read, ResolvedLValue.readRaw]
    change (do
      let v ← rt.loadStorageBasePath context (.slot (nodeSlot cursor) nodeLayout) [.word (Shared.norm index)]
      rt.derefMemoryValue v) = _
    rw [read]
    rfl
  rw [valueRead]
  rfl


private theorem eval_branchRead (n : Nat) (context : Context) (rt : Runtime) (cursor : Id)
    (nodesMeta : context.storageField? "nodes" = some nodesMetadata)
    (nodeRef : rt.lookupStorageBase? "node" = some (.slot (nodeSlot cursor) nodeLayout)) :
    Expr.evalFuel (n+3) context rt (boundMember 0) =
      pure (.word (leftId mappingBase (stateMemory rt.state) cursor).toNat, rt) ∧
    Expr.evalFuel (n+3) context rt (boundMember 1) =
      pure (.word (rightId mappingBase (stateMemory rt.state) cursor).toNat, rt) := by
  constructor
  · exact eval_bound n context rt cursor 0 _ nodeRef
      ((load_bound context rt cursor 0 nodesMeta).trans (load_left context rt cursor nodesMeta))
  · exact eval_bound n context rt cursor 1 _ nodeRef
      ((load_bound context rt cursor 1 nodesMeta).trans (load_right context rt cursor nodesMeta))

private theorem eval_comparatorBlock (n : Nat) (table : FunctionTable) (context : Context)
    (state : State) (target cursor : Id) (lots : Nat)
    (lookup : table.lookup? beforeKey = some beforeFunction)
    (bidsMeta : context.storageField? "bids" = some bidsMetadata) :
    Stmt.eval (n+6) table context (hoistFrame state target cursor lots 0) (.block [
      .varDecl .uint256 "_ic_arg_0" (some (clean (.var "target"))),
      .varDecl .uint256 "_ic_arg_1" (some (clean (.var "id"))),
      .varDecl .bool "_ret__before_0" none,
      .captureReturn ["_ret__before_0"]
        (.internalCall ["_ret__before_0"] beforeKey [.var "_ic_arg_0", .var "_ic_arg_1"]),
      .assign (.var "_sol_hoist_0") (.var "_ret__before_0")]) =
        pure (.normal (hoistFrame state target cursor lots
          (boolWord (decide (isEarlier state target cursor))))) := by
  let rt := (hoistFrame state target cursor lots 0).pushScope
  let a := rt.declareLocal "_ic_arg_0" (.word target.toNat)
  let ab := a.declareLocal "_ic_arg_1" (.word cursor.toNat)
  let b := decide (isEarlier state target cursor)
  have readTarget : Expr.eval context rt (clean (.var "target")) = pure (.word target.toNat, rt) :=
    eval_clean_word 2 context rt _ _ rfl (cursor_small target)
  have readCursor : Expr.eval context a (clean (.var "id")) = pure (.word cursor.toNat, a) :=
    eval_clean_word 2 context a _ _ rfl (cursor_small cursor)
  have argA := eval_decl (n+4) table context rt .uint256 "_ic_arg_0" _ _ _ readTarget rfl
  have argB := eval_decl (n+4) table context a .uint256 "_ic_arg_1" _ _ _ readCursor rfl
  have ret : Stmt.eval (n+5) table context ab (.varDecl .bool "_ret__before_0" none) =
      pure (.normal (argFrame state target cursor lots 0)) := by
    rw [Stmt.eval.eq_def]
    dsimp only
    rw [Ty.defaultValue]
    rfl
  have capture : Stmt.eval (n+5) table context (argFrame state target cursor lots 0)
      (.captureReturn ["_ret__before_0"]
        (.internalCall ["_ret__before_0"] beforeKey [.var "_ic_arg_0", .var "_ic_arg_1"])) =
        pure (.normal (argFrame state target cursor lots (boolWord b))) := by
    rw [Stmt.eval.eq_def]
    dsimp only
    rw [eval_beforeCall n table context state target cursor lots lookup bidsMeta]
    rfl
  let final := (hoistFrame state target cursor lots (boolWord b)).withFrame
    (("_ret__before_0", .word (boolWord b)) :: [("_ic_arg_1", .word cursor.toNat), ("_ic_arg_0", .word target.toNat)])
  have assign : Stmt.eval (n+5) table context (argFrame state target cursor lots (boolWord b))
      (.assign (.var "_sol_hoist_0") (.var "_ret__before_0")) = pure (.normal final) := by
    rw [Stmt.eval.eq_def]
    dsimp only
    let arg := argFrame state target cursor lots (boolWord b)
    have write : (ResolvedLValue.local "_sol_hoist_0").write context arg (.word (boolWord b)) = .ok final := by
      simp [ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?, arg, final, argFrame,
        hoistFrame, Runtime.withFrame, LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?,
        Value.coerceLike?]
    change (match (ResolvedLValue.local "_sol_hoist_0").write context arg (.word (boolWord b)) with
      | .ok updated => pure (f := SolI) (Result.normal updated)
      | .error err => pure (Result.reverted arg err)) = _
    rw [write]
  rw [Stmt.eval.eq_def]
  change (do let result ← Stmt.evalList (n+5) table context rt _
             pure (result.mapRuntime Runtime.popScope)) = _
  have stepA : Stmt.eval (n+5) table context rt
      (.varDecl .uint256 "_ic_arg_0" (some (clean (.var "target")))) = pure (.normal a) := argA
  have stepB : Stmt.eval (n+5) table context a
      (.varDecl .uint256 "_ic_arg_1" (some (clean (.var "id")))) = pure (.normal ab) := argB
  simp only [Stmt.evalList, stepA, stepB, ret, capture, assign, pure_bind]
  rfl

private def sumExpr : Expr :=
  clean (clean (.binary .add (clean (memberRead "nodes" (boundMember 0) 3))
    (clean (memberRead "bids" (.var "id") 3))))

private def sumStmt : Stmt :=
  .exprStmt (.assignment (some .add) (some (.uint 256)) (.var "lots") sumExpr)

private def moveStmt (index : Nat) : Stmt := .assign (.var "id") (clean (boundMember index))

private theorem sum_bounds {a b s : Nat} (h : add256 a b = some s) :
    a < 2^256 ∧ b < 2^256 ∧ s < 2^256 := by
  unfold add256 at h
  split at h
  · have eq := Option.some.inj h
    omega
  · contradiction

private theorem apply_add (context : Context) (checkedContext : context.checked = true)
    {a b s : Nat} (h : add256 a b = some s) :
    BinaryOp.apply context.checked .add (.word a) (.word b) = .ok (.word s) := by
  unfold BinaryOp.apply
  simp only [Value.forceAbiLazy, Bind.bind, Except.bind, BinaryOp.applyWord,
    BinaryOp.preservesFixedBytesWidth, Bool.false_eq_true, ite_false]
  rw [checkedContext, add_checked h]
  rfl

private theorem eval_sumExpr (n : Nat) (context : Context) (rt : Runtime) (cursor : Id)
    (extra : Nat) (checkedContext : context.checked = true)
    (nodesMeta : context.storageField? "nodes" = some nodesMetadata)
    (bidsMeta : context.storageField? "bids" = some bidsMetadata)
    (nodeRef : rt.lookupStorageBase? "node" = some (.slot (nodeSlot cursor) nodeLayout))
    (idRead : Expr.evalFuel (n+3) context rt (.var "id") = pure (.word cursor.toNat, rt))
    (sum : add256
      (rawLots mappingBase (stateMemory rt.state) (leftId mappingBase (stateMemory rt.state) cursor))
      (bidWeight mappingBase (stateMemory rt.state) cursor) = some extra) :
    Expr.evalFuel (n+9) context rt sumExpr = pure (.word extra, rt) := by
  let left := leftId mappingBase (stateMemory rt.state) cursor
  let a := rawLots mappingBase (stateMemory rt.state) left
  let b := bidWeight mappingBase (stateMemory rt.state) cursor
  have fits := sum_bounds sum
  have readA : Expr.evalFuel (n+5) context rt (memberRead "nodes" (boundMember 0) 3) =
      pure (.word a, rt) :=
    eval_member (n+3) context rt "nodes" _ 3 left a
      (eval_branchRead n context rt cursor nodesMeta nodeRef).1 (load_subtree_lots context rt left nodesMeta)
  have readB : Expr.evalFuel (n+5) context rt (memberRead "bids" (.var "id") 3) =
      pure (.word b, rt) :=
    eval_member (n+3) context rt "bids" _ 3 cursor b idRead (load_bid_lots context rt cursor bidsMeta)
  have add : Expr.evalFuel (n+7) context rt
      (.binary .add (clean (memberRead "nodes" (boundMember 0) 3))
        (clean (memberRead "bids" (.var "id") 3))) = pure (.word extra, rt) := by
    rw [Expr.evalFuel.eq_def]
    dsimp only
    rw [eval_clean_word _ _ _ _ _ readB fits.2.1]
    simp only [pure_bind]
    rw [eval_clean_word _ _ _ _ _ readA fits.1]
    simp only [pure_bind]
    change (do
      let v ← BinaryOp.apply context.checked .add (.word a) (.word b)
      pure (v, rt) : SolI (Value × Runtime)) = _
    rw [apply_add context checkedContext sum]
    rfl
  exact eval_clean_word _ _ _ _ _
    (eval_clean_word _ _ _ _ _ add fits.2.2) fits.2.2

private theorem eval_sumStmt (n : Nat) (table : FunctionTable) (context : Context)
    (rt next : Runtime) (lots extra nextLots : Nat)
    (checkedContext : context.checked = true)
    (rhs : Expr.evalFuel (Expr.assignment (some .add) (some (.uint 256)) (.var "lots") sumExpr).orderFuel context rt sumExpr = pure (.word extra, rt))
    (resolve : Expr.resolveLValueFuel (Expr.assignment (some .add) (some (.uint 256)) (.var "lots") sumExpr).orderFuel context rt (.var "lots") =
      pure (.local "lots", rt))
    (read : (ResolvedLValue.local "lots").read context rt = .ok (.word lots))
    (write : (ResolvedLValue.local "lots").write context rt (.word nextLots) = .ok next)
    (sum : add256 lots extra = some nextLots) :
    Stmt.eval (n+1) table context rt sumStmt = pure (.normal next) := by
  let expr := Expr.assignment (some .add) (some (.uint 256)) (.var "lots") sumExpr
  have eval : Expr.eval context rt expr = pure (.word nextLots, next) := by
    change Expr.evalFuel (expr.orderFuel+1) context rt expr = _
    have cleanup : ValueCleanup.apply context.checked (.uint 256) (.word nextLots) = .ok (.word nextLots) :=
      cleanup_word _ (sum_bounds sum).2.2
    rw [Expr.evalFuel.eq_def]
    change (do
      let (v, after) ← Expr.evalFuel expr.orderFuel context rt sumExpr
      let (ref, final) ← Expr.resolveLValueFuel expr.orderFuel context after (.var "lots")
      let old ← ref.read context final
      let w ← BinaryOp.apply context.checked .add old v
      let cleaned ← ValueCleanup.apply context.checked (.uint 256) w
      let updated ← ref.write context final cleaned
      pure (cleaned, updated) : SolI (Value × Runtime)) = _
    rw [rhs, pure_bind]
    change (do
      let (ref, final) ← Expr.resolveLValueFuel expr.orderFuel context rt (.var "lots")
      let old ← ref.read context final
      let w ← BinaryOp.apply context.checked .add old (.word extra)
      let cleaned ← ValueCleanup.apply context.checked (.uint 256) w
      let updated ← ref.write context final cleaned
      pure (cleaned, updated) : SolI (Value × Runtime)) = _
    rw [resolve, pure_bind]
    dsimp only
    rw [read]
    change (do
      let w ← BinaryOp.apply context.checked .add (.word lots) (.word extra)
      let cleaned ← ValueCleanup.apply context.checked (.uint 256) w
      let updated ← (ResolvedLValue.local "lots").write context rt cleaned
      pure (cleaned, updated) : SolI (Value × Runtime)) = _
    rw [apply_add context checkedContext sum]
    change (do
      let cleaned ← ValueCleanup.apply context.checked (.uint 256) (.word nextLots)
      let updated ← (ResolvedLValue.local "lots").write context rt cleaned
      pure (cleaned, updated) : SolI (Value × Runtime)) = _
    rw [cleanup]
    change (do
      let updated ← (ResolvedLValue.local "lots").write context rt (.word nextLots)
      pure (.word nextLots, updated) : SolI (Value × Runtime)) = _
    rw [write]
    rfl
  change Stmt.eval (n+1) table context rt (.exprStmt expr) = _
  rw [Stmt.eval.eq_def]
  dsimp only
  simp only [eval, caught_pure, pure_bind]


private theorem eval_iteration (n : Nat) (table : FunctionTable) (context : Context)
    (state : State) (target cursor next : Id) (lots nextLots : Nat) (b : Bool)
    (lookup : table.lookup? beforeKey = some beforeFunction)
    (nodesMeta : context.storageField? "nodes" = some nodesMetadata)
    (bidsMeta : context.storageField? "bids" = some bidsMetadata)
    (cmp : decide (isEarlier state target cursor) = b)
    (branch : Stmt.eval (n+5) table context (viewFrame state target cursor cursor lots b)
      (if b then moveStmt 0 else .block [sumStmt, moveStmt 1]) =
        pure (.normal (viewFrame state target cursor next nextLots b))) :
    Stmt.eval (n+8) table context (cursorFrame state target cursor lots) prefixIteration =
      pure (.normal (cursorFrame state target next nextLots)) := by
  let rt := (cursorFrame state target cursor lots).pushScope
  let node := nodeFrame state target cursor lots
  let hoist := hoistFrame state target cursor lots (boolWord b)
  let view := viewFrame state target cursor cursor lots b
  have declareHoist : Stmt.eval (n+6) table context node.pushScope
      (.varDecl .bool "_sol_hoist_0" none) = pure (.normal (hoistFrame state target cursor lots 0)) := by
    rw [Stmt.eval.eq_def]
    dsimp only
    rw [Ty.defaultValue]
    rfl
  have compare := eval_comparatorBlock n table context state target cursor lots lookup bidsMeta
  rw [cmp] at compare
  have readHoist : Expr.eval context hoist (.var "_sol_hoist_0") = pure (.word (boolWord b), hoist) := rfl
  have declareView : Stmt.eval (n+6) table context hoist
      (.varDecl .bool "#view5744" (some (.var "_sol_hoist_0"))) = pure (.normal view) :=
    eval_decl (n+5) table context hoist .bool "#view5744" _ _ _ readHoist (coerce_bool b)
  have readView : Expr.eval context view (.var "#view5744") = pure (.word (boolWord b), view) := rfl
  have branchStep : Stmt.eval (n+6) table context view
      (.ifElse (.var "#view5744") (moveStmt 0) (.block [sumStmt, moveStmt 1])) =
        pure (.normal (viewFrame state target cursor next nextLots b)) := by
    rw [Stmt.eval.eq_def]
    dsimp only
    rw [readView, caught_pure, pure_bind]
    cases b <;> exact branch
  have inner : Stmt.eval (n+7) table context node (.block [
      .varDecl .bool "_sol_hoist_0" none,
      .block [
        .varDecl .uint256 "_ic_arg_0" (some (clean (.var "target"))),
        .varDecl .uint256 "_ic_arg_1" (some (clean (.var "id"))),
        .varDecl .bool "_ret__before_0" none,
        .captureReturn ["_ret__before_0"]
          (.internalCall ["_ret__before_0"] beforeKey [.var "_ic_arg_0", .var "_ic_arg_1"]),
        .assign (.var "_sol_hoist_0") (.var "_ret__before_0")],
      .varDecl .bool "#view5744" (some (.var "_sol_hoist_0")),
      .ifElse (.var "#view5744") (moveStmt 0) (.block [sumStmt, moveStmt 1])]) =
        pure (.normal (viewFrame state target cursor next nextLots b).popScope) := by
    rw [Stmt.eval.eq_def]
    dsimp only
    change (do
      let r ← Stmt.evalList (n+6) table context node.pushScope _
      pure (r.mapRuntime Runtime.popScope)) = _
    simp only [Stmt.evalList, declareHoist, compare, pure_bind]
    simp only [hoist] at declareView
    simp only [declareView, branchStep, pure_bind]
    rfl
  rw [prefixIteration, Stmt.eval.eq_def]
  change (do
    let r ← Stmt.evalList (n+7) table context rt
      (.storageAliasPath "node" "nodes" [.var "id"] :: _)
    pure (r.mapRuntime Runtime.popScope)) = _
  have bind := eval_alias (n+6) table context state target cursor lots nodesMeta
  have aliasStep : Stmt.eval (n+7) table context rt (.storageAliasPath "node" "nodes" [.var "id"]) =
      pure (.normal node) := bind
  simp only [Stmt.evalList, aliasStep, pure_bind]
  unfold moveStmt sumStmt sumExpr at inner
  simp only [inner, pure_bind]
  rfl

private theorem eval_leftBranch (n : Nat) (table : FunctionTable) (context : Context)
    (state : State) (target cursor : Id) (lots : Nat)
    (nodesMeta : context.storageField? "nodes" = some nodesMetadata) :
    Stmt.eval (n+5) table context (viewFrame state target cursor cursor lots true) (moveStmt 0) =
      pure (.normal (viewFrame state target cursor
        (leftId mappingBase (stateMemory state) cursor) lots true)) := by
  let rt := viewFrame state target cursor cursor lots true
  let left := leftId mappingBase (stateMemory state) cursor
  have read : Expr.eval context rt (clean (boundMember 0)) = pure (.word left.toNat, rt) :=
    eval_clean_word 4 context rt _ _
      (eval_branchRead 1 context rt cursor nodesMeta rfl).1 (cursor_small left)
  apply eval_assign (n+4) table context rt _ "id" _ _ read rfl rfl
  simp [ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?, rt, left, viewFrame, cursorFrame,
    Runtime.withFrame, LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?, Value.coerceLike?]

private theorem eval_rightBranch (n : Nat) (table : FunctionTable) (context : Context)
    (state : State) (target cursor : Id) (lots nextLots : Nat)
    (checkedContext : context.checked = true)
    (nodesMeta : context.storageField? "nodes" = some nodesMetadata)
    (bidsMeta : context.storageField? "bids" = some bidsMetadata)
    (sum : rightLots state cursor lots = some nextLots) :
    Stmt.eval (n+5) table context (viewFrame state target cursor cursor lots false)
      (.block [sumStmt, moveStmt 1]) =
      pure (.normal (viewFrame state target cursor
        (rightId mappingBase (stateMemory state) cursor) nextLots false)) := by
  let rt := (viewFrame state target cursor cursor lots false).pushScope
  let after := (viewFrame state target cursor cursor nextLots false).pushScope
  let right := rightId mappingBase (stateMemory state) cursor
  let a := rawLots mappingBase (stateMemory state) (leftId mappingBase (stateMemory state) cursor)
  let b := bidWeight mappingBase (stateMemory state) cursor
  change (add256 a b).bind (add256 lots) = some nextLots at sum
  cases h : add256 a b with
  | none => simp [h] at sum
  | some extra =>
    rw [h] at sum
    have rhs : Expr.evalFuel
        (Expr.assignment (some .add) (some (.uint 256)) (.var "lots") sumExpr).orderFuel
        context rt sumExpr = pure (.word extra, rt) :=
      eval_sumExpr 9 context rt cursor extra checkedContext nodesMeta bidsMeta rfl rfl h
    have add : Stmt.eval (n+4) table context rt sumStmt = pure (.normal after) :=
      eval_sumStmt (n+3) table context rt after lots extra nextLots checkedContext rhs rfl (by
        rw [ResolvedLValue.read, ResolvedLValue.readRaw]
        rfl) (by
        simp [ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?, rt, after, viewFrame,
          Runtime.pushScope, cursorFrame, Runtime.withFrame, LocalEnv.lookup?, LocalEnv.assign?,
          Frame.lookup?, Frame.assign?, Value.coerceLike?]) sum
    have read : Expr.eval context after (clean (boundMember 1)) = pure (.word right.toNat, after) :=
      eval_clean_word 4 context after _ _
        (eval_branchRead 1 context after cursor nodesMeta rfl).2 (cursor_small right)
    have move : Stmt.eval (n+4) table context after (moveStmt 1) =
        pure (.normal (viewFrame state target cursor right nextLots false).pushScope) :=
      eval_assign (n+3) table context after _ "id" _ _ read rfl rfl (by
        simp [ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?, after, viewFrame,
          Runtime.pushScope, cursorFrame, Runtime.withFrame, LocalEnv.lookup?, LocalEnv.assign?,
          Frame.lookup?, Frame.assign?, Value.coerceLike?])
    rw [Stmt.eval.eq_def]
    dsimp only
    simp only [rt] at add
    simp only [Stmt.evalList, add, move, pure_bind]
    rfl

theorem iterationSteps_of_metadata (table : FunctionTable) (context : Context) (state : State)
    (lookup : table.lookup? beforeKey = some beforeFunction)
    (nodesMeta : context.storageField? "nodes" = some nodesMetadata)
    (bidsMeta : context.storageField? "bids" = some bidsMetadata) :
    IterationSteps table context state := by
  constructor
  · intro fuel target cursor lots enough _ _ earlier
    rw [show fuel = (fuel-8)+8 by omega]
    exact eval_iteration (fuel-8) table _ state target cursor _ lots lots true
      lookup nodesMeta bidsMeta (decide_eq_true earlier)
      (eval_leftBranch (fuel-8) table _ state target cursor lots nodesMeta)
  · intro fuel target cursor lots nextLots enough _ earlier sum
    rw [show fuel = (fuel-8)+8 by omega]
    exact eval_iteration (fuel-8) table _ state target cursor _ lots nextLots false
      lookup nodesMeta bidsMeta (decide_eq_false earlier)
      (eval_rightBranch (fuel-8) table _ state target cursor lots nextLots rfl nodesMeta bidsMeta sum)

end Inv54.PrefixExecution

#print axioms Inv54.PrefixExecution.iterationSteps_of_metadata
