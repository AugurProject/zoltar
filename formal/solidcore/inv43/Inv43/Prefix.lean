import Inv43.GeneratedSplit
import Inv43.MemoryBoundary

open SolidCore.Solidity SolidCore.Solidity.Source
namespace Inv43Prefix

open Inv43Copy (R)

def clean (e : Source.Expr) : Source.Expr := .castOp .uintCleanup 256 e
def len : Source.Expr := clean (.length (.var "creationCode"))
def half : Source.Expr := clean (.var "firstLength")
def guard : Source.Stmt :=
  .requireStmt (.binary .boolAnd (.binary .ne len (.word 0)) (.binary .le len (.word 49150)))
    (some "Invalid creation code length")
def halfExpr : Source.Expr := clean (clean (.binary .div len (.word 2)))
def halfDecl : Source.Stmt := .varDecl .uint256 "firstLength" (some halfExpr)
def firstExpr : Source.Expr := .newBytes (.var "firstLength")
def firstDecl : Source.Stmt := .memoryVarDecl .bytesCalldata "first" (some firstExpr)
def secondExpr : Source.Expr := .newBytes (clean (clean (clean (clean (.binary .sub len half)))))
def secondDecl : Source.Stmt := .memoryVarDecl .bytesCalldata "second" (some secondExpr)
def indexDecl : Source.Stmt := .varDecl .uint256 "#copy_index" (some (.word 0))
def ix : Source.Expr := .var "#copy_index"

def loopWhile (dest : String) (index : Source.Expr) : Source.Stmt :=
  .whileLoop (.binary .lt (clean ix) (clean (.length (.var dest))))
    (.block [.assign (.index (.var dest) ix) (.index (.var "creationCode") index),
      .assign (.var "#copy_index") (clean (clean (.binary .add (clean ix) (.word 1))))])

def firstWhile : Source.Stmt := loopWhile "first" ix
def secondLoop : Source.Stmt := .block [indexDecl, loopWhile "second" (clean (clean (.binary .add half (clean ix))))]
def copyBlock : Source.Stmt := .block [.block [indexDecl, firstWhile], secondLoop]
def ret : Source.Stmt := .returnValues [.var "first", .var "second"]
def storeBody : List Source.Stmt := [guard, halfDecl, firstDecl, secondDecl, copyBlock, ret]

def projectedBody : Option Source.Stmt := do
  let c ← (TypeCheck.CheckedInput.contract Inv43Copy.Generated.importedSourceUnit "Split").toOption
  let f ← c.core.functions.find? (fun f => f.name == "split")
  pure f.body

private def expectedBody : Source.Stmt := .block [
  .memoryLocalize .bytesCalldata "creationCode",
  .memoryLocalize .bytesCalldata "_ret0",
  .memoryLocalize .bytesCalldata "_ret1",
  .block storeBody]

-- Constructor matching produces an equality certificate, including the continuation.
private def certify (s : Option Source.Stmt) : Option (PLift (s = some expectedBody)) :=
  match s with
  | some (SolidCore.Solidity.Source.Stmt.block
            [SolidCore.Solidity.Source.Stmt.memoryLocalize (SolidCore.Solidity.Source.Ty.bytesCalldata) "creationCode",
             SolidCore.Solidity.Source.Stmt.memoryLocalize (SolidCore.Solidity.Source.Ty.bytesCalldata) "_ret0",
             SolidCore.Solidity.Source.Stmt.memoryLocalize (SolidCore.Solidity.Source.Ty.bytesCalldata) "_ret1",
             SolidCore.Solidity.Source.Stmt.block
               [SolidCore.Solidity.Source.Stmt.requireStmt
                  (SolidCore.Solidity.Source.Expr.binary
                    (SolidCore.Solidity.Source.BinaryOp.boolAnd)
                    (SolidCore.Solidity.Source.Expr.binary
                      (SolidCore.Solidity.Source.BinaryOp.ne)
                      (SolidCore.Solidity.Source.Expr.castOp
                        (SolidCore.Solidity.Source.CastKind.uintCleanup)
                        256
                        (SolidCore.Solidity.Source.Expr.length (SolidCore.Solidity.Source.Expr.var "creationCode")))
                      (SolidCore.Solidity.Source.Expr.word 0))
                    (SolidCore.Solidity.Source.Expr.binary
                      (SolidCore.Solidity.Source.BinaryOp.le)
                      (SolidCore.Solidity.Source.Expr.castOp
                        (SolidCore.Solidity.Source.CastKind.uintCleanup)
                        256
                        (SolidCore.Solidity.Source.Expr.length (SolidCore.Solidity.Source.Expr.var "creationCode")))
                      (SolidCore.Solidity.Source.Expr.word 49150)))
                  (some "Invalid creation code length"),
                SolidCore.Solidity.Source.Stmt.varDecl
                  (SolidCore.Solidity.Source.Ty.uint256)
                  "firstLength"
                  (some (SolidCore.Solidity.Source.Expr.castOp
                     (SolidCore.Solidity.Source.CastKind.uintCleanup)
                     256
                     (SolidCore.Solidity.Source.Expr.castOp
                       (SolidCore.Solidity.Source.CastKind.uintCleanup)
                       256
                       (SolidCore.Solidity.Source.Expr.binary
                         (SolidCore.Solidity.Source.BinaryOp.div)
                         (SolidCore.Solidity.Source.Expr.castOp
                           (SolidCore.Solidity.Source.CastKind.uintCleanup)
                           256
                           (SolidCore.Solidity.Source.Expr.length (SolidCore.Solidity.Source.Expr.var "creationCode")))
                         (SolidCore.Solidity.Source.Expr.word 2))))),
                SolidCore.Solidity.Source.Stmt.memoryVarDecl
                  (SolidCore.Solidity.Source.Ty.bytesCalldata)
                  "first"
                  (some (SolidCore.Solidity.Source.Expr.newBytes (SolidCore.Solidity.Source.Expr.var "firstLength"))),
                SolidCore.Solidity.Source.Stmt.memoryVarDecl
                  (SolidCore.Solidity.Source.Ty.bytesCalldata)
                  "second"
                  (some (SolidCore.Solidity.Source.Expr.newBytes
                     (SolidCore.Solidity.Source.Expr.castOp
                       (SolidCore.Solidity.Source.CastKind.uintCleanup)
                       256
                       (SolidCore.Solidity.Source.Expr.castOp
                         (SolidCore.Solidity.Source.CastKind.uintCleanup)
                         256
                         (SolidCore.Solidity.Source.Expr.castOp
                           (SolidCore.Solidity.Source.CastKind.uintCleanup)
                           256
                           (SolidCore.Solidity.Source.Expr.castOp
                             (SolidCore.Solidity.Source.CastKind.uintCleanup)
                             256
                             (SolidCore.Solidity.Source.Expr.binary
                               (SolidCore.Solidity.Source.BinaryOp.sub)
                               (SolidCore.Solidity.Source.Expr.castOp
                                 (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                 256
                                 (SolidCore.Solidity.Source.Expr.length
                                   (SolidCore.Solidity.Source.Expr.var "creationCode")))
                               (SolidCore.Solidity.Source.Expr.castOp
                                 (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                 256
                                 (SolidCore.Solidity.Source.Expr.var "firstLength"))))))))),
                SolidCore.Solidity.Source.Stmt.block
                  [SolidCore.Solidity.Source.Stmt.block
                     [SolidCore.Solidity.Source.Stmt.varDecl
                        (SolidCore.Solidity.Source.Ty.uint256)
                        "#copy_index"
                        (some (SolidCore.Solidity.Source.Expr.word 0)),
                      SolidCore.Solidity.Source.Stmt.whileLoop
                        (SolidCore.Solidity.Source.Expr.binary
                          (SolidCore.Solidity.Source.BinaryOp.lt)
                          (SolidCore.Solidity.Source.Expr.castOp
                            (SolidCore.Solidity.Source.CastKind.uintCleanup)
                            256
                            (SolidCore.Solidity.Source.Expr.var "#copy_index"))
                          (SolidCore.Solidity.Source.Expr.castOp
                            (SolidCore.Solidity.Source.CastKind.uintCleanup)
                            256
                            (SolidCore.Solidity.Source.Expr.length (SolidCore.Solidity.Source.Expr.var "first"))))
                        (SolidCore.Solidity.Source.Stmt.block
                          [SolidCore.Solidity.Source.Stmt.assign
                             (SolidCore.Solidity.Source.LValue.index
                               (SolidCore.Solidity.Source.LValue.var "first")
                               (SolidCore.Solidity.Source.Expr.var "#copy_index"))
                             (SolidCore.Solidity.Source.Expr.index
                               (SolidCore.Solidity.Source.Expr.var "creationCode")
                               (SolidCore.Solidity.Source.Expr.var "#copy_index")),
                           SolidCore.Solidity.Source.Stmt.assign
                             (SolidCore.Solidity.Source.LValue.var "#copy_index")
                             (SolidCore.Solidity.Source.Expr.castOp
                               (SolidCore.Solidity.Source.CastKind.uintCleanup)
                               256
                               (SolidCore.Solidity.Source.Expr.castOp
                                 (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                 256
                                 (SolidCore.Solidity.Source.Expr.binary
                                   (SolidCore.Solidity.Source.BinaryOp.add)
                                   (SolidCore.Solidity.Source.Expr.castOp
                                     (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                     256
                                     (SolidCore.Solidity.Source.Expr.var "#copy_index"))
                                   (SolidCore.Solidity.Source.Expr.word 1))))])],
                   SolidCore.Solidity.Source.Stmt.block
                     [SolidCore.Solidity.Source.Stmt.varDecl
                        (SolidCore.Solidity.Source.Ty.uint256)
                        "#copy_index"
                        (some (SolidCore.Solidity.Source.Expr.word 0)),
                      SolidCore.Solidity.Source.Stmt.whileLoop
                        (SolidCore.Solidity.Source.Expr.binary
                          (SolidCore.Solidity.Source.BinaryOp.lt)
                          (SolidCore.Solidity.Source.Expr.castOp
                            (SolidCore.Solidity.Source.CastKind.uintCleanup)
                            256
                            (SolidCore.Solidity.Source.Expr.var "#copy_index"))
                          (SolidCore.Solidity.Source.Expr.castOp
                            (SolidCore.Solidity.Source.CastKind.uintCleanup)
                            256
                            (SolidCore.Solidity.Source.Expr.length (SolidCore.Solidity.Source.Expr.var "second"))))
                        (SolidCore.Solidity.Source.Stmt.block
                          [SolidCore.Solidity.Source.Stmt.assign
                             (SolidCore.Solidity.Source.LValue.index
                               (SolidCore.Solidity.Source.LValue.var "second")
                               (SolidCore.Solidity.Source.Expr.var "#copy_index"))
                             (SolidCore.Solidity.Source.Expr.index
                               (SolidCore.Solidity.Source.Expr.var "creationCode")
                               (SolidCore.Solidity.Source.Expr.castOp
                                 (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                 256
                                 (SolidCore.Solidity.Source.Expr.castOp
                                   (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                   256
                                   (SolidCore.Solidity.Source.Expr.binary
                                     (SolidCore.Solidity.Source.BinaryOp.add)
                                     (SolidCore.Solidity.Source.Expr.castOp
                                       (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                       256
                                       (SolidCore.Solidity.Source.Expr.var "firstLength"))
                                     (SolidCore.Solidity.Source.Expr.castOp
                                       (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                       256
                                       (SolidCore.Solidity.Source.Expr.var "#copy_index")))))),
                           SolidCore.Solidity.Source.Stmt.assign
                             (SolidCore.Solidity.Source.LValue.var "#copy_index")
                             (SolidCore.Solidity.Source.Expr.castOp
                               (SolidCore.Solidity.Source.CastKind.uintCleanup)
                               256
                               (SolidCore.Solidity.Source.Expr.castOp
                                 (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                 256
                                 (SolidCore.Solidity.Source.Expr.binary
                                   (SolidCore.Solidity.Source.BinaryOp.add)
                                   (SolidCore.Solidity.Source.Expr.castOp
                                     (SolidCore.Solidity.Source.CastKind.uintCleanup)
                                     256
                                     (SolidCore.Solidity.Source.Expr.var "#copy_index"))
                                   (SolidCore.Solidity.Source.Expr.word 1))))])]],
                SolidCore.Solidity.Source.Stmt.returnValues
                  [SolidCore.Solidity.Source.Expr.var "first", SolidCore.Solidity.Source.Expr.var "second"]]]) => some ⟨rfl⟩
  | _ => none

theorem projectedBody_eq : projectedBody = some expectedBody :=
  ((certify projectedBody).get (by native_decide)).down

private theorem bindPure {α β : Type} (x : α) (f : α → SolI β) :
    (pure x >>= f) = f x := rfl
private theorem liftOk {α : Type} (x : α) :
    (liftM (.ok x : Except RevertData α) : SolI α) = pure x := rfl
private theorem caughtPure {α : Type} (x : α) :
    SolI.caught (pure x) = pure (.ok x) := rfl

private theorem cleanup (c : Context) (n : Nat) (hn : n < R) :
    uintCleanup? c.checked 256 (.word n) = .ok (.word n) := by
  have hn' : n < 115792089237316195423570985008687907853269984665640564039457584007913129639936 := hn
  simp [uintCleanup?, uintCast?, Value.forceAbiLazy, Value.asStorageWord?,
    Bind.bind, Except.bind, Shared.norm, Nat.mod_eq_of_lt hn, Nat.mod_eq_of_lt hn', hn']

private theorem cleanEval (fuel : Nat) (c : Context) (r : Runtime) (e : Source.Expr)
    (n : Nat) (hn : n < R) (he : e.evalFuel fuel c r = pure (.word n, r)) :
    (clean e).evalFuel (fuel+1) c r = pure (.word n, r) := by
  rw [clean, Source.Expr.evalFuel]
  simp only [he, bindPure, cleanup c n hn, liftOk]

private theorem lenEval (fuel : Nat) (c : Context) (r : Runtime) (src : Nat)
    (bs : List Source.Byte) (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hm : r.loadMemory? src = some (.bytes bs)) (fits : bs.length < R) :
    len.evalFuel (fuel+3) c r = pure (.word bs.length, r) := by
  apply cleanEval _ _ _ _ _ fits
  rw [Source.Expr.evalFuel]
  simp only [Runtime.lookupStorageBase?, hs]
  rw [Source.Expr.evalFuel]
  simp only [Runtime.lookupStorageBase?, hs, Runtime.derefMemoryValue, hm,
    Value.length?, bindPure, liftOk]

private theorem wordEval (fuel : Nat) (c : Context) (r : Runtime) (n : Nat) (hn : n < R) :
    (Source.Expr.word n).evalFuel (fuel+1) c r = pure (.word n, r) := by
  rw [Source.Expr.evalFuel]
  simp [normWord, Shared.norm, Nat.mod_eq_of_lt hn]

private theorem halfFuel (c : Context) (r : Runtime) (src : Nat)
    (bs : List Source.Byte) (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hm : r.loadMemory? src = some (.bytes bs)) (fits : bs.length < R) :
    halfExpr.eval c r = pure (.word (bs.length / 2), r) := by
  have hk : bs.length / 2 < R := by omega
  change (clean (clean (.binary .div len (.word 2)))).evalFuel 7 c r = _
  apply cleanEval _ _ _ _ _ hk
  apply cleanEval _ _ _ _ _ hk
  rw [Source.Expr.evalFuel]
  all_goals try (intro h; cases h)
  simp only [wordEval 3 c r 2 (by decide), lenEval 1 c r src bs hs hm fits, bindPure]
  change (do
    let v ← liftM (Value.word <$> BinaryOp.applyWord c.checked .div bs.length 2)
    pure (v, r)) = _
  rw [Inv43Copy.halfWord _ _ fits]
  rfl


private theorem allocCheck (c : Context) (n : Nat) (bounded : n ≤ 49150)
    (allowed : ∀ limit, c.memoryAllocationLimit? = some limit → n ≤ limit) :
    c.checkMemoryAllocation n = .ok n := by
  have fits : n < R := Nat.lt_of_le_of_lt bounded (by decide)
  have sizeFits : n ≤ 0xffffffffffffffff := Nat.le_trans bounded (by decide)
  unfold Context.checkMemoryAllocation
  rw [show Shared.norm n = n from Nat.mod_eq_of_lt fits]
  simp only [Nat.not_lt.mpr sizeFits, ite_false]
  split
  · rename_i limit h
    simp [allowed limit h]
  · rfl

private theorem halfRead (fuel : Nat) (c : Context) (r : Runtime) (k : Nat)
    (h : r.lookupLocal? "firstLength" = some (.word k)) :
    (Source.Expr.var "firstLength").evalFuel (fuel+1) c r = pure (.word k, r) := by
  rw [Source.Expr.evalFuel]
  simp only [Runtime.lookupStorageBase?, h, Runtime.derefMemoryValue, liftOk, bindPure]

private theorem secondLength (fuel : Nat) (c : Context) (r : Runtime) (src : Nat)
    (bs : List Source.Byte) (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hm : r.loadMemory? src = some (.bytes bs)) (fits : bs.length < R)
    (hk : r.lookupLocal? "firstLength" = some (.word (bs.length / 2))) :
    (clean (clean (clean (clean (.binary .sub len half))))).evalFuel (fuel+8) c r =
      pure (.word (bs.length - bs.length / 2), r) := by
  have hrem : bs.length - bs.length / 2 < R := by omega
  have hhalf : bs.length / 2 < R := by omega
  iterate 4 apply cleanEval _ _ _ _ _ hrem
  have hr : half.evalFuel (fuel+3) c r = pure (.word (bs.length / 2), r) :=
    cleanEval (fuel+2) c r _ _ hhalf (halfRead (fuel+1) c r _ hk)
  rw [Source.Expr.evalFuel]
  all_goals try (intro h; cases h)
  simp only [hr, lenEval fuel c r src bs hs hm fits, bindPure]
  have sub : BinaryOp.apply c.checked .sub (.word bs.length) (.word (bs.length / 2)) =
      .ok (.word (bs.length - bs.length / 2)) := by
    unfold BinaryOp.apply
    simp only [Value.forceAbiLazy, Bind.bind, Except.bind, Inv43Copy.remainderWord _ _ fits]
    rfl
  simp only [sub, liftOk, bindPure]


private theorem leWord (c : Context) (n : Nat) (bounded : n ≤ 49150) :
    BinaryOp.apply c.checked .le (.word n) (.word 49150) = .ok (.word 1) := by
  have fits : n < R := Nat.lt_of_le_of_lt bounded (by decide)
  have limitFits : 49150 < R := by decide
  change Except.ok (Value.word (boolWord (!wordTruthy (Shared.gtWord n 49150)))) = _
  have ngt : ¬ (Shared.toEvmWord n > Shared.toEvmWord 49150) := by
    change ¬ (49150 % R % R < n % R % R)
    simp [Nat.mod_eq_of_lt fits, Nat.mod_eq_of_lt limitFits, Nat.not_lt.mpr bounded]
  simp [Shared.gtWord, Shared.liftEvmBinary, EvmYul.UInt256.gt, ngt,
    EvmYul.UInt256.fromBool, wordTruthy, boolWord]
  rfl

theorem guardRuns (f : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (src : Nat) (bs : List Source.Byte) (positive : 0 < bs.length) (bounded : bs.length ≤ 49150)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hm : r.loadMemory? src = some (.bytes bs)) :
    guard.eval (f+1) t c r = pure (.normal r) := by
  have fits : bs.length < R := Nat.lt_of_le_of_lt bounded (by decide)
  have ne : BinaryOp.apply c.checked .ne (.word bs.length) (.word 0) = .ok (.word 1) := by
    change Except.ok (Value.word (boolWord (!wordEq bs.length 0))) = _
    simp [wordEq, boolWord, Shared.norm, Nat.mod_eq_of_lt fits, Nat.ne_of_gt positive]
  have evalNe : (Source.Expr.binary .ne len (.word 0)).evalFuel 11 c r = pure (.word 1, r) := by
    rw [Source.Expr.evalFuel] <;> try (intro h; cases h)
    simp only [wordEval 9 c r 0 (by decide), lenEval 7 c r src bs hs hm fits, ne, bindPure, liftOk]
  have evalLe : (Source.Expr.binary .le len (.word 49150)).evalFuel 11 c r = pure (.word 1, r) := by
    rw [Source.Expr.evalFuel] <;> try (intro h; cases h)
    simp only [wordEval 9 c r 49150 (by decide), lenEval 7 c r src bs hs hm fits,
      leWord c _ bounded, bindPure, liftOk]
  have cond : (Source.Expr.binary .boolAnd
        (.binary .ne len (.word 0)) (.binary .le len (.word 49150))).eval c r =
      pure (.word 1, r) := by
    change Source.Expr.evalFuel 12 c r _ = _
    rw [Source.Expr.evalFuel]
    simp only [evalNe, evalLe, bindPure]
    rfl
  rw [guard, Source.Stmt.eval]
  simp only [cond, caughtPure, bindPure]
  rfl

private theorem declareRead (r : Runtime) (name query : String) (v : Value) :
    (r.declareLocal name v).lookupLocal? query =
      if name = query then some v else r.lookupLocal? query := by
  by_cases eq : name = query <;>
    cases h : r.locals <;>
    simp [Runtime.declareLocal, Runtime.lookupLocal?, h, LocalEnv.declare,
      LocalEnv.lookup?, Frame.lookup?, eq]

private theorem scopeRead (r : Runtime) (name : String) :
    r.pushScope.lookupLocal? name = r.lookupLocal? name := rfl

def halfRuntime (r : Runtime) (n : Nat) : Runtime := r.declareLocal "firstLength" (.word (n / 2))
def allocLocal (r : Runtime) (name : String) (n : Nat) : Runtime :=
  let a := r.allocMemory (.bytes (List.replicate n 0))
  a.1.declareLocal name a.2
def firstRuntime (r : Runtime) (n : Nat) : Runtime :=
  allocLocal (halfRuntime r n) "first" (n / 2)
def secondRuntime (r : Runtime) (n : Nat) : Runtime :=
  allocLocal (firstRuntime r n) "second" (n - n / 2)
def loopRuntime (r : Runtime) (n : Nat) : Runtime :=
  (secondRuntime r n).pushScope.pushScope.declareLocal "#copy_index" (.word 0)

private theorem allocationDecl (f : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (name : String) (e : Source.Expr) (n : Nat)
    (ev : (Source.Expr.newBytes e).eval c r = pure (.bytes (List.replicate n 0), r)) :
    (Source.Stmt.memoryVarDecl .bytesCalldata name (some (.newBytes e))).eval
      (f+1) t c r = pure (.normal (allocLocal r name n)) := by
  have h : (Source.Expr.newBytes e).memoryRefOrValue c r =
      pure (none, some (.bytes (List.replicate n 0)), r) := by
    rw [Source.Expr.memoryRefOrValue, Source.Expr.memoryRefOrValueFuel] <;>
      try (intros; contradiction)
    change (do
      let (v, r') ← (Source.Expr.newBytes e).eval c r
      pure (none, some v, r')) = _
    rw [ev]
    rfl
  rw [Source.Stmt.eval]
  simp only [h, caughtPure, bindPure]
  rfl


private theorem allocRead (r : Runtime) (name query : String) (n : Nat) :
    (allocLocal r name n).lookupLocal? query =
      if name = query then some (.memoryRef r.nextMemory) else r.lookupLocal? query :=
  declareRead _ _ _ _

private theorem allocLoad (r : Runtime) (name : String) (n : Nat) :
    (allocLocal r name n).loadMemory? r.nextMemory = some (.bytes (List.replicate n 0)) :=
  Inv43Copy.loadOverwritten r _ _

private theorem allocFrame (r : Runtime) (name : String) (n j : Nat) (hne : j ≠ r.nextMemory) :
    (allocLocal r name n).loadMemory? j = r.loadMemory? j :=
  Inv43Copy.loadFramed r _ j _ hne

theorem allocationRuns (f : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (src : Nat) (bs : List Source.Byte) (bounded : bs.length ≤ 49150)
    (old : src < r.nextMemory)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hm : r.loadMemory? src = some (.bytes bs))
    (allowed : ∀ limit, c.memoryAllocationLimit? = some limit → bs.length - bs.length / 2 ≤ limit) :
    halfDecl.eval (f+1) t c r = pure (.normal (halfRuntime r bs.length)) ∧
    firstDecl.eval (f+1) t c (halfRuntime r bs.length) = pure (.normal (firstRuntime r bs.length)) ∧
    secondDecl.eval (f+1) t c (firstRuntime r bs.length) = pure (.normal (secondRuntime r bs.length)) := by
  let n := bs.length
  have fits : n < R := Nat.lt_of_le_of_lt bounded (by decide)
  have hk : n / 2 < R := by omega
  have hm' : n - n / 2 < R := by omega
  have hFirstSize := allocCheck c (n / 2) (by omega) (by
    intro limit h
    have := allowed limit h
    omega)
  have hSecondSize := allocCheck c (n - n / 2) (by omega) allowed
  have readHalf : (halfRuntime r n).lookupLocal? "firstLength" = some (.word (n / 2)) := by
    simp [halfRuntime, declareRead]
  have readHalf' : (firstRuntime r n).lookupLocal? "firstLength" = some (.word (n / 2)) := by
    simpa [firstRuntime, allocRead] using readHalf
  have readSrc' : (firstRuntime r n).lookupLocal? "creationCode" = some (.memoryRef src) := by
    simpa [firstRuntime, allocRead, halfRuntime, declareRead] using hs
  have loadSrc' : (firstRuntime r n).loadMemory? src = some (.bytes bs) :=
    (allocFrame (halfRuntime r n) "first" (n / 2) src (by
      change src ≠ r.nextMemory
      omega)).trans hm
  constructor
  · rw [halfDecl, Source.Stmt.eval]
    simp only [halfFuel c r src bs hs hm fits, caughtPure, bindPure]
    rfl
  constructor
  · apply allocationDecl
    exact Inv43Copy.allocation 2 c _ _ _ _ _ hk (halfRead 1 c _ _ readHalf) hFirstSize
  · apply allocationDecl
    exact Inv43Copy.allocation 11 c _ _ _ _ _ hm'
      (secondLength 3 c _ src bs readSrc' loadSrc' fits readHalf') hSecondSize


theorem loopLocals (r : Runtime) (src : Nat) (bs : List Source.Byte)
    (old : src < r.nextMemory)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hm : r.loadMemory? src = some (.bytes bs)) :
    let n := bs.length
    let a := r.nextMemory
    let b := a + 1
    let q := loopRuntime r n
    src ≠ a ∧ src ≠ b ∧ a ≠ b ∧
    q.lookupMemoryRef? "creationCode" = some src ∧
    q.lookupMemoryRef? "first" = some a ∧ q.lookupMemoryRef? "second" = some b ∧
    q.lookupLocal? "firstLength" = some (.word (n / 2)) ∧
    q.lookupLocal? "#copy_index" = some (.word 0) ∧
    q.loadMemory? src = some (.bytes bs) ∧
    q.loadMemory? a = some (.bytes (List.replicate (n / 2) 0)) ∧
    q.loadMemory? b = some (.bytes (List.replicate (n - n / 2) 0)) := by
  dsimp only
  let n := bs.length
  have srcA : src ≠ r.nextMemory := by omega
  have srcB : src ≠ r.nextMemory + 1 := by omega
  have ab : r.nextMemory ≠ r.nextMemory + 1 := by omega
  have qread (name : String) :
      (loopRuntime r n).lookupLocal? name =
        if "#copy_index" = name then some (.word 0) else
        if "second" = name then some (.memoryRef (r.nextMemory+1)) else
        if "first" = name then some (.memoryRef r.nextMemory) else
        if "firstLength" = name then some (.word (n / 2)) else r.lookupLocal? name := by
    simp only [loopRuntime, declareRead, scopeRead, secondRuntime, firstRuntime, allocRead, halfRuntime]
    rfl
  have qload (j : Nat) : (loopRuntime r n).loadMemory? j = (secondRuntime r n).loadMemory? j := rfl
  have srcLoad := (allocFrame (halfRuntime r n) "first" (n/2) src srcA).trans hm
  dsimp only [n] at qread
  refine ⟨srcA, srcB, ab, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · simp [Runtime.lookupMemoryRef?, qread, hs]
  · simp [Runtime.lookupMemoryRef?, qread]
  · simp [Runtime.lookupMemoryRef?, qread]
  · simp [qread]
  · simp [qread]
  · rw [qload]
    exact (allocFrame (firstRuntime r n) "second" (n-n/2) src srcB).trans srcLoad
  · rw [qload]
    exact (allocFrame (firstRuntime r n) "second" (n-n/2) r.nextMemory ab).trans
      (allocLoad (halfRuntime r n) "first" (n/2))
  · rw [qload]
    exact allocLoad (firstRuntime r n) "second" (n-n/2)

private theorem memoryLength (c : Context) (r : Runtime) (name : String) (id : Nat)
    (bytes : List Source.Byte) (localRef : r.lookupMemoryRef? name = some id)
    (loaded : r.loadMemory? id = some (.bytes bytes)) :
    (Source.Expr.length (.var name)).eval c r = pure (.word bytes.length, r) := by
  have localValue : r.lookupLocal? name = some (.memoryRef id) := by
    unfold Runtime.lookupMemoryRef? at localRef
    split at localRef <;> simp_all
  change (Source.Expr.length (.var name)).evalFuel 3 c r = _
  rw [Source.Expr.evalFuel]
  simp only [Runtime.lookupStorageBase?, localValue]
  rw [Source.Expr.evalFuel]
  simp only [Runtime.lookupStorageBase?, localValue, Runtime.derefMemoryValue, loaded,
    Value.length?, bindPure, liftOk]

theorem loopLengths (c : Context) (r : Runtime) (src : Nat) (bs : List Source.Byte)
    (old : src < r.nextMemory)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hm : r.loadMemory? src = some (.bytes bs)) :
    let n := bs.length
    let q := loopRuntime r n
    (Source.Expr.length (.var "creationCode")).eval c q = pure (.word n, q) ∧
    (Source.Expr.length (.var "first")).eval c q = pure (.word (n / 2), q) ∧
    (Source.Expr.length (.var "second")).eval c q = pure (.word (n - n / 2), q) := by
  obtain ⟨_, _, _, hsrc, ha, hb, _, _, msrc, ma, mb⟩ := loopLocals r src bs old hs hm
  refine ⟨memoryLength c _ _ _ _ hsrc msrc, ?_, ?_⟩
  · simpa only [List.length_replicate] using memoryLength c _ _ _ _ ha ma
  · simpa only [List.length_replicate] using memoryLength c _ _ _ _ hb mb

private theorem evalCons (f : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (s : Source.Stmt) (rest : List Source.Stmt) :
    Source.Stmt.evalList f t c r (s :: rest) = (do
      match ← s.eval f t c r with
      | .normal q => Source.Stmt.evalList f t c q rest
      | result => pure result) := by
  rw [Source.Stmt.evalList]
  rfl

private theorem evalBlock (f : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (ss : List Source.Stmt) :
    (Source.Stmt.block ss).eval (f+1) t c r = (do
      let result ← Source.Stmt.evalList f t c r.pushScope ss
      pure (result.mapRuntime Runtime.popScope)) := by rw [Source.Stmt.eval]

/-- Resume at the original first while. On completion, leave its scope,
    execute the original second loop, leave the copy block, and run the return. -/
def resume (f : Nat) (t : FunctionTable) (c : Context) (q : Runtime) : SolI Result :=
  (((Source.Stmt.evalList (f+1) t c q [firstWhile] >>= fun result =>
        pure (result.mapRuntime Runtime.popScope)) >>= fun result =>
      match result with
      | .normal r => Source.Stmt.evalList (f+2) t c r [secondLoop]
      | result => pure result) >>= fun result =>
    pure (result.mapRuntime Runtime.popScope)) >>= fun result =>
  match result with
  | .normal r => Source.Stmt.evalList (f+3) t c r [ret]
  | result => pure result

/-- Cut the inner checked store block at the first while, with fuel and scope
    restoration inherited from the real evaluator. The input is at block entry
    with its memory parameter already localized. -/
theorem storeToFirstWhile (f : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (src : Nat) (bs : List Source.Byte) (positive : 0 < bs.length) (bounded : bs.length ≤ 49150)
    (old : src < r.nextMemory)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hm : r.loadMemory? src = some (.bytes bs))
    (allowed : ∀ limit, c.memoryAllocationLimit? = some limit → bs.length - bs.length / 2 ≤ limit) :
    (Source.Stmt.block storeBody).eval (f+4) t c r = (do
      let result ← resume f t c (loopRuntime r.pushScope bs.length)
      pure (result.mapRuntime Runtime.popScope)) := by
  let q := r.pushScope
  have hg := guardRuns (f+2) t c q src bs positive bounded hs hm
  obtain ⟨hh, ha, hb⟩ := allocationRuns (f+2) t c q src bs bounded old hs hm allowed
  have hi : indexDecl.eval (f+1) t c (secondRuntime q bs.length).pushScope.pushScope =
      pure (.normal (loopRuntime q bs.length)) := by
    rw [indexDecl, Source.Stmt.eval]
    rfl
  dsimp only [q] at hg hh ha hb hi
  change guard.eval (f+3) t c r.pushScope = _ at hg
  change halfDecl.eval (f+3) t c r.pushScope = _ at hh
  change firstDecl.eval (f+3) t c (halfRuntime r.pushScope bs.length) = _ at ha
  change secondDecl.eval (f+3) t c (firstRuntime r.pushScope bs.length) = _ at hb
  simp only [evalBlock, storeBody, evalCons, hg, bindPure, hh, ha, hb,
    copyBlock, hi, resume]


/-- Select the actual inner block after the projection's parameter/return prologue. -/
def projectedStore : Option Source.Stmt :=
  match projectedBody with
  | some (.block [_, _, _, store]) => some store
  | _ => none

theorem projectedStore_eq : projectedStore = some (.block storeBody) := by
  rw [projectedStore, projectedBody_eq]
  rfl

theorem projectedStoreToFirstWhile (f : Nat) (t : FunctionTable) (c : Context) (r : Runtime)
    (src : Nat) (bs : List Source.Byte) (positive : 0 < bs.length) (bounded : bs.length ≤ 49150)
    (old : src < r.nextMemory)
    (hs : r.lookupLocal? "creationCode" = some (.memoryRef src))
    (hm : r.loadMemory? src = some (.bytes bs))
    (allowed : ∀ limit, c.memoryAllocationLimit? = some limit → bs.length - bs.length / 2 ≤ limit) :
    projectedStore.map (Source.Stmt.eval (f+4) t c r) =
      some (do
        let result ← resume f t c (loopRuntime r.pushScope bs.length)
        pure (result.mapRuntime Runtime.popScope)) := by
  rw [projectedStore_eq, Option.map, storeToFirstWhile f t c r src bs positive bounded old hs hm allowed]

end Inv43Prefix
