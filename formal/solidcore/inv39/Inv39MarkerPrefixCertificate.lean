import Inv39MarkerPrefixLocals
open SolidCore.Solidity.Source
set_option maxHeartbeats 4000000
namespace Inv39.Init.Marker.Prefix

/-- Statement `universeId = uint248(universeId_)`. -/
def universeStore : Stmt := .assign (.storage "universeId") (.castOp .uintCleanup 248 (.var "universeId_"))
/-- Whether a statement is a requirement with a read-only condition. -/
def guardSyntax : Stmt → Bool
  | .requireStmt e _ => readSyntax e
  | _ => false
/-- Whether a statement is the `universeId` store. -/
def universeSyntax : Stmt → Bool
  | .assign (.storage "universeId") (.castOp .uintCleanup 248 (.var "universeId_")) => true
  | _ => false
/-- Whether the initializer prefix consists of three read-only requirements and the `universeId` store. -/
def prefixValid (a b d e : Stmt) : Bool := guardSyntax a && guardSyntax b && guardSyntax d && universeSyntax e
theorem certificate :
    (((model.core.findFunctionByName? "initialize").bind fun f =>
      (Repeat.extract f.body).bind extractSites).map fun (a,b,d,e,_) => prefixValid a b d e)=some true := by
  native_decide

end Inv39.Init.Marker.Prefix
