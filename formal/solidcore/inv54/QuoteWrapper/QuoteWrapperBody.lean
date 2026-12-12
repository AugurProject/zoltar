import QuoteWrapperControl
import QuoteWrapperEntry

set_option maxHeartbeats 5000000
set_option maxRecDepth 8192

namespace Inv54.QuoteWrapper

open SolidCore.Solidity SolidCore.Solidity.Source Inv54.QuoteRead

def clean (expr : Source.Expr) : Source.Expr := .castOp .uintCleanup 256 expr

def scalar (name : String) : Source.Expr := .storageRead .ref name []

def quotientExpr : Source.Expr :=
  .binary .div (clean (scalar "inventoryAttoRep")) (clean (bidMember 4))

def productExpr : Source.Expr :=
  .binary .mul (clean (bidMember 3)) (clean (scalar "lotAttoEth"))

def minKey : String :=
  "__internal___library_Math_min(uint256,uint256)#[SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256]"

def wrapperPrefixKey : String :=
  "__internal__bidPrefix(uint256)#[SolidCore.Solidity.Ty.uint 256]"

def captureWordCall (name : String) (args : List Source.Expr) (result : String) : Source.Stmt :=
  .captureReturn [result] (.internalCall [result] name args)

def minBlock : Source.Stmt := .block [
  .varDecl .uint256 "_ic_arg_0" (some (clean (scalar "targetLots"))),
  .varDecl .uint256 "_ic_arg_1" (some (clean (clean quotientExpr))),
  .varDecl .uint256 "_ret___library_Math_min_0" none,
  captureWordCall minKey [.var "_ic_arg_0", .var "_ic_arg_1"] "_ret___library_Math_min_0",
  .assign (.var "_sol_hoist_0") (.var "_ret___library_Math_min_0")]

def prefixBlock : Source.Stmt := .block [
  .varDecl .uint256 "_sol_hoist_0" none,
  .block [
    .varDecl .uint256 "_ic_arg_0" (some (clean (.var "bidId"))),
    .varDecl .uint256 "_ret__bidPrefix_0" none,
    captureWordCall wrapperPrefixKey [.var "_ic_arg_0"] "_ret__bidPrefix_0",
    .assign (.var "_sol_hoist_0") (.var "_ret__bidPrefix_0")],
  .varDecl .uint256 "#view4699" (some (clean (.var "_sol_hoist_0"))),
  .ifElse (.binary .lt (clean (.var "#view4699")) (clean (.var "capacity")))
    (.returnValues [.word 0]) .skip]

def activeBody : List Source.Stmt := [
  .varDecl .uint256 "_sol_hoist_0" none,
  minBlock,
  .varDecl .uint256 "capacity" (some (clean (.castOp .uintCast 256 (.var "_sol_hoist_0")))),
  prefixBlock,
  .returnValues [clean (clean productExpr)]]

def innerBody : List Source.Stmt :=
  .storageAliasPath "bid" "bids" [.var "bidId"] ::
  .ifElse guardExpr (.returnValues [.word 0]) .skip :: activeBody

def wrapperEntry : FunctionDef :=
  { name := "earlyRefundAttoEth"
    selector? := some 2504613843
    params := [{ name := "bidId", ty := .uint256 }]
    paramAbiCleanups := [.uint 256]
    returns := [{ name := "_ret0", ty := .uint256 }]
    body := .block [.assign (.var "bidId") (clean (.var "bidId")), .skip, .block innerBody] }

theorem selector_exact : selector = 2504613843 := by decide +kernel

def entryContext (contract : Contract) (key : BitVec 256) : Context :=
  ABI.Contract.callContextAtWithBase contract contract.context 0 0 0 (calldata key.toNat)

theorem entry_context_calldata (contract : Contract) (key : BitVec 256) :
    entryContext contract key =
      { contract.context with calldata := ABI.normalizeBytes (calldata key.toNat) } := rfl

def rebase (context : Context) (state : State) : State :=
  { state with
    selfBalance := Shared.addWord (Shared.Account.balanceAt context.accountBalances context.self)
      context.value
    worldMutatedSinceAdoption := true }

def entryRuntime (contract : Contract) (state : State) (key : BitVec 256) : Runtime :=
  { state := rebase (entryContext contract key) state
    locals := [[("bidId", .word key.toNat), ("_ret0", .word 0)]] }

theorem rebase_entry_state (contract : Contract) (key : BitVec 256) (state : State) :
    rebase (entryContext contract key) state =
      { state with selfBalance := 0, worldMutatedSinceAdoption := true } := rfl

theorem rebase_memory (context : Context) (state : State) :
    stateMemory (rebase context state) = stateMemory state := rfl

theorem entry_frame (contract : Contract) (state : State) (key : BitVec 256) (fuel : Nat) :
    wrapperEntry.evalBodyEntry fuel contract.table (entryContext contract key) state [.word key.toNat] =
      some (Stmt.eval fuel contract.table (entryContext contract key)
        (entryRuntime contract state key) wrapperEntry.body) := by
  have accepts : wrapperEntry.acceptsValue (entryContext contract key).value = true := rfl
  unfold FunctionDef.evalBodyEntry
  rw [accepts, ite_eq_left rfl]
  simp [FunctionDef.initialFrame?, FunctionDef.returnDefaultBindings, wrapperEntry,
    BindingDecl.bindArgs?, BindingDecl.bindArg?, BindingDecl.defaultBinding, Ty.coerceValue?,
    Ty.defaultValue, entryRuntime, rebase]

private theorem then_pure {α β : Type} (value : α) (next : α → SolI β) :
    (pure value >>= next) = next value := rfl

theorem entry_prologue (contract : Contract) (state : State) (key : BitVec 256) (fuel : Nat)
    (result : Source.Result)
    (inner : Stmt.evalList fuel contract.table (entryContext contract key)
      (entryRuntime contract state key).pushScope.pushScope innerBody = pure result) :
    Stmt.eval (fuel + 2) contract.table (entryContext contract key)
      (entryRuntime contract state key) wrapperEntry.body =
      pure ((result.mapRuntime Runtime.popScope).mapRuntime Runtime.popScope) := by
  let ctx := entryContext contract key
  let rt := entryRuntime contract state key
  have read : (Source.Expr.var "bidId").evalFuel 2 ctx rt.pushScope =
      pure (.word key.toNat, rt.pushScope) := by rfl
  have cleanup := eval_cleanup_word 2 ctx rt.pushScope (.var "bidId") key read
  have expr : Source.Expr.eval ctx rt.pushScope (clean (.var "bidId")) =
      pure (.word key.toNat, rt.pushScope) := cleanup
  have assign : Stmt.eval (fuel + 1) contract.table ctx rt.pushScope
      (.assign (.var "bidId") (clean (.var "bidId"))) = pure (.normal rt.pushScope) := by
    rw [Stmt.eval]
    simp only [clean] at expr ⊢
    rw [expr]
    simp only [show (LValue.var "bidId").wantsMemoryRefRhs rt.pushScope = false from rfl,
      Bool.false_eq_true, ite_false]
    have resolve : (LValue.var "bidId").resolveWithRuntime ctx rt.pushScope =
        pure (.local "bidId", rt.pushScope) := rfl
    have caughtPure {α : Type} (x : α) : (pure x : SolI α).caught = pure (.ok x) := rfl
    simp only [caughtPure, then_pure]
    rw [resolve]
    change (match ResolvedLValue.write ctx rt.pushScope (.local "bidId") (.word key.toNat) with
      | .ok updated => (pure (Result.normal updated) : SolI Result)
      | .error err => pure (Result.reverted rt.pushScope err)) = _
    simp [ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?, Runtime.pushScope,
      rt, entryRuntime, LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?,
      Value.coerceLike?]
  have block : Stmt.eval (fuel + 1) contract.table ctx rt.pushScope (.block innerBody) =
      pure (result.mapRuntime Runtime.popScope) := by
    rw [Stmt.eval]
    change (do
      let out ← Stmt.evalList fuel contract.table ctx rt.pushScope.pushScope innerBody
      pure (out.mapRuntime Runtime.popScope)) = _
    rw [inner]
    rfl
  have skip : Stmt.eval (fuel + 1) contract.table ctx rt.pushScope .skip =
      pure (.normal rt.pushScope) := by rw [Stmt.eval]
  rw [wrapperEntry, Stmt.eval]
  change (do
    let out ← Stmt.evalList (fuel + 1) contract.table ctx rt.pushScope
      [.assign (.var "bidId") (clean (.var "bidId")), .skip, .block innerBody]
    pure (out.mapRuntime Runtime.popScope)) = _
  simp only [Stmt.evalList, assign, skip, block, then_pure]
  cases result <;> rfl


structure WrapperBinding (model : TypeCheck.CheckedContract) : Prop where
  checkedModel : checked.toOption = some model
  entry : model.core.findFunctionBySelector? selector = some wrapperEntry
  bids : ∀ key, (entryContext model.core key).storageField? "bids" = some bidField
  finalized : ∀ key, (entryContext model.core key).storageField? "finalized" = some finalizedField
  target : ∀ key, (entryContext model.core key).storageField? "targetLots" =
    some (uintField "targetLots" 2)
  inventory : ∀ key, (entryContext model.core key).storageField? "inventoryAttoRep" =
    some (uintField "inventoryAttoRep" 3)
  lotValue : ∀ key, (entryContext model.core key).storageField? "lotAttoEth" =
    some (uintField "lotAttoEth" 1)

theorem wrapper_return (fuel : Nat) (model : TypeCheck.CheckedContract)
    (binding : WrapperBinding model) (state : State) (key : BitVec 256)
    (after : Runtime) (amount : Nat)
    (inner : Stmt.evalList fuel model.core.table (entryContext model.core key)
      (entryRuntime model.core state key).pushScope.pushScope innerBody =
        pure (.returned after [.word amount])) :
    observed (fuel + 2) state key.toNat = some (ABI.encodeWord amount) := by
  apply pinned_returned_word _ state key model wrapperEntry binding.checkedModel binding.entry
    rfl rfl rfl rfl { after.state with constructorOutput? := none, rawReturnData? := none } amount rfl
  change wrapperEntry.call? (fuel + 2) model.core.table (entryContext model.core key)
    state [.word key.toNat] = _
  unfold FunctionDef.call? FunctionDef.call
  rw [entry_frame, entry_prologue model.core state key fuel _ inner]
  change some (wrapperEntry.callBodyResult state (.returned after.popScope.popScope [.word amount])) = _
  simp [FunctionDef.callBodyResult, FunctionDef.coerceReturnValues, wrapperEntry,
    coerceReturnBindings, coerceReturnBindings.coerce, Runtime.derefMemoryValueDeep,
    Runtime.derefMemoryValueWithFuel, Bind.bind, Except.bind, Ty.coerceValue?,
    Runtime.popScope, Value.untagFixedBytes]

theorem wrapper_revert (fuel : Nat) (model : TypeCheck.CheckedContract)
    (binding : WrapperBinding model) (state : State) (key : BitVec 256)
    (after : Runtime) (error : RevertData)
    (inner : Stmt.evalList fuel model.core.table (entryContext model.core key)
      (entryRuntime model.core state key).pushScope.pushScope innerBody =
        pure (.reverted after error)) :
    observed (fuel + 2) state key.toNat = none := by
  have call : wrapperEntry.call? (fuel + 2) model.core.table (entryContext model.core key)
      state [.word key.toNat] = some (.reverted state error.untagFixedBytes) := by
    unfold FunctionDef.call? FunctionDef.call
    rw [entry_frame, entry_prologue model.core state key fuel _ inner]
    rfl
  unfold observed invoke
  rw [binding.checkedModel]
  change ((ABI.Contract.callCalldata? (fuel + 2) model.core state (wordCalldata selector key.toNat)).bind
    fun result => if result.success then some result.output else none) = _
  rw [invoke_entry (fuel + 2) state key model.core wrapperEntry selector
    (signature_selector_fits _) binding.entry rfl rfl rfl]
  change ((match wrapperEntry.call? (fuel + 2) model.core.table (entryContext model.core key)
      state [.word key.toNat] with
    | some (.returned after values) => do
      let output ← after.rawReturnData?.orElse fun () =>
        ABI.encodeValues? (wrapperEntry.returns.map BindingDecl.ty) values
      some ({ success := true, output, state := after } : ABI.AbiCallResult)
    | some (.reverted after revert) => do
      let output ← ABI.Contract.encodeRevertData? model.core revert
      some ({ success := false, exhaustsGas := revert.exhaustsGas, output, state := after } : ABI.AbiCallResult)
    | none => none).bind fun result => if result.success then some result.output else none) = _
  rw [call]
  cases encoded : ABI.Contract.encodeRevertData? model.core error.untagFixedBytes <;>
    simp [encoded, Bind.bind, Option.bind]

theorem blocked_interpreter_bridge (fuel prefixFuel : Nat) (model : TypeCheck.CheckedContract)
    (binding : WrapperBinding model) (state : State) (key : BitVec 256)
    (guard : blocked (stateMemory state) key = true) :
    InterpreterBridge (fuel + 4) prefixFuel state key := by
  let rt := (entryRuntime model.core state key).pushScope.pushScope
  have stop := blocked_inner fuel model.core.table (entryContext model.core key) rt
    activeBody key rfl (binding.bids key) (binding.finalized key)
    (show blocked (stateMemory rt.state) key = true from guard)
  have read := wrapper_return (fuel + 2) model binding state key _ 0 stop
  intro output success
  rw [blocked_returns_zero _ _ _ guard]
  rw [read] at success
  exact success

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.rebase_memory
#print axioms Inv54.QuoteWrapper.entry_frame
#print axioms Inv54.QuoteWrapper.entry_prologue

#print axioms Inv54.QuoteWrapper.wrapper_return
#print axioms Inv54.QuoteWrapper.blocked_interpreter_bridge

#print axioms Inv54.QuoteWrapper.wrapper_revert

#print axioms Inv54.QuoteWrapper.selector_exact

#print axioms Inv54.QuoteWrapper.entry_context_calldata
#print axioms Inv54.QuoteWrapper.rebase_entry_state
