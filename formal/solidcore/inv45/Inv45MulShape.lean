import Inv45Model
import Inv03Bodies
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv45.MulDiv
/-- Function-table key of the lowered `ScalarOutcomes.mulDiv`. -/
abbrev key := "__internal___library_ScalarOutcomes_mulDiv(uint256,uint256,uint256)#[SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256]"
/-- Pattern for two nested cleanups of `v`. -/
abbrev twice (v : Pattern Source.Expr) := clean (clean v)
/-- Pattern for a binary operation. -/
abbrev op := Expr_binary
/-- Pattern for bitwise negation. -/
abbrev negBits := Expr_unary UnaryOp_bitNot
/-- Pattern reading a word local. -/
abbrev v := wvar
/-- Pattern for the literal `0`. -/
abbrev zero := num 0
/-- Pattern for the literal `1`. -/
abbrev one := num 1
/-- Pattern for `e == 0`. -/
def equalZero (e : Pattern Source.Expr) := op BinaryOp_eq e zero
/-- Pattern for the lowered word difference `x - y`. -/
def sub (x y : Pattern Source.Expr) := twice (op BinaryOp_sub x y)
/-- Pattern for the lowered word product `x * y`. -/
def mul (x y : Pattern Source.Expr) := twice (op BinaryOp_mul x y)
/-- Pattern for the lowered word quotient `x / y`. -/
def div (x y : Pattern Source.Expr) := twice (op BinaryOp_div x y)
/-- Pattern converting the test `p` to the word `1` or `0`. -/
def testWord (p : Pattern Source.Expr) := Expr_ternary p one zero
/-- Pattern assigning `val` to `dst`, or zero when `test` is zero. -/
def guarded (dst : String) (test val : Pattern Source.Expr) :=
  Stmt_ifElse (equalZero test) (assign dst zero) (assign dst val)
/-- Pattern computing the 512-bit product of `x` and `y` into `prod1` and `prod0`. -/
def productBlock :=
  let allOnes := twice (negBits zero)
  let remainder := clean (Expr_mulMod (v "x") (v "y") allOnes)
  let correction := testWord (op BinaryOp_lt (v "mm") (v "prod0"))
  block [decl "mm" Option_none,guarded "mm" allOnes remainder,
    assign "prod0" (mul (v "x") (v "y")),
    assign "prod1" (sub (sub (v "mm") (v "prod0")) correction)]
/-- Pattern subtracting `mulmod(x, y, denominator)` from the 512-bit product. -/
def remainderBlock :=
  let rem := clean (Expr_mulMod (varP "x") (varP "y") (varP "denominator"))
  let carry := testWord (op BinaryOp_gt (v "remainder") (v "prod0"))
  block [guarded "remainder" (v "denominator") rem,
    assign "prod1" (sub (v "prod1") carry),assign "prod0" (sub (v "prod0") (v "remainder"))]
/-- Pattern for the largest power of two dividing `denominator`. -/
def twos := clean (op BinaryOp_bitAnd (v "denominator") (twice (op BinaryOp_add (twice (negBits (v "denominator"))) one)))
/-- Pattern dividing `denominator` and `prod0` by `twos` and replacing `twos` with `2^256 / twos`. -/
def divideTwos :=
  let g := v "twos"
  let flipped := twice (op BinaryOp_add (Expr_ternary (equalZero g) zero (div (sub zero g) g)) one)
  block [guarded "denominator" g (div (v "denominator") g),guarded "prod0" g (div (v "prod0") g),assign "twos" flipped]
/-- Pattern for the compound assignment of `method` with `rhs` to `dst`. -/
def compound (dst : String) (method : Pattern Source.BinaryOp) (rhs : Pattern Source.Expr) :=
  Stmt_exprStmt (Expr_assignment (Option_some method) (Option_some (ValueCleanup_uint (lit 256))) (varP dst) rhs)
/-- Pattern for the initial inverse `(3 * denominator) ^ 2`, correct modulo `2^4`. -/
def seed := clean (op BinaryOp_bitXor (mul (num 3) (v "denominator")) (num 2))
/-- Pattern for one Newton iteration of the inverse of `denominator` modulo `2^256`. -/
def step := compound "inverse" BinaryOp_mul (sub (num 2) (mul (v "denominator") (v "inverse")))
/-- Pattern returning `prod0 / denominator` when `prod1` is zero. -/
def narrow := Stmt_ifElse (equalZero (v "prod1")) (block [ret (div (v "prod0") (v "denominator"))]) Stmt_skip
/-- Pattern for `require(e, msg)`. -/
def guard (e : Pattern Source.Expr) (msg : String) := Stmt_requireStmt e (Option_some (lit msg))
/-- Pattern requiring that the quotient fits in 256 bits. -/
def wideOK := guard (op BinaryOp_gt (v "denominator") (v "prod1")) "mulDiv result would overflow uint256"
/-- Statement patterns of the unchecked `mulDiv` block. -/
def allSteps := [decl "prod0" Option_none,decl "prod1" Option_none,productBlock,narrow,wideOK,
  decl "remainder" Option_none,remainderBlock,decl "twos" (Option_some twos),divideTwos,
  compound "prod0" BinaryOp_bitOr (mul (v "prod1") (v "twos")),decl "inverse" (Option_some seed)] ++
  List.replicate 6 step ++ [assign "result" (mul (v "prod0") (v "inverse"))]
/-- Pattern requiring a nonzero denominator. -/
def guardD := guard (op BinaryOp_gt (v "denominator") zero) "mulDiv denominator must be greater than zero"
/-- Pattern for the lowered body of `ScalarOutcomes.mulDiv`. -/
def body := block [param "x",param "y",param "denominator",Stmt_skip,block [guardD,Stmt_unchecked (block allSteps)]]
theorem signature : Inv32Library.LinkAt model.core.table key [.word "x",.word "y",.word "denominator"] [.word "result"] body.value :=
  Inv32Library.linkAt _ _ _ _ _ (by native_decide) ((Option_some body).sound _ (by native_decide))
theorem sameNewton : step.value=Inv32NewtonBody.step := rfl
end Inv45.MulDiv
