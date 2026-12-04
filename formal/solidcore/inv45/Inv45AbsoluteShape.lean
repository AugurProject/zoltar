import Inv45Model
import Inv03Bodies
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv45.Shapes
/-- Pattern for the 256-bit signed cleanup cast applied to `e`. -/
def signedCast (e : Pattern Source.Expr) := Expr_castOp (⟨.intCleanup,(fun | .intCleanup=>true | _=>false),by intro v h;cases v <;> simp_all⟩) (lit 256) e
/-- Pattern for the signed integer literal whose word is `v`. -/
def signedLiteral (v : Nat) : Pattern Source.Expr where
  value := .intWord v
  test | .intWord i => i == v | _ => false
  sound e h := by split at h <;> simp_all
/-- Pattern for unary negation of `e`. -/
def negative (e : Pattern Source.Expr) := Expr_unary (⟨.neg,(fun | .neg=>true | _=>false),by intro v h;cases v <;> simp_all⟩) e
/-- Pattern for the comparison `x >= y`. -/
def ge (x y : Pattern Source.Expr) := Expr_binary (⟨.ge,(fun | .ge=>true | _=>false),by intro v h;cases v <;> simp_all⟩) x y
/-- Pattern reading the `value` parameter. -/
abbrev value := varP "value"
/-- Pattern for the lowered `value >= 0` test. -/
def nonnegative := ge (signedCast value) (signedLiteral 0)
/-- Pattern for the lowered `uint256(value)` return on the nonnegative branch. -/
def positive := clean (Expr_castOp CastKind_uintCast (lit 256) value)
/-- Pattern for the lowered unchecked `uint256(-(value + 1)) + 1` on the negative branch. -/
def mag :=
  let plusOne := Expr_binary BinaryOp_add value (signedLiteral 1)
  let negated := signedCast (signedCast (signedCast (negative plusOne)))
  clean (clean (Expr_binary BinaryOp_add (clean (clean negated)) (num 1)))
/-- Pattern for the lowered body of `ScalarOutcomes.absoluteInt256`. -/
def absoluteBody := block [assign "value" (signedCast value), Stmt_skip,block
  [Stmt_ifElse nonnegative (ret positive) Stmt_skip,Stmt_unchecked (block [ret mag])]]
/-- Function-table key of the lowered `ScalarOutcomes.absoluteInt256`. -/
abbrev absoluteKey := "__internal___library_ScalarOutcomes_absoluteInt256(int256)#[SolidCore.Solidity.Ty.int 256]"
/-- Lookup of `absoluteInt256` in the checked model's function table. -/
def absoluteFn? := model.core.table.lookup? absoluteKey
theorem existsFn : absoluteFn?.isSome := by native_decide
/-- The lowered `absoluteInt256` function, present by `existsFn`. -/
def absoluteFn := absoluteFn?.get existsFn
theorem absoluteSource : absoluteFn.body=absoluteBody.value :=
  absoluteBody.sound _ (by native_decide)
private def sig : List BindingDecl → List BindingDecl → Bool
  | [⟨"value",.int256,false⟩],[⟨"_ret0",.uint256,false⟩] => true
  | _,_ => false
theorem absoluteSignature : absoluteFn.params=[⟨"value",.int256,false⟩] ∧ absoluteFn.returns=[⟨"_ret0",.uint256,false⟩] := by
  have h : sig absoluteFn.params absoluteFn.returns := by native_decide
  generalize absoluteFn.params=ps at *
  generalize absoluteFn.returns=rs at *
  unfold sig at h;split at h <;> simp_all
end Inv45.Shapes
