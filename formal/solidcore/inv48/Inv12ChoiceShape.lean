import Inv12Model
import Inv08Members
open SolidCore.Solidity.Source Inv03.Bodies Inv32Shapes
namespace Inv12
/-- Pattern for reading member `i` of struct variable `name` as a cleaned `uint256`. -/
def member (name : String) (i : Nat) := clean (Inv08.Integral.member name i)
/-- Pattern for the hoisted floor-division call on `fork[2]`, `branch[5]` and `fork[1]`. -/
def quotient := hoist Inv32Bodies.Floor.key Inv32FloorHoist.ret [(Inv32FloorHoist.a0,member "fork" 2),
  (Inv32FloorHoist.a1,member "branch" 5),(Inv32FloorHoist.a2,member "fork" 1)]
private def parentCash : Pattern LValue :=
  ⟨.index (.var "branch") (.word 6), fun | .index (.var "branch") (.word 6) => true | _ => false,
    by intro v h; dsimp only at h; split at h <;> simp_all⟩
/-- Pattern for assigning the copied hoisted quotient to `branch[6]`. -/
def writeCash := Stmt_assign parentCash copied
/-- Whether a statement is the `require` that reverts with "Fork commitment missing". -/
def missingGuard : Stmt → Bool
  | .requireStmt _ (some "Fork commitment missing") => true
  | _ => false
/-- Three statements following the "Fork commitment missing" guard in the captured body of the model's `choose` function. -/
def allocationCode : Option (List Stmt) := do
  let fn ← model.core.findFunctionByName? "choose"
  let .block [_,_,.block [.block [_,_,.captureReturn [] (.block stmts),_]]] := fn.body | none
  let _::code := stmts.dropWhile (fun s => !missingGuard s) | none
  pure (code.take 3)
theorem fromCoordinator : allocationCode=some [(decl tmp Option_none).value,quotient.value,writeCash.value] :=
  (Option_some (seq [decl tmp Option_none,quotient,writeCash])).sound _ (by native_decide)
end Inv12
