import Inv32OneArg
open SolidCore.Solidity.Source Inv32Division Inv32Scalar Inv32Product Inv32Actions
namespace Inv32CeilFlags
/-- Return local of the inlined `Math.unsignedRoundsUp` call. -/
abbrev rUp := "_ret___library_Math_unsignedRoundsUp_0"
/-- Return local of the inlined `SafeCast.toUint` call. -/
abbrev toU := "_ret___library_SafeCast_toUint_0"
/-- First hoisted temporary: whether the rounding mode rounds up. -/
abbrev h0 := "_sol_hoist_0"
/-- Second hoisted temporary: whether to add one to the floor quotient. -/
abbrev h1 := "_sol_hoist_1"
/-- Third hoisted temporary: the floor quotient. -/
abbrev h2 := "_sol_hoist_2"
/-- Fourth hoisted temporary: the rounding increment as a word. -/
abbrev h3 := "_sol_hoist_3"
/-- Runtime at the start of the rounding `mulDiv` body, inside its two enclosing scopes. -/
def base (r : Runtime) (x y d : Nat) (up : Bool := true) :=
  (r.withFrame [("x",.word x),("y",.word y),("denominator",.word d),("rounding",.word (boolWord up)),("_ret0",.word 0)]).pushScope.pushScope
/-- Store `unsignedRoundsUp(rounding)` in the first temporary. -/
def first := Inv32OneArg.code h0 rUp Inv32Bodies.RoundsUp.key .uint256 .bool (.var "rounding")
/-- Whether `mulmod(x, y, denominator)` is positive. -/
def condR := Inv32WideGuards.gtF (clean Inv32Borrow.productMod) (literal 0)
/-- Rounds up and the product leaves a remainder. -/
def test : Expr := .binary .boolAnd (.var h0) condR.core
/-- Store `toUint` of the rounding test in the second temporary. -/
def second := Inv32OneArg.code h1 toU Inv32Bodies.ToUint.key .bool .uint256 test
/-- Whether the denominator does not divide the product. -/
def hasRemainder (x y d : Nat) := decide (0 < x*y%d)
/-- Statements of the innermost block of the ceiling `mulDiv` body. -/
def ss := match Inv32Bodies.Ceil.body with | .block [_,_,_,_,_,.block stmts] => stmts | _ => []
theorem begins : ss.take 4 = [.varDecl .bool h0 none,first,.varDecl .uint256 h1 none,second] := by rfl

theorem firstStepAt (t : FunctionTable) (linked : Inv32Library.LinkAt t Inv32Bodies.RoundsUp.key
    [.word "rounding"] [.flag "_ret0"] Inv32Bodies.RoundsUp.body)
    (n : Nat) (c : Context) (r : Runtime) (x y d : Nat) (up : Bool) :
    let root := base r x y d up
    Stmt.eval (n+6) t c (Inv32OneArg.store root h0 0) first =
      pure (.normal (Inv32OneArg.store root h0 (boolWord up))) := by
  let rt := base r x y d up
  apply Inv32OneArg.execute (n+3) _ _ rt _ _ _ _ _ _ (boolWord up) (boolWord up)
    (by decide) (by decide) (by decide)
  · rw [Ty.coerceValue?]
  · rw [Ty.defaultValue]
  · exact Inv32Guards.readWord _ _ _ _ _ rfl
  · cases up
    · exact Inv32FlagCalls.roundsUpAt t linked n c _ _ _ (0 : Fin 4) rfl
    · exact Inv32FlagCalls.roundsUpAt t linked n c _ _ _ (1 : Fin 4) rfl

/-- `firstStepAt` for the deployed function table when rounding up. -/
theorem firstStep (n : Nat) (c : Context) (r : Runtime) (x y d : Nat) :
    let root := base r x y d true
    Stmt.eval (n+6) Inv32Dispatch.model.core.table c (Inv32OneArg.store root h0 0) first =
      pure (.normal (Inv32OneArg.store root h0 (boolWord true))) :=
  firstStepAt Inv32Dispatch.model.core.table Inv32Library.linkRoundsUp n c r x y d true

private theorem modRun (ctx : Bool) (env : Env) (x y d : Nat) (hx : x<R) (hy : y<R) (hd : d<R)
    (hp : 0<d) (X : env "x" = some x) (Y : env "y" = some y) (D : env "denominator" = some d) :
    condR.run ctx env = some (boolWord (hasRemainder x y d)) := by
  have m : Inv32Borrow.productMod.run ctx env = some (x*y%d) := Inv32Borrow.modValue _ _ _ _ hx hy hd hp X Y D
  have mr := lt_trans (Nat.mod_lt (x*y) hp) hd
  have cl := Inv32ProductValues.cleanup _ ctx env _ mr m
  have gt : BinaryOp.apply ctx .gt (.word (x*y%d)) (.word 0) = .ok (.word (if 0<x*y%d then 1 else 0)) :=
    Inv32WideGuards.gtWord _ _ mr (by decide)
  simp [condR,Inv32WideGuards.gtF,binary,cl,literal,show normWord 0 = 0 by decide,gt,projectWord,hasRemainder,boolWord]
theorem testValue (c : Context) (r : Runtime) (x y d : Nat) (hx : x<R) (hy : y<R) (hd : d<R) (hp : 0<d)
    (X : locals r "x" = some x) (Y : locals r "y" = some y) (D : locals r "denominator" = some d)
    (flag : r.lookupLocal? h0 = some (.word 1)) :
    Expr.eval c r test = pure (.word (boolWord (hasRemainder x y d)),r) := by
  have model : Models r (locals r) := by
    intro k v h; cases H : r.lookupLocal? k with
    | none => simp [locals,H] at h
    | some val => cases val <;> simp_all [locals]
  have right := condR.sound (test.orderFuel) c r (locals r) _ (by decide) model (modRun _ _ _ _ _ hx hy hd hp X Y D)
  have left : Expr.evalFuel test.orderFuel c r (.var h0) = pure (.word 1,r) := Inv32Guards.readWord _ _ _ _ _ flag
  unfold test at left
  unfold Expr.eval test; rw [Expr.evalFuel,left]
  change (do let (v,s) ← Expr.evalFuel test.orderFuel c r condR.core; let w ← liftM v.expectWord
             pure (Value.word (boolWord (wordTruthy w)),s)) = _
  rw [right]; cases hasRemainder x y d <;> rfl

theorem secondStepAt (t : FunctionTable) (linked : Inv32Library.LinkAt t Inv32Bodies.ToUint.key
    [.flag "b"] [.word "u"] Inv32Bodies.ToUint.body)
    (n : Nat) (c : Context) (r : Runtime) (x y d : Nat) (up : Bool)
    (hx : x<R) (hy : y<R) (hd : d<R) (hp : 0<d) :
    let root := Inv32OneArg.store (base r x y d up) h0 (boolWord up)
    Stmt.eval (n+9) t c (Inv32OneArg.store root h1 0) second =
      pure (.normal (Inv32OneArg.store root h1 (boolWord (up && hasRemainder x y d)))) := by
  let rt := Inv32OneArg.store (base r x y d up) h0 (boolWord up)
  let bit := up && hasRemainder x y d
  apply Inv32OneArg.execute (n+6) _ _ rt _ _ _ _ _ _ (boolWord bit) (boolWord bit)
    (by decide) (by decide) (by decide)
  · exact Inv32Hoist.boolCoerce _
  · rw [Ty.defaultValue]
  · cases up with
    | true => exact testValue _ _ _ _ _ hx hy hd hp rfl rfl rfl rfl
    | false =>
      let st := (Inv32OneArg.store rt h1 0).pushScope
      have zero : Expr.evalFuel test.orderFuel c st (.var h0) = pure (.word 0,st) :=
        Inv32Guards.readWord _ _ _ _ _ rfl
      unfold test at zero
      unfold Expr.eval test
      rw [Expr.evalFuel,zero]
      rfl
  · exact Inv32FlagCalls.toUintAt t linked n c _ _ _ bit rfl

/-- `secondStepAt` for the deployed function table when rounding up. -/
theorem secondStep (n : Nat) (c : Context) (r : Runtime) (x y d : Nat)
    (hx : x<R) (hy : y<R) (hd : d<R) (hp : 0<d) :
    let root := Inv32OneArg.store (base r x y d true) h0 (boolWord true)
    Stmt.eval (n+9) Inv32Dispatch.model.core.table c (Inv32OneArg.store root h1 0) second =
      pure (.normal (Inv32OneArg.store root h1 (boolWord (true && hasRemainder x y d)))) :=
  secondStepAt Inv32Dispatch.model.core.table Inv32Library.linkToUint n c r x y d true hx hy hd hp
end Inv32CeilFlags
