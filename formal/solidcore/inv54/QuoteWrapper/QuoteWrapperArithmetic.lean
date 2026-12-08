import QuoteWrapperBody

set_option maxHeartbeats 2500000
set_option maxRecDepth 8192

namespace Inv54.QuoteWrapper

open SolidCore.Solidity SolidCore.Solidity.Source Inv54.QuoteRead

private theorem then_pure {α β : Type} (value : α) (next : α → SolI β) :
    (pure value >>= next) = next value := rfl

theorem eval_clean_scalar (fuel : Nat) (context : Context) (runtime : Runtime)
    (name : String) (slot : BitVec 256)
    (field : context.storageField? name = some (uintField name slot)) :
    (clean (scalar name)).evalFuel (fuel + 2) context runtime =
      pure (.word (stateMemory runtime.state slot).toNat, runtime) := by
  have raw : (scalar name).evalFuel (fuel + 1) context runtime =
      pure (.word (runtime.state.loadSlot slot.toNat), runtime) := by
    unfold scalar
    rw [Source.Expr.evalFuel]
    rw [read_uint_field context runtime name slot field]
    rfl
  unfold clean
  rw [Source.Expr.evalFuel, raw, then_pure]
  let word := runtime.state.loadSlot slot.toNat
  have cast : uintCleanup? context.checked 256 (.word word) =
      .ok (.word (Shared.norm word)) := by
    simp [uintCleanup?, uintCast?, Source.Value.forceAbiLazy, Source.Value.asStorageWord?,
      Bind.bind, Except.bind, Shared.norm, Shared.wordModulus, EvmYul.UInt256.size]
    exact fun _ => Nat.mod_lt _ (by decide)
  change (do
    let value ← uintCleanup? context.checked 256 (.word word)
    pure (value, runtime) : SolI _) = _
  rw [cast]
  rfl

theorem eval_quotient (fuel : Nat) (context : Context) (runtime : Runtime)
    (inventory minimum : BitVec 256)
    (left : (clean (scalar "inventoryAttoRep")).evalFuel fuel context runtime =
      pure (.word inventory.toNat, runtime))
    (right : (clean (bidMember 4)).evalFuel fuel context runtime =
      pure (.word minimum.toNat, runtime)) :
    quotientExpr.evalFuel (fuel + 1) context runtime =
      match checkedDiv true inventory.toNat minimum.toNat with
      | .ok q => pure (.word q, runtime)
      | .error err => throw (.revert err) := by
  have op : Source.BinaryOp.apply context.checked .div
      (.word inventory.toNat) (.word minimum.toNat) =
      (checkedDiv true inventory.toNat minimum.toNat).map Source.Value.word := by
    simp [Source.BinaryOp.apply, Source.Value.forceAbiLazy, Source.BinaryOp.applyWord,
      Source.BinaryOp.preservesFixedBytesWidth, Bind.bind, Except.bind, checkedDiv]
    split <;> rename_i eq <;> rw [eq] <;> rfl
  unfold quotientExpr
  rw [Source.Expr.evalFuel]
  simp only [right, left, then_pure, op]
  · cases checkedDiv true inventory.toNat minimum.toNat <;> rfl
  all_goals intro impossible; cases impossible

theorem eval_product_return (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (lots lotValue : BitVec 256)
    (checked : context.checked = true)
    (left : (clean (bidMember 3)).evalFuel 5 context runtime =
      pure (.word lots.toNat, runtime))
    (right : (clean (scalar "lotAttoEth")).evalFuel 5 context runtime =
      pure (.word lotValue.toNat, runtime)) :
    Stmt.eval (fuel + 1) table context runtime (.returnValues [clean (clean productExpr)]) =
      if lots.toNat * lotValue.toNat < 2^256 then
        pure (.returned runtime [.word (lots.toNat * lotValue.toNat)])
      else pure (.reverted runtime .overflow) := by
  by_cases fits : lots.toNat * lotValue.toNat < 2^256
  · have product : productExpr.evalFuel 6 context runtime =
        pure (.word (lots.toNat * lotValue.toNat), runtime) :=
      eval_final_product 5 context runtime _ _ lots lotValue checked left right fits
    let word := BitVec.ofNat 256 (lots.toNat * lotValue.toNat)
    have val : word.toNat = lots.toNat * lotValue.toNat := Nat.mod_eq_of_lt fits
    rw [← val] at product
    have once := eval_cleanup_word 6 context runtime productExpr word product
    have twice := eval_cleanup_word 7 context runtime (clean productExpr) word once
    rw [Stmt.eval, ite_eq_left fits]
    change (do
      let out ← (Source.Expr.evalReturnList context runtime [clean (clean productExpr)]).caught
      match out with
      | .ok (values, after) => pure (Result.returned after values)
      | .error err => pure (Result.reverted runtime err)) = _
    have read : Source.Expr.eval context runtime (clean (clean productExpr)) =
        pure (.word word.toNat, runtime) := twice
    have result : Source.Expr.evalReturnList context runtime [clean (clean productExpr)] =
        pure ([.word word.toNat], runtime) := by
      unfold Source.Expr.evalReturnList
      change (do
        let (value, after) ← Source.Expr.eval context runtime (clean (clean productExpr))
        pure ([value], after)) = _
      rw [read]
      rfl
    rw [result, val]
    rfl
  · have product : productExpr.evalFuel 6 context runtime = throw (.revert .overflow) :=
      product_overflow 5 context runtime _ _ lots lotValue checked left right (Nat.le_of_not_gt fits)
    have once : (clean productExpr).evalFuel 7 context runtime = throw (.revert .overflow) := by
      unfold clean
      rw [Source.Expr.evalFuel, product]
      rfl
    have read : Source.Expr.eval context runtime (clean (clean productExpr)) =
        throw (.revert .overflow) := by
      change (clean (clean productExpr)).evalFuel 8 context runtime = _
      simp only [clean] at once ⊢
      rw [Source.Expr.evalFuel, once]
      rfl
    have result : Source.Expr.evalReturnList context runtime [clean (clean productExpr)] =
        throw (.revert .overflow) := by
      unfold Source.Expr.evalReturnList
      change (do
        let (value, after) ← Source.Expr.eval context runtime (clean (clean productExpr))
        pure ([value], after)) = _
      rw [read]
      rfl
    rw [Stmt.eval, ite_eq_right fits]
    change (do
      let out ← (Source.Expr.evalReturnList context runtime [clean (clean productExpr)]).caught
      match out with
      | .ok (values, after) => pure (Result.returned after values)
      | .error err => pure (Result.reverted runtime err)) = _
    rw [result]
    rfl


theorem eval_active_inner (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (key : BitVec 256)
    (parameter : runtime.lookupLocal? "bidId" = some (.word key.toNat))
    (bids : context.storageField? "bids" = some bidField)
    (finalized : context.storageField? "finalized" = some finalizedField)
    (guard : blocked (stateMemory runtime.state) key = false) :
    let after := runtime.declareLocal "bid" (.storageSlotRef (bidSlot key) bidLayout)
    Stmt.evalList (fuel + 2) table context runtime innerBody =
      Stmt.evalList (fuel + 2) table context after activeBody := by
  intro after
  have lookup : after.lookupStorageBase? "bid" =
      some (.slot (mappingBase key (BitVec.ofNat 256 Inv51.Storage.bidsSlot)).toNat bidLayout) := by
    rw [model_slot]
    unfold after Runtime.lookupStorageBase? Runtime.declareLocal Runtime.lookupLocal?
    cases runtime.locals <;> simp [LocalEnv.declare, LocalEnv.lookup?, Frame.lookup?]
  have evalGuard : guardExpr.eval context after = pure (.word 0, after) := by
    unfold Source.Expr.eval
    change guardExpr.evalFuel 13 context after = _
    rw [eval_storage_guard 7 context after key _ rfl lookup finalized]
    rw [show blocked (stateMemory after.state) key = false from guard]
    rfl
  have skip : Stmt.eval (fuel + 2) table context after
      (.ifElse guardExpr (.returnValues [.word 0]) .skip) = pure (.normal after) := by
    rw [Stmt.eval]
    simp only [evalGuard]
    change Stmt.eval (fuel + 1) table context after .skip = _
    rw [Stmt.eval]
  unfold innerBody
  simp only [Stmt.evalList, bind_bid_stmt (fuel + 1) table context runtime key parameter bids,
    then_pure]
  change (do
    let out ← Stmt.eval (fuel + 2) table context after
      (.ifElse guardExpr (.returnValues [.word 0]) .skip)
    match out with
    | .normal next => Stmt.evalList (fuel + 2) table context next activeBody
    | result => pure result) = _
  rw [skip]
  rfl

theorem eval_prefix_comparison (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (ahead capacity : BitVec 256)
    (left : (clean (.var "#view4699")).evalFuel 3 context runtime = pure (.word ahead.toNat, runtime))
    (right : (clean (.var "capacity")).evalFuel 3 context runtime = pure (.word capacity.toNat, runtime)) :
    Stmt.eval (fuel + 2) table context runtime
      (.ifElse (.binary .lt (clean (.var "#view4699")) (clean (.var "capacity")))
        (.returnValues [.word 0]) .skip) =
      if ahead.toNat < capacity.toNat then pure (.returned runtime [.word 0])
      else pure (.normal runtime) := by
  let comparison : Source.Expr := .binary .lt (clean (.var "#view4699")) (clean (.var "capacity"))
  have operation : Source.BinaryOp.apply context.checked .lt
      (.word ahead.toNat) (.word capacity.toNat) =
        .ok (.word (boolWord (decide (ahead.toNat < capacity.toNat)))) := by
    simp only [Source.BinaryOp.apply, Source.Value.forceAbiLazy, Source.BinaryOp.applyWord,
      Source.BinaryOp.preservesFixedBytesWidth, Bind.bind, Except.bind]
    have val (word : BitVec 256) : (Shared.toEvmWord word.toNat).val.val = word.toNat := by
      change (word.toNat % 2^256) % 2^256 = word.toNat
      rw [Nat.mod_eq_of_lt word.isLt, Nat.mod_eq_of_lt word.isLt]
    have cmp : Shared.toEvmWord ahead.toNat < Shared.toEvmWord capacity.toNat ↔
        ahead.toNat < capacity.toNat := by
      change (Shared.toEvmWord ahead.toNat).val.val < (Shared.toEvmWord capacity.toNat).val.val ↔ _
      rw [val, val]
    unfold Shared.ltWord Shared.liftEvmBinary EvmYul.UInt256.lt
    by_cases h : ahead.toNat < capacity.toNat
    · rw [decide_eq_true (cmp.mpr h), decide_eq_true h]
      rfl
    · rw [decide_eq_false (fun n => h (cmp.mp n)), decide_eq_false h]
      rfl
  have evaluated : comparison.eval context runtime =
      pure (.word (boolWord (decide (ahead.toNat < capacity.toNat))), runtime) := by
    change comparison.evalFuel (3 + 1) context runtime = _
    unfold comparison
    rw [Source.Expr.evalFuel]
    · simp only [right, left, then_pure, operation]
      rfl
    all_goals intro impossible; cases impossible
  change Stmt.eval (fuel + 2) table context runtime
    (.ifElse comparison (.returnValues [.word 0]) .skip) = _
  rw [Stmt.eval]
  change (do
    let out ← (comparison.eval context runtime).caught
    match out with
    | .ok (value, after) =>
      match value.expectWord with
      | .ok word => (if wordTruthy word then
          Stmt.eval (fuel + 1) table context after (.returnValues [.word 0])
        else Stmt.eval (fuel + 1) table context after .skip)
      | .error err => pure (Result.reverted after err)
    | .error err => pure (Result.reverted runtime err)) = _
  rw [evaluated]
  by_cases smaller : ahead.toNat < capacity.toNat
  · simp only [ite_eq_left smaller, decide_eq_true smaller]
    change Stmt.eval (fuel + 1) table context runtime (.returnValues [.word 0]) = _
    rw [Stmt.eval]
    rfl
  · simp only [ite_eq_right smaller, decide_eq_false smaller]
    change Stmt.eval (fuel + 1) table context runtime .skip = _
    rw [Stmt.eval]


def capacityDecl : Source.Stmt :=
  .varDecl .uint256 "capacity" (some (clean (.castOp .uintCast 256 (.var "_sol_hoist_0"))))

theorem eval_capacity_decl (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (capacity : BitVec 256)
    (hoistedWord : runtime.lookupLocal? "_sol_hoist_0" = some (.word capacity.toNat)) :
    Stmt.eval (fuel + 1) table context runtime capacityDecl =
      pure (.normal (runtime.declareLocal "capacity" (.word capacity.toNat))) := by
  have read : (Source.Expr.var "_sol_hoist_0").evalFuel 2 context runtime =
      pure (.word capacity.toNat, runtime) := by
    rw [Source.Expr.evalFuel]
    simp only [Runtime.lookupStorageBase?, hoistedWord]
    rfl
  have norm : Shared.norm capacity.toNat = capacity.toNat := Nat.mod_eq_of_lt capacity.isLt
  have cast : uintCast? 256 (.word capacity.toNat) = .ok (.word capacity.toNat) := by
    simp [uintCast?, Source.Value.forceAbiLazy, Source.Value.asStorageWord?,
      Bind.bind, Except.bind, norm, Nat.mod_eq_of_lt capacity.isLt]
  let expr := Source.Expr.castOp .uintCast 256 (.var "_sol_hoist_0")
  have castExpr : expr.evalFuel 3 context runtime = pure (.word capacity.toNat, runtime) := by
    unfold expr
    rw [Source.Expr.evalFuel, read, then_pure]
    change (do
      let value ← uintCast? 256 (.word capacity.toNat)
      pure (value, runtime) : SolI _) = _
    rw [cast]
    rfl
  have initialized : (clean expr).eval context runtime = pure (.word capacity.toNat, runtime) :=
    eval_cleanup_word 3 context runtime expr capacity castExpr
  unfold capacityDecl
  rw [Stmt.eval]
  change (do
    let out ← ((clean expr).eval context runtime).caught
    match out with
    | .ok (value, after) =>
      match Ty.uint256.coerceValue? value with
      | some v => pure (Result.normal (after.declareLocal "capacity" v))
      | none => pure (Result.reverted runtime .typeMismatch)
    | .error err => pure (Result.reverted runtime err)) = _
  rw [initialized]
  rfl


/-- The actual declaration initializer normalizes both the checked quotient
    and the ABI boundary argument. Neither cleanup masks a division revert. -/
theorem eval_min_quotient_arg (context : Context) (runtime : Runtime) (key : BitVec 256)
    (inventoryField : context.storageField? "inventoryAttoRep" =
      some (uintField "inventoryAttoRep" 3))
    (bidAlias : runtime.lookupStorageBase? "bid" =
      some (.slot (mappingBase key (BitVec.ofNat 256 Inv51.Storage.bidsSlot)).toNat bidLayout)) :
    let memory := stateMemory runtime.state
    let inventory := (Inv18.PublicView.readScalars memory).inventoryAttoRep
    let minimum := bidWord memory key 2
    (clean (clean quotientExpr)).eval context runtime =
      match checkedDiv true inventory.toNat minimum.toNat with
      | .ok q => pure (.word q, runtime)
      | .error err => throw (.revert err) := by
  intro memory inventory minimum
  let slot := mappingBase key (BitVec.ofNat 256 Inv51.Storage.bidsSlot)
  have read : (bidMember 4).evalFuel 4 context runtime = pure (.word minimum.toNat, runtime) :=
    eval_bid_member 1 context runtime slot.toNat 4 minimum.toNat bidAlias
      (read_bid_amounts context runtime slot).2
  have dividend := eval_clean_scalar 3 context runtime "inventoryAttoRep" 3 inventoryField
  have divisor := eval_cleanup_word 4 context runtime (bidMember 4) minimum read
  have division := eval_quotient 5 context runtime inventory minimum dividend divisor
  cases result : checkedDiv true inventory.toNat minimum.toNat with
  | error err =>
    rw [result] at division
    have once : (clean quotientExpr).evalFuel 7 context runtime = throw (.revert err) := by
      unfold clean
      rw [Source.Expr.evalFuel, division]
      rfl
    change (clean (clean quotientExpr)).evalFuel 8 context runtime = _
    simp only [clean] at once ⊢
    rw [Source.Expr.evalFuel, once]
    rfl
  | ok quotient =>
    rw [result] at division
    have fits : quotient < 2 ^ 256 := by
      unfold checkedDiv at result
      split at result
      · cases result
      · cases result
        exact Nat.mod_lt _ (by decide)
    let word := BitVec.ofNat 256 quotient
    have val : word.toNat = quotient := Nat.mod_eq_of_lt fits
    rw [← val] at division
    have inner := eval_cleanup_word 6 context runtime quotientExpr word division
    have outer := eval_cleanup_word 7 context runtime (clean quotientExpr) word inner
    rw [val] at outer
    exact outer


private theorem declare_word (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (name : String) (init : Source.Expr) (word : Nat)
    (evaluated : init.eval context runtime = pure (.word word, runtime)) :
    Stmt.eval (fuel + 1) table context runtime (.varDecl .uint256 name (some init)) =
      pure (.normal (runtime.declareLocal name (.word word))) := by
  rw [Stmt.eval]
  change (do
    let out ← (init.eval context runtime).caught
    match out with
    | .ok (value, after) =>
      match Ty.uint256.coerceValue? value with
      | some v => pure (Result.normal (after.declareLocal name v))
      | none => pure (Result.reverted runtime .typeMismatch)
    | .error err => pure (Result.reverted runtime err)) = _
  rw [evaluated]
  rfl

theorem min_block_div_revert (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (key : BitVec 256)
    (targetField : context.storageField? "targetLots" = some (uintField "targetLots" 2))
    (inventoryField : context.storageField? "inventoryAttoRep" = some (uintField "inventoryAttoRep" 3))
    (bidAlias : runtime.pushScope.lookupStorageBase? "bid" =
      some (.slot (mappingBase key (BitVec.ofNat 256 Inv51.Storage.bidsSlot)).toNat bidLayout))
    (error : RevertData)
    (division : checkedDiv true (Inv18.PublicView.readScalars (stateMemory runtime.state)).inventoryAttoRep.toNat
      (bidWord (stateMemory runtime.state) key 2).toNat = .error error) :
    ∃ after, Stmt.eval (fuel + 2) table context runtime minBlock = pure (.reverted after error) := by
  let inside := runtime.pushScope
  let target := (Inv18.PublicView.readScalars (stateMemory runtime.state)).targetLots.toNat
  let after := inside.declareLocal "_ic_arg_0" (.word target)
  have readTarget : (clean (scalar "targetLots")).eval context inside =
      pure (.word target, inside) :=
    eval_clean_scalar 1 context inside "targetLots" 2 targetField
  have declareTarget := declare_word fuel table context inside "_ic_arg_0" _ target readTarget
  have aliasAfter : after.lookupStorageBase? "bid" =
      some (.slot (mappingBase key (BitVec.ofNat 256 Inv51.Storage.bidsSlot)).toNat bidLayout) := by
    change (runtime.withFrame [("_ic_arg_0", .word target)]).lookupStorageBase? "bid" = _
    simpa [Runtime.lookupStorageBase?, Runtime.lookupLocal?, Runtime.withFrame, Runtime.pushScope,
      LocalEnv.lookup?, Frame.lookup?] using bidAlias
  have quotient := eval_min_quotient_arg context after key inventoryField aliasAfter
  change (clean (clean quotientExpr)).eval context after =
    (match checkedDiv true (Inv18.PublicView.readScalars (stateMemory runtime.state)).inventoryAttoRep.toNat
      (bidWord (stateMemory runtime.state) key 2).toNat with
    | .ok q => pure (.word q, after)
    | .error err => throw (.revert err)) at quotient
  rw [division] at quotient
  have stopped : Stmt.eval (fuel + 1) table context after
      (.varDecl .uint256 "_ic_arg_1" (some (clean (clean quotientExpr)))) =
      pure (.reverted after error) := by
    rw [Stmt.eval]
    change (do
      let out ← ((clean (clean quotientExpr)).eval context after).caught
      match out with
      | .ok (value, next) =>
        match Ty.uint256.coerceValue? value with
        | some v => pure (Result.normal (next.declareLocal "_ic_arg_1" v))
        | none => pure (Result.reverted after .typeMismatch)
      | .error err => pure (Result.reverted after err)) = _
    rw [quotient]
    rfl
  refine ⟨after.popScope, ?_⟩
  unfold minBlock
  have body : Stmt.evalList (fuel + 1) table context inside
      [.varDecl .uint256 "_ic_arg_0" (some (clean (scalar "targetLots"))),
       .varDecl .uint256 "_ic_arg_1" (some (clean (clean quotientExpr))),
       .varDecl .uint256 "_ret___library_Math_min_0" none,
       captureWordCall minKey [.var "_ic_arg_0", .var "_ic_arg_1"] "_ret___library_Math_min_0",
       .assign (.var "_sol_hoist_0") (.var "_ret___library_Math_min_0")] =
      pure (.reverted after error) := by
    rw [Stmt.evalList, declareTarget, then_pure]
    change Stmt.evalList (fuel + 1) table context after (_ :: _) = _
    rw [Stmt.evalList, stopped]
    rfl
  rw [Stmt.eval]
  change (do
    let result ← Stmt.evalList (fuel + 1) table context inside _
    pure (result.mapRuntime Runtime.popScope)) = _
  rw [body]
  rfl

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.eval_clean_scalar
#print axioms Inv54.QuoteWrapper.eval_quotient
#print axioms Inv54.QuoteWrapper.eval_product_return

#print axioms Inv54.QuoteWrapper.eval_active_inner
#print axioms Inv54.QuoteWrapper.eval_prefix_comparison

#print axioms Inv54.QuoteWrapper.eval_capacity_decl

#print axioms Inv54.QuoteWrapper.eval_min_quotient_arg

#print axioms Inv54.QuoteWrapper.min_block_div_revert
