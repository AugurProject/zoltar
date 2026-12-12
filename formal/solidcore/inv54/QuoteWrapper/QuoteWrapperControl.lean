import QuoteWrapperStorage

namespace Inv54.QuoteWrapper

open SolidCore.Solidity SolidCore.Solidity.Source Inv54.QuoteRead

def finalizedExpr : Source.Expr := .storageRead .ref "finalized" []
def bidMember (index : Nat) : Source.Expr := .index (.var "bid") (.word index)
def absentExpr : Source.Expr := .binary .eq (bidMember 0) (.word 0)
def guardExpr : Source.Expr := .binary .boolOr (.binary .boolOr finalizedExpr absentExpr) (bidMember 1)

private theorem bind_pure {α β : Type} (value : α) (next : α → SolI β) :
    (pure value >>= next) = next value := rfl

private theorem or_right (fuel : Nat) (context : Context) (runtime : Runtime)
    (left right : Source.Expr) (flag : Bool)
    (leftZero : left.evalFuel fuel context runtime = pure (.word 0, runtime))
    (rightFlag : right.evalFuel fuel context runtime = pure (.word (boolWord flag), runtime)) :
    (Source.Expr.binary .boolOr left right).evalFuel (fuel + 1) context runtime =
      pure (.word (boolWord flag), runtime) := by
  rw [Source.Expr.evalFuel]
  simp only [leftZero, bind_pure]
  change (do
    let (value, after) ← Source.Expr.evalFuel fuel context runtime right
    let word ← value.expectWord
    pure (Value.word (boolWord (wordTruthy word)), after)) = _
  rw [rightFlag]
  cases flag <;> rfl

theorem eval_bid_member (fuel : Nat) (context : Context) (runtime : Runtime)
    (slot index value : Nat)
    (boundBid : runtime.lookupStorageBase? "bid" = some (.slot slot bidLayout))
    (read : runtime.loadStorageBasePath context (.slot slot bidLayout) [.word (Shared.norm index)] =
      .ok (.word value)) :
    (bidMember index).evalFuel (fuel + 3) context runtime = pure (.word value, runtime) := by
  unfold bidMember
  rw [Source.Expr.evalFuel]
  simp only [Source.Expr.hasStorageRoot, Source.Expr.hasStorageRefRoot, boundBid,
    Option.isSome_some, ite_true, Bool.false_eq_true, ite_false]
  have resolved : Source.Expr.resolveLValueFuel (fuel + 2) context runtime
      (.index (.var "bid") (.word index)) =
      pure (.storageSlotPath slot bidLayout [.word (Shared.norm index)], runtime) := by
    rw [Source.Expr.resolveLValueFuel]
    have base : Source.Expr.resolveLValueFuel (fuel + 1) context runtime (.var "bid") =
        pure (.storageSlotPath slot bidLayout [], runtime) := by
      rw [Source.Expr.resolveLValueFuel]
      simp only [boundBid]
    have idx : Source.Expr.evalFuel (fuel + 1) context runtime (.word index) =
        pure (.word (Shared.norm index), runtime) := by
      rw [Source.Expr.evalFuel]
      rfl
    simp only [base, idx, bind_pure, List.nil_append]
  change (do
    let (path, after) ← Source.Expr.resolveLValueFuel (fuel + 2) context runtime
      (.index (.var "bid") (.word index))
    let out ← path.read context after
    pure (out, after)) = _
  rw [resolved, bind_pure]
  have loaded : ResolvedLValue.read context runtime
      (.storageSlotPath slot bidLayout [.word (Shared.norm index)]) = .ok (.word value) := by
    rw [ResolvedLValue.read, ResolvedLValue.readRaw, read]
    rfl
  change (do
    let out ← liftM (ResolvedLValue.read context runtime (.storageSlotPath slot bidLayout [.word (Shared.norm index)]))
    pure (out, runtime)) = _
  rw [loaded]
  rfl

theorem guard_eval (fuel : Nat) (context : Context) (runtime : Runtime) (finalized absent settled : Bool)
    (readFinalized : finalizedExpr.evalFuel fuel context runtime =
      pure (.word (boolWord finalized), runtime))
    (readAbsent : finalized = false → absentExpr.evalFuel fuel context runtime =
      pure (.word (boolWord absent), runtime))
    (readSettled : finalized = false → absent = false →
      (bidMember 1).evalFuel (fuel + 1) context runtime = pure (.word (boolWord settled), runtime)) :
    guardExpr.evalFuel (fuel + 2) context runtime =
      pure (.word (boolWord (finalized || absent || settled)), runtime) := by
  unfold guardExpr
  cases finalized with
  | true =>
    exact boolOr_short_circuit _ _ _ _ _ _
      (boolOr_short_circuit _ _ _ _ _ _ readFinalized)
  | false =>
    have inner := or_right fuel context runtime finalizedExpr absentExpr absent readFinalized (readAbsent rfl)
    cases absent with
    | true => exact boolOr_short_circuit _ _ _ _ _ _ inner
    | false => exact or_right _ _ _ _ _ settled inner (readSettled rfl rfl)

theorem eval_storage_guard (fuel : Nat) (context : Context) (runtime : Runtime)
    (key slot : BitVec 256) (slotMatches : slot = mappingBase key (BitVec.ofNat 256 Inv51.Storage.bidsSlot))
    (boundBid : runtime.lookupStorageBase? "bid" = some (.slot slot.toNat bidLayout))
    (field : context.storageField? "finalized" = some finalizedField) :
    guardExpr.evalFuel (fuel + 6) context runtime =
      pure (.word (boolWord (blocked (stateMemory runtime.state) key)), runtime) := by
  let memory := stateMemory runtime.state
  let final := (Inv18.PublicView.readScalars memory).finalized
  let missing := owner memory key == 0
  let settled_ := settled memory key
  have finalRead : finalizedExpr.evalFuel (fuel + 4) context runtime =
      pure (.word (boolWord final), runtime) := by
    unfold finalizedExpr
    rw [Source.Expr.evalFuel]
    change (do let value ← liftM (runtime.loadStorageField context "finalized")
               pure (value, runtime)) = _
    rw [read_finalized context runtime field]
    rfl
  have ownerRead : (bidMember 0).evalFuel (fuel + 3) context runtime =
      pure (.word (owner memory key).toNat, runtime) := by
    apply eval_bid_member _ _ _ _ _ _ boundBid
    change runtime.loadStorageBasePath context (.slot slot.toNat bidLayout) [.word 0] = _
    unfold owner QuoteCut.fullOwner
    rw [← slotMatches]
    exact read_owner _ _ _
  have compare : Source.BinaryOp.apply context.checked .eq (.word (owner memory key).toNat) (.word 0) =
      .ok (.word (boolWord missing)) := by
    have clean : Shared.norm (owner memory key).toNat = (owner memory key).toNat :=
      Nat.mod_eq_of_lt (Nat.lt_trans (owner memory key).isLt (by decide : 2 ^ 160 < 2 ^ 256))
    have equality : ((owner memory key).toNat == 0) = missing := by
      apply Bool.eq_iff_iff.mpr
      simp only [beq_iff_eq, missing]
      change (owner memory key).toNat = (0 : BitVec 160).toNat ↔ owner memory key = 0
      exact BitVec.toNat_inj
    simp [Source.BinaryOp.apply, Source.Value.forceAbiLazy,
      Source.BinaryOp.preservesFixedBytesWidth, Bind.bind, Except.bind, wordEq, clean,
      show Shared.norm 0 = 0 by rfl, equality]
  have absentRead : absentExpr.evalFuel (fuel + 4) context runtime =
      pure (.word (boolWord missing), runtime) := by
    unfold absentExpr
    rw [Source.Expr.evalFuel]
    have zero : Source.Expr.evalFuel (fuel + 3) context runtime (.word 0) = pure (.word 0, runtime) := by
      rw [Source.Expr.evalFuel]
      rfl
    simp only [ownerRead, zero, bind_pure, compare]
    rfl
    all_goals intro impossible; cases impossible
  have settledRead : (bidMember 1).evalFuel (fuel + 5) context runtime =
      pure (.word (boolWord settled_), runtime) := by
    apply eval_bid_member (fuel + 2) _ _ _ _ _ boundBid
    change runtime.loadStorageBasePath context (.slot slot.toNat bidLayout) [.word 1] = _
    rw [read_settled]
    unfold settled_ settled bidWord
    rw [← slotMatches]
    simp [boolWord, memory]
  have result := guard_eval (fuel + 4) context runtime final missing settled_
    finalRead (fun _ => absentRead) (fun _ _ => settledRead)
  simpa only [blocked, final, missing, settled_, memory, Bool.or_assoc] using result

theorem blocked_branch (fuel : Nat) (table : FunctionTable) (context : Context) (runtime : Runtime)
    (guard : guardExpr.eval context runtime = pure (.word 1, runtime)) :
    Stmt.eval (fuel + 2) table context runtime
      (.ifElse guardExpr (.returnValues [.word 0]) .skip) = pure (.returned runtime [.word 0]) := by
  rw [Stmt.eval]
  simp only [guard]
  suffices Stmt.eval (fuel + 1) table context runtime (.returnValues [.word 0]) =
      pure (.returned runtime [.word 0]) by exact this
  rw [Stmt.eval]
  have result : Source.Expr.evalReturnList context runtime [.word 0] =
      pure ([.word 0], runtime) := by
    unfold Source.Expr.evalReturnList
    simp only [Source.Expr.listEvalFuel, Source.Expr.orderFuel,
      Source.Expr.evalReturnListFuel]
    rfl
  change (do
    match ← (Source.Expr.evalReturnList context runtime [.word 0]).caught with
    | .ok (values, after) => pure (Result.returned after values)
    | .error err => pure (Result.reverted runtime err)) = _
  rw [result]
  rfl

theorem blocked_skips_suffix (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (suffix : List Source.Stmt)
    (guard : guardExpr.eval context runtime = pure (.word 1, runtime)) :
    Stmt.evalList (fuel + 2) table context runtime
      (.ifElse guardExpr (.returnValues [.word 0]) .skip :: suffix) =
      pure (.returned runtime [.word 0]) := by
  rw [Stmt.evalList, blocked_branch fuel table context runtime guard]
  rfl

theorem bind_bid_stmt (fuel : Nat) (table : FunctionTable) (context : Context) (runtime : Runtime)
    (key : BitVec 256)
    (parameter : runtime.lookupLocal? "bidId" = some (.word key.toNat))
    (field : context.storageField? "bids" = some bidField) :
    Stmt.eval (fuel + 1) table context runtime (.storageAliasPath "bid" "bids" [.var "bidId"]) =
      pure (.normal (runtime.declareLocal "bid" (.storageSlotRef (bidSlot key) bidLayout))) := by
  have args : Source.Expr.evalList context runtime [.var "bidId"] =
      pure ([.word key.toNat], runtime) := by
    unfold Source.Expr.evalList
    simp only [Source.Expr.listEvalFuel, Source.Expr.orderFuel, Source.Expr.evalListFuel]
    have read : Source.Expr.evalFuel 2 context runtime (.var "bidId") =
        pure (.word key.toNat, runtime) := by
      rw [Source.Expr.evalFuel]
      simp only [Runtime.lookupStorageBase?, parameter]
      rfl
    simp only [read, bind_pure]
  rw [Stmt.eval]
  simp only [args]
  have caught : (pure ([Source.Value.word key.toNat], runtime) :
      SolI (List Source.Value × Runtime)).caught =
      pure (.ok ([.word key.toNat], runtime)) := rfl
  rw [caught, bind_pure]
  simp only [bind_bid context runtime key field]

theorem blocked_after_binding (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (suffix : List Source.Stmt)
    (key slot : BitVec 256) (slotMatches : slot = mappingBase key (BitVec.ofNat 256 Inv51.Storage.bidsSlot))
    (boundBid : runtime.lookupStorageBase? "bid" = some (.slot slot.toNat bidLayout))
    (field : context.storageField? "finalized" = some finalizedField)
    (guard : blocked (stateMemory runtime.state) key = true) :
    Stmt.evalList (fuel + 2) table context runtime
      (.ifElse guardExpr (.returnValues [.word 0]) .skip :: suffix) =
      pure (.returned runtime [.word 0]) := by
  apply blocked_skips_suffix
  have shape : guardExpr.orderFuel + 1 = 7 + 6 := by rfl
  unfold Source.Expr.eval
  rw [shape, eval_storage_guard 7 context runtime key slot slotMatches boundBid field, guard]
  rfl

theorem blocked_inner (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (suffix : List Source.Stmt) (key : BitVec 256)
    (parameter : runtime.lookupLocal? "bidId" = some (.word key.toNat))
    (bids : context.storageField? "bids" = some bidField)
    (finalized : context.storageField? "finalized" = some finalizedField)
    (guard : blocked (stateMemory runtime.state) key = true) :
    let after := runtime.declareLocal "bid" (.storageSlotRef (bidSlot key) bidLayout)
    Stmt.evalList (fuel + 2) table context runtime
      (.storageAliasPath "bid" "bids" [.var "bidId"] ::
        .ifElse guardExpr (.returnValues [.word 0]) .skip :: suffix) =
      pure (.returned after [.word 0]) := by
  let after := runtime.declareLocal "bid" (.storageSlotRef (bidSlot key) bidLayout)
  have lookup : after.lookupStorageBase? "bid" = some (.slot (bidSlot key) bidLayout) := by
    unfold after Runtime.lookupStorageBase? Runtime.declareLocal Runtime.lookupLocal?
    cases runtime.locals <;> simp [LocalEnv.declare, LocalEnv.lookup?, Frame.lookup?]
  have onSlot : after.lookupStorageBase? "bid" =
      some (.slot (mappingBase key (BitVec.ofNat 256 Inv51.Storage.bidsSlot)).toNat bidLayout) := by
    rw [model_slot]
    exact lookup
  have stop := blocked_after_binding fuel table context after suffix key _ rfl onSlot finalized
    (show blocked (stateMemory after.state) key = true from guard)
  rw [Stmt.evalList, bind_bid_stmt (fuel + 1) table context runtime key parameter bids, bind_pure]
  exact stop

/-- A framed internal call replaces the caller's entire local environment.
    The two callers can still differ in saved locals and receive separate epilogues. -/
theorem subcall_frame (fn : InternalFunction) (args : List Source.Value) (left right : Runtime)
    (same : {left with locals := []} = {right with locals := []}) :
    (internalCallEnter? fn args left).map Prod.fst =
      (internalCallEnter? fn args right).map Prod.fst := by
  unfold internalCallEnter?
  cases fn.initialFrame? args <;> cases left <;> cases right <;> simp_all

theorem eval_cleanup_word (fuel : Nat) (context : Context) (runtime : Runtime)
    (expr : Source.Expr) (value : BitVec 256)
    (read : expr.evalFuel fuel context runtime = pure (.word value.toNat, runtime)) :
    (Source.Expr.castOp .uintCleanup 256 expr).evalFuel (fuel + 1) context runtime =
      pure (.word value.toNat, runtime) := by
  have clean : Shared.norm value.toNat = value.toNat := Nat.mod_eq_of_lt value.isLt
  have cleanup : uintCleanup? context.checked 256 (.word value.toNat) = .ok (.word value.toNat) := by
    simp [uintCleanup?, uintCast?, Source.Value.forceAbiLazy, Source.Value.asStorageWord?,
      Bind.bind, Except.bind, clean, value.isLt, Nat.mod_eq_of_lt value.isLt]
  rw [Source.Expr.evalFuel]
  simp only [read, bind_pure, cleanup]
  rfl

theorem product_overflow (fuel : Nat) (context : Context) (runtime : Runtime)
    (left right : Source.Expr) (a b : BitVec 256)
    (checked : context.checked = true)
    (readLeft : left.evalFuel fuel context runtime = pure (.word a.toNat, runtime))
    (readRight : right.evalFuel fuel context runtime = pure (.word b.toNat, runtime))
    (overflow : 2 ^ 256 ≤ a.toNat * b.toNat) :
    (Source.Expr.binary .mul left right).evalFuel (fuel + 1) context runtime =
      throw (.revert .overflow) := by
  have clean (value : BitVec 256) : Shared.norm value.toNat = value.toNat :=
    Nat.mod_eq_of_lt value.isLt
  have product : checkedMul true a.toNat b.toNat = .error .overflow := by
    have bound : wordModulus ≤ a.toNat * b.toNat := overflow
    simp [checkedMul, clean, bound]
  have operation : Source.BinaryOp.apply context.checked .mul (.word a.toNat) (.word b.toNat) =
      .error .overflow := by
    simp [Source.BinaryOp.apply, Source.Value.forceAbiLazy, Source.BinaryOp.applyWord,
      checked, product, Source.BinaryOp.preservesFixedBytesWidth, Bind.bind, Except.bind]
  rw [Source.Expr.evalFuel]
  simp only [readRight, readLeft, bind_pure, operation]
  rfl
  all_goals intro impossible; cases impossible

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.guard_eval
#print axioms Inv54.QuoteWrapper.blocked_branch
#print axioms Inv54.QuoteWrapper.subcall_frame
#print axioms Inv54.QuoteWrapper.eval_bid_member
#print axioms Inv54.QuoteWrapper.blocked_skips_suffix
#print axioms Inv54.QuoteWrapper.eval_cleanup_word
#print axioms Inv54.QuoteWrapper.product_overflow
#print axioms Inv54.QuoteWrapper.eval_storage_guard
#print axioms Inv54.QuoteWrapper.blocked_after_binding
#print axioms Inv54.QuoteWrapper.bind_bid_stmt
#print axioms Inv54.QuoteWrapper.blocked_inner
