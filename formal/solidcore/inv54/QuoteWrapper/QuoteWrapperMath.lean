import QuoteWrapperBody

set_option maxHeartbeats 3000000
set_option maxRecDepth 8192

namespace Inv54.QuoteWrapper

open SolidCore.Solidity SolidCore.Solidity.Source Inv54.QuoteRead

def safeCastKey : String :=
  "__internal___library_SafeCast_toUint(bool)#[SolidCore.Solidity.Ty.bool]"

def ternaryKey : String :=
  "__internal___library_Math_ternary(bool,uint256,uint256)#[SolidCore.Solidity.Ty.bool, SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256]"

def boolToWord (expr : Source.Expr) : Source.Expr := .ternary expr (.word 1) (.word 0)

def safeCastFunction : InternalFunction :=
  { name := safeCastKey
    params := [{ name := "b", ty := .bool }]
    returns := [{ name := "u", ty := .uint256 }]
    body := .block [.skip, .skip, .block [
      .unchecked (.block [
        .ifElse (.binary .eq (boolToWord (.binary .eq (boolToWord (.var "b")) (.word 0))) (.word 0))
          (.assign (.var "u") (.word 1)) (.assign (.var "u") (.word 0))])]] }

def uintCast (expr : Source.Expr) : Source.Expr := .castOp .uintCast 256 expr

def ternaryExpr : Source.Expr :=
  clean (.binary .bitXor (clean (.var "b"))
    (clean (clean (.binary .mul (clean (.binary .bitXor (clean (.var "a")) (clean (.var "b"))))
      (clean (uintCast (.var "_sol_hoist_0")))))))

def ternaryFunction : InternalFunction :=
  { name := ternaryKey
    params := [{ name := "condition", ty := .bool },
      { name := "a", ty := .uint256 }, { name := "b", ty := .uint256 }]
    returns := [{ name := "_ret0", ty := .uint256 }]
    body := .block [.skip, .assign (.var "a") (clean (.var "a")),
      .assign (.var "b") (clean (.var "b")), .skip, .block [
        .unchecked (.block [
          .varDecl .uint256 "_sol_hoist_0" none,
          .block [
            .varDecl .bool "_ic_arg_0" (some (.var "condition")),
            .varDecl .uint256 "_ret___library_SafeCast_toUint_0" none,
            captureWordCall safeCastKey [.var "_ic_arg_0"] "_ret___library_SafeCast_toUint_0",
            .assign (.var "_sol_hoist_0") (.var "_ret___library_SafeCast_toUint_0")],
          .returnValues [ternaryExpr]])]] }

def minFunction : InternalFunction :=
  { name := minKey
    params := [{ name := "a", ty := .uint256 }, { name := "b", ty := .uint256 }]
    returns := [{ name := "_ret0", ty := .uint256 }]
    body := .block [.assign (.var "a") (clean (.var "a")),
      .assign (.var "b") (clean (.var "b")), .skip, .block [
        .varDecl .uint256 "_sol_hoist_0" none,
        .block [
          .varDecl .bool "_ic_arg_0" (some (.binary .lt (clean (.var "a")) (clean (.var "b")))),
          .varDecl .uint256 "_ic_arg_1" (some (clean (.var "a"))),
          .varDecl .uint256 "_ic_arg_2" (some (clean (.var "b"))),
          .varDecl .uint256 "_ret___library_Math_ternary_0" none,
          captureWordCall ternaryKey [.var "_ic_arg_0", .var "_ic_arg_1", .var "_ic_arg_2"]
            "_ret___library_Math_ternary_0",
          .assign (.var "_sol_hoist_0") (.var "_ret___library_Math_ternary_0")],
        .returnValues [clean (.var "_sol_hoist_0")]]] }

private theorem then_pure {α β : Type} (value : α) (next : α → SolI β) :
    (pure value >>= next) = next value := rfl

private theorem eval_block_of (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (stmts : List Source.Stmt) (result : Result)
    (body : Stmt.evalList fuel table context runtime.pushScope stmts = pure result) :
    Stmt.eval (fuel + 1) table context runtime (.block stmts) =
      pure (result.mapRuntime Runtime.popScope) := by
  rw [Stmt.eval]
  change (do
    let out ← Stmt.evalList fuel table context runtime.pushScope stmts
    pure (out.mapRuntime Runtime.popScope)) = _
  rw [body]
  rfl

private theorem eval_skip_cons (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (rest : List Source.Stmt) :
    Stmt.evalList (fuel + 1) table context runtime (.skip :: rest) =
      Stmt.evalList (fuel + 1) table context runtime rest := by
  have skip : Stmt.eval (fuel + 1) table context runtime .skip =
      pure (.normal runtime) := by rw [Stmt.eval]
  rw [Stmt.evalList, skip]
  rfl

private theorem eval_single_normal (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime after : Runtime) (stmt : Source.Stmt)
    (exec : Stmt.eval fuel table context runtime stmt = pure (.normal after)) :
    Stmt.evalList fuel table context runtime [stmt] = pure (.normal after) := by
  rw [Stmt.evalList, exec, then_pure]
  change Stmt.evalList fuel table context after [] = _
  rw [Stmt.evalList.eq_def]

theorem eval_safeCast (fuel : Nat) (table : FunctionTable) (context : Context)
    (runtime : Runtime) (condition : Bool) :
    Stmt.eval (fuel + 6) table context
      { runtime with locals := [[("b", .word (boolWord condition)), ("u", .word 0)]] }
      safeCastFunction.body =
        pure (.normal
          { runtime with locals := [[("b", .word (boolWord condition)), ("u", .word (boolWord condition))]] }) := by
  let rt := { runtime with locals := [[("b", .word (boolWord condition)), ("u", .word 0)]] }
  let after := { runtime with locals :=
    [[("b", .word (boolWord condition)), ("u", .word (boolWord condition))]] }
  let test := Source.Expr.binary .eq
    (boolToWord (.binary .eq (boolToWord (.var "b")) (.word 0))) (.word 0)
  let yes := Source.Stmt.assign (.var "u") (.word 1)
  let no := Source.Stmt.assign (.var "u") (.word 0)
  let branch := Source.Stmt.ifElse test yes no
  have branchRun : Stmt.eval (fuel + 2) table { context with checked := false }
      rt.pushScope.pushScope.pushScope branch =
        pure (.normal after.pushScope.pushScope.pushScope) := by
    unfold branch
    rw [Stmt.eval]
    let inside := rt.pushScope.pushScope.pushScope
    let uncheckedCtx := { context with checked := false }
    have read : test.eval uncheckedCtx inside =
        pure (.word (boolWord condition), inside) := by
      cases condition <;> rfl
    change (do
      let out ← (test.eval uncheckedCtx inside).caught
      match out with
      | .ok (value, next) =>
        match value.expectWord with
        | .ok word => (if wordTruthy word then
            Stmt.eval (fuel + 1) table uncheckedCtx next yes
          else Stmt.eval (fuel + 1) table uncheckedCtx next no)
        | .error err => pure (Result.reverted next err)
      | .error err => pure (Result.reverted inside err)) = _
    rw [read]
    have write (word : Nat) (isBit : word = 0 ∨ word = 1) :
        Stmt.eval (fuel + 1) table uncheckedCtx inside (.assign (.var "u") (.word word)) =
          pure (.normal
            ({ runtime with locals := [[("b", .word (boolWord condition)), ("u", .word word)]] } :
              Runtime).pushScope.pushScope.pushScope) := by
      have wants : (LValue.var "u").wantsMemoryRefRhs inside = false := rfl
      have target : (LValue.var "u").resolveWithRuntime uncheckedCtx inside =
          pure (.local "u", inside) := rfl
      have normalized : Shared.norm word = word := by rcases isBit with rfl | rfl <;> rfl
      have value : Source.Expr.eval uncheckedCtx inside (.word word) = pure (.word word, inside) := by
        change (pure (Source.Value.word (Shared.norm word), inside) : SolI _) = _
        rw [normalized]
      rw [Stmt.eval]
      change (do
        let rhs ← (if (LValue.var "u").wantsMemoryRefRhs inside then
            Source.Expr.evalMemoryRefPreserving uncheckedCtx inside (.word word)
          else Source.Expr.eval uncheckedCtx inside (.word word)).caught
        match rhs with
        | .ok (v, next) => do
          let place ← ((LValue.var "u").resolveWithRuntime uncheckedCtx next).caught
          match place with
          | .ok (resolved, next') =>
            match ResolvedLValue.write uncheckedCtx next' resolved v with
            | .ok updated => pure (Result.normal updated)
            | .error err => pure (Result.reverted inside err)
          | .error err => pure (Result.reverted inside err)
        | .error err => pure (Result.reverted inside err)) = _
      have caughtPure {α : Type} (x : α) : (pure x : SolI α).caught = pure (.ok x) := rfl
      simp only [wants, Bool.false_eq_true, ite_false, value, caughtPure, then_pure, target]
      simp [ResolvedLValue.write, Runtime.assignLocal?, Runtime.lookupLocal?, Runtime.pushScope,
        inside, rt, LocalEnv.lookup?, LocalEnv.assign?, Frame.lookup?, Frame.assign?,
        Value.coerceLike?]
    cases condition
    · exact write 0 (Or.inl rfl)
    · exact write 1 (Or.inr rfl)
  have inner : Stmt.eval (fuel + 3) table { context with checked := false }
      rt.pushScope.pushScope (.block [branch]) = pure (.normal after.pushScope.pushScope) := by
    exact eval_block_of _ _ _ _ _ _ (eval_single_normal _ _ _ _ _ _ branchRun)
  have uncheckedRun : Stmt.eval (fuel + 4) table context rt.pushScope.pushScope
      (.unchecked (.block [branch])) = pure (.normal after.pushScope.pushScope) := by
    rw [Stmt.eval]
    exact inner
  have middle : Stmt.eval (fuel + 5) table context rt.pushScope
      (.block [.unchecked (.block [branch])]) = pure (.normal after.pushScope) := by
    exact eval_block_of _ _ _ _ _ _ (eval_single_normal _ _ _ _ _ _ uncheckedRun)
  have outer : Stmt.evalList (fuel + 5) table context rt.pushScope
      [.skip, .skip, .block [.unchecked (.block [branch])]] = pure (.normal after.pushScope) := by
    rw [eval_skip_cons, eval_skip_cons]
    exact eval_single_normal _ _ _ _ _ _ middle
  exact eval_block_of _ _ _ _ _ _ outer


private theorem to_evm (value : BitVec 256) : Shared.toEvmWord value.toNat = ⟨value.toFin⟩ := by
  apply congrArg EvmYul.UInt256.mk
  apply Fin.ext
  change (value.toNat % 2^256) % 2^256 = value.toNat
  rw [Nat.mod_eq_of_lt value.isLt, Nat.mod_eq_of_lt value.isLt]

private theorem xor_exact (a b : BitVec 256) :
    Source.BinaryOp.applyWord false .bitXor a.toNat b.toNat = .ok (a ^^^ b).toNat := by
  change Except.ok (Shared.ofEvmWord (EvmYul.UInt256.xor
    (Shared.toEvmWord a.toNat) (Shared.toEvmWord b.toNat))) = _
  rw [to_evm, to_evm]
  change Except.ok ((((a.toNat ^^^ b.toNat) % 2^256) % 2^256)) = _
  rw [Nat.mod_eq_of_lt (Nat.xor_lt_two_pow a.isLt b.isLt),
    Nat.mod_eq_of_lt (Nat.xor_lt_two_pow a.isLt b.isLt)]
  rfl

private theorem mul_exact (a b : BitVec 256) :
    Source.BinaryOp.applyWord false .mul a.toNat b.toNat = .ok (a * b).toNat := by
  change Except.ok (Shared.ofEvmWord (EvmYul.UInt256.mul
    (Shared.toEvmWord a.toNat) (Shared.toEvmWord b.toNat))) = _
  rw [to_evm, to_evm]
  change Except.ok (((a.toNat * b.toNat) % 2^256) % 2^256) = _
  rw [Nat.mod_mod]
  rfl

private theorem eval_word_binary (fuel : Nat) (context : Context) (runtime : Runtime)
    (op : Source.BinaryOp) (lhs rhs : Source.Expr) (a b out : BitVec 256)
    (arithmetic : op = .mul ∨ op = .bitXor)
    (checked : context.checked = false)
    (left : lhs.evalFuel fuel context runtime = pure (.word a.toNat, runtime))
    (right : rhs.evalFuel fuel context runtime = pure (.word b.toNat, runtime))
    (wordOp : Source.BinaryOp.applyWord false op a.toNat b.toNat = .ok out.toNat) :
    (Source.Expr.binary op lhs rhs).evalFuel (fuel + 1) context runtime =
      pure (.word out.toNat, runtime) := by
  have operation : Source.BinaryOp.apply context.checked op (.word a.toNat) (.word b.toNat) =
      .ok (.word out.toNat) := by
    simp [Source.BinaryOp.apply, Source.Value.forceAbiLazy, Bind.bind, Except.bind, checked, wordOp]
    rcases arithmetic with rfl | rfl <;> rfl
  rw [Source.Expr.evalFuel]
  · simp only [right, left, then_pure, operation]
    rfl
  · rcases arithmetic with rfl | rfl <;> intro impossible <;> cases impossible
  · rcases arithmetic with rfl | rfl <;> intro impossible <;> cases impossible

private theorem read_local (fuel : Nat) (context : Context) (runtime : Runtime)
    (name : String) (word : BitVec 256)
    (lookup : runtime.lookupLocal? name = some (.word word.toNat)) :
    (Source.Expr.var name).evalFuel (fuel + 1) context runtime =
      pure (.word word.toNat, runtime) := by
  rw [Source.Expr.evalFuel]
  simp only [Runtime.lookupStorageBase?, lookup]
  rfl

theorem eval_ternary_expr (context : Context) (runtime : Runtime) (a b : BitVec 256)
    (condition : Bool) (checked : context.checked = false)
    (localA : runtime.lookupLocal? "a" = some (.word a.toNat))
    (localB : runtime.lookupLocal? "b" = some (.word b.toNat))
    (safeCast : runtime.lookupLocal? "_sol_hoist_0" =
      some (.word (BitVec.ofNat 256 (boolWord condition)).toNat)) :
    ternaryExpr.eval context runtime =
      pure (.word (b ^^^ ((a ^^^ b) * BitVec.ofNat 256 (boolWord condition))).toNat, runtime) := by
  let flag := BitVec.ofNat 256 (boolWord condition)
  let delta := Source.Expr.binary .bitXor (clean (.var "a")) (clean (.var "b"))
  let flagCast := uintCast (.var "_sol_hoist_0")
  let product := Source.Expr.binary .mul (clean delta) (clean flagCast)
  let combined := Source.Expr.binary .bitXor (clean (.var "b")) (clean (clean product))
  have aRead := eval_cleanup_word 9 context runtime (.var "a") a
    (read_local 8 context runtime "a" a localA)
  have bRead := eval_cleanup_word 9 context runtime (.var "b") b
    (read_local 8 context runtime "b" b localB)
  have deltaRead : delta.evalFuel 11 context runtime =
      pure (.word (a ^^^ b).toNat, runtime) :=
    eval_word_binary 10 context runtime .bitXor _ _ a b (a ^^^ b)
      (Or.inr rfl) checked aRead bRead (xor_exact a b)
  have flagRead := read_local 9 context runtime "_sol_hoist_0" flag safeCast
  have cast : uintCast? 256 (.word flag.toNat) = .ok (.word flag.toNat) := by
    have norm : Shared.norm flag.toNat = flag.toNat := Nat.mod_eq_of_lt flag.isLt
    simp [uintCast?, Source.Value.forceAbiLazy, Source.Value.asStorageWord?,
      Bind.bind, Except.bind, norm, Nat.mod_eq_of_lt flag.isLt]
  have flagCasted : flagCast.evalFuel 11 context runtime = pure (.word flag.toNat, runtime) := by
    simp only [flagCast, uintCast]
    rw [Source.Expr.evalFuel, flagRead, then_pure]
    change (do
      let value ← uintCast? 256 (.word flag.toNat)
      pure (value, runtime) : SolI _) = _
    rw [cast]
    rfl
  have productRead : product.evalFuel 13 context runtime =
      pure (.word ((a ^^^ b) * flag).toNat, runtime) :=
    eval_word_binary 12 context runtime .mul _ _ (a ^^^ b) flag ((a ^^^ b) * flag)
      (Or.inl rfl) checked
      (eval_cleanup_word 11 context runtime delta (a ^^^ b) deltaRead)
      (eval_cleanup_word 11 context runtime flagCast flag flagCasted) (mul_exact (a ^^^ b) flag)
  have cleanProduct := eval_cleanup_word 13 context runtime product ((a ^^^ b) * flag) productRead
  have twice := eval_cleanup_word 14 context runtime (clean product) ((a ^^^ b) * flag) cleanProduct
  have bOuter := eval_cleanup_word 14 context runtime (.var "b") b
    (read_local 13 context runtime "b" b localB)
  have output : combined.evalFuel 16 context runtime =
      pure (.word (b ^^^ ((a ^^^ b) * flag)).toNat, runtime) :=
    eval_word_binary 15 context runtime .bitXor _ _ b ((a ^^^ b) * flag) (b ^^^ ((a ^^^ b) * flag))
      (Or.inr rfl) checked bOuter twice (xor_exact b ((a ^^^ b) * flag))
  exact eval_cleanup_word 16 context runtime combined (b ^^^ ((a ^^^ b) * flag)) output


theorem eval_min_ternary_expr (context : Context) (runtime : Runtime) (a b : BitVec 256)
    (checked : context.checked = false)
    (localA : runtime.lookupLocal? "a" = some (.word a.toNat))
    (localB : runtime.lookupLocal? "b" = some (.word b.toNat))
    (safeCast : runtime.lookupLocal? "_sol_hoist_0" =
      some (.word (boolWord (decide (a.toNat < b.toNat))))) :
    ternaryExpr.eval context runtime = pure (.word (mathMin a b).toNat, runtime) := by
  by_cases smaller : a.toNat < b.toNat
  · rw [decide_eq_true smaller] at safeCast
    simpa [mathMin, smaller, boolWord] using
      eval_ternary_expr context runtime a b true checked localA localB safeCast
  · rw [decide_eq_false smaller] at safeCast
    simpa [mathMin, smaller, boolWord] using
      eval_ternary_expr context runtime a b false checked localA localB safeCast

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.eval_safeCast

#print axioms Inv54.QuoteWrapper.eval_ternary_expr

#print axioms Inv54.QuoteWrapper.eval_min_ternary_expr
