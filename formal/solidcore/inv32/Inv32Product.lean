import Inv32ConditionalAction
import Inv32ExactMul512
open SolidCore.Solidity.Source Inv32Scalar Inv32Actions Inv32Division
namespace Inv32Product
/-- A formula after a 256-bit cleanup cast. -/
def clean := cast .cleanup 256
/-- Equality of two words, as a flag word. -/
def eqF := binary .eq (by intro h; cases h) (by intro h; cases h)
/-- Strict less-than on two words, as a flag word. -/
def ltF := binary .lt (by intro h; cases h) (by intro h; cases h)
/-- Word subtraction, which the checked model rejects on underflow. -/
def subF := binary .sub (by intro h; cases h) (by intro h; cases h)
/-- Word multiplication, which the checked model rejects on overflow. -/
def mulF := binary .mul (by intro h; cases h) (by intro h; cases h)
/-- The largest word, `not(0)`. -/
def largest := clean (clean (unary .bitNot (literal 0)))
/-- `mulmod(a, b, not(0))`, the product modulo `2^256 - 1`. -/
def modExpr := modularProduct (clean (localWord "a")) (clean (localWord "b")) largest
/-- Wrapping product `a * b`, the low limb of the 512-bit product. -/
def lowExpr := clean (mulF (clean (localWord "a")) (clean (localWord "b")))
/-- The cleaned `mm` local holding the product modulo `2^256 - 1`. -/
def mm := clean (localWord "mm")
/-- The cleaned `low` local. -/
def low := clean (localWord "low")
/-- High limb `mm - low - (mm < low ? 1 : 0)` recovered from the two residues. -/
def highExpr := clean (subF (clean (clean (subF mm low))) (choice (ltF mm low) (literal 1) (literal 0)))
/-- Action model of the whole lowered `Math.mul512` body. -/
def program := block [
  writeCast "a" .cleanup 256 (localWord "a") (by decide),
  writeCast "b" .cleanup 256 (localWord "b") (by decide),
  noop, noop,
  block [unchecked (block [declareZero "mm", conditional (eqF largest (literal 0)) (by decide)
    (writeLiteral "mm" 0) (writeCast "mm" .cleanup 256 modExpr (by decide)),
    writeCast "low" .cleanup 256 lowExpr (by decide),
    writeCast "high" .cleanup 256 highExpr (by decide)])]]

theorem exactProgram : program.core = Inv32Bodies.Mul512.body := by rfl

theorem execute (n : Nat) (t : FunctionTable) (c : Context) (r next : Runtime)
    (enough : 6 ≤ n) (h : program.run c.checked r = some next) :
    Stmt.eval n t c r Inv32Bodies.Mul512.body = pure (.normal next) :=
  exactProgram ▸ program.sound _ _ _ _ _ (le_trans (by decide) enough) h
end Inv32Product
