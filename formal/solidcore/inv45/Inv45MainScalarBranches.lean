import Inv45ScalarCommonBranches
import Inv45MainScalarShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MainScalar
open Scalar Bytes
theorem tagRead (c : Context) (r : Runtime) (k d n : Nat) (D : d<R) (N : n<R) (pos : 0<n) (P : MainNumeric.product d n k<R)
    (productHere : r.lookupLocal? "remainderProduct"=some (.word (MainNumeric.product d n k))) (delta : r.lookupLocal? "diffU"=some (.word d))
    (ticks : r.lookupLocal? "numTicks"=some (.word n)) :
    Inv40.Reads c r tagCond.value (if d<n ∧ k*d%n≠0 then 1 else 0) := by
  let a := Expr_binary BinaryOp_lt (wvar "diffU") (wvar "numTicks")
  let b := neZero tagRemainder
  have lhs : Inv40.Reads c r a.value (if d<n then 1 else 0) :=
    Inv08.ReleaseQuote.binary (MulDiv.wordVar _ _ _ _ D delta) (MulDiv.wordVar _ _ _ _ N ticks) .lt
      (by intro h;cases h) (by intro h;cases h) (Inv32QuoteExpr.lt _ _ _ D N)
  have remainder := MainNumeric.remainderRead c r (MainNumeric.product d n k) n P N pos productHere ticks
  rw [(MainNumeric.decomposition d n k pos).2] at remainder
  have rhs : Inv40.Reads c r b.value (if k*d%n=0 then 0 else 1) :=
    nonzero remainder (lt_trans (Nat.mod_lt _ pos) N)
  intro fuel enough;change a.value.orderFuel+b.value.orderFuel+1≤fuel at enough
  cases fuel with
  | zero => omega
  | succ f =>
    change Expr.evalFuel (f+1) c r (.binary .boolAnd a.value b.value)=_
    rw [Expr.evalFuel,lhs f (by omega)]
    by_cases small : d<n
    · rw [ite_eq_left small]
      change (do let (v,z) ← Expr.evalFuel f c r b.value
                 let w ← liftM v.expectWord
                 pure (Value.word (boolWord (wordTruthy w)),z))=_
      rw [rhs f (by omega)]
      by_cases eq : k*d%n=0
      · rw [ite_eq_left eq,ite_eq_right (by simp [eq])];rfl
      · rw [ite_eq_right eq,ite_eq_left ⟨small,eq⟩];rfl
    · rw [ite_eq_right small,ite_eq_right (by simp [small])]
      rfl
end Inv45.MainScalar
