import Inv12Calldata
open SolidCore.Solidity.Source Inv32Shapes
namespace Inv12

/-- The premium call arguments: `source`, `child`, `branch[5]` and `fork[1]`. -/
def premiumArgs : List Expr := [.var "source", .var "child", .index (.var "branch") (.word 5), .index (.var "fork") (.word 1)]
/-- The premium call's encoded calldata expression. -/
def premiumData := encodeWordsExpr 2234981752 premiumArgs
/-- Local holding the service address returned by the security-pool getter. -/
def serviceAddress := Expr.var "#view55792"

private def dispatch : Pattern Stmt :=
  ⟨premiumCall serviceAddress premiumData, fun
   | .tryExternalCall .call (.var "#view55792") (.encode .withSelector (some (.word 2234981752)) []
       [.uint256,.uint256,.uint256,.uint256] [.var "source",.var "child",.index (.var "branch") (.word 5),.index (.var "fork") (.word 1)])
       (.word 0) none false true [] [] .skip [] => true
   | _ => false, by intro stmt h; dsimp only at h; split at h <;> simp_all; rfl⟩

/-- The premium call: last statement of the block four statements after the missing-commitment guard
in `choose`. -/
def callbackStmt : Option Stmt := do
  let fn ← model.core.findFunctionByName? "choose"
  let .block [_,_,.block [.block [_,_,.captureReturn [] (.block body),_]]] := fn.body | none
  let .block [_,_,_,callback] ← (body.dropWhile (fun s => !missingGuard s))[4]? | none
  pure callback

theorem premiumFromChoose : callbackStmt=some (premiumCall serviceAddress premiumData) :=
  (Option_some dispatch).sound _ (by native_decide)
end Inv12
