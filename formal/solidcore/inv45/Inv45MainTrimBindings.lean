import Inv45MainTrim
import Inv32Shapes

open SolidCore.Solidity.Source Inv32Shapes
namespace Inv45.MainTrim

private def loopPattern : Pattern Stmt where
  value := loop
  test
    | .whileLoop
        (.binary .eq (.castOp .uintCleanup 256 (.castOp .uintCleanup 256
          (.binary .mod (.castOp .uintCleanup 256 (.var "fractionalPart")) (.word 10)))) (.word 0))
        (.block [.exprStmt (.assignment (some .div) (some (.uint 256)) (.var "fractionalPart") (.word 10)),
          .exprStmt (.incDec .sub true (some (.uint 256)) (.var "width"))]) => true
    | _ => false
  sound s h := by split at h <;> simp_all [loop,test,work,divide,down,clean]

abbrev key := "__internal___library_ScalarOutcomes_intToDecimalString(int256,uint256)#[SolidCore.Solidity.Ty.int 256, SolidCore.Solidity.Ty.uint 256]"
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present

/-- The current formatter's actual numeric loop, after width initialization. -/
def selectLoop : Stmt → Option Stmt
  | .block [_,_,_,.block steps] => steps[12]?
  | _ => none

theorem source : selectLoop fn.body = some loop :=
  (Option_some loopPattern).sound _ (by native_decide)

theorem generated_run (fuel : Nat) (c : Context) (r : Runtime) (w q : Nat)
    (positive : 0<q) (fraction : q<10^w) (word : q<Inv32Division.R) (width : w<Inv32Division.R) :
    ∃ actual, selectLoop fn.body = some actual ∧
      Stmt.eval (fuel+w+4) model.core.table c (slots r w q) actual =
        pure (.normal (slots r (trim w q).1 (trim w q).2)) := by
  refine ⟨loop,source,?_⟩
  rw [show fuel+w+4=(fuel+w+3)+1 by omega,show loop=Stmt.whileLoop test work from rfl,Stmt.eval]
  exact run fuel model.core.table c r w q positive fraction word width

#print axioms generated_run
#print axioms normalized
#print axioms examples
end Inv45.MainTrim

private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv45.MainTrim.generated_run, ``Inv45.MainTrim.normalized, ``Inv45.MainTrim.examples] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected INV-45 numeric trim axiom {dep}"
