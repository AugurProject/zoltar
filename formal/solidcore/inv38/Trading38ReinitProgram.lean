import Trading38ReinitControl
import Trading38ReinitDeadline
import Trading38ReinitMetadata
import Trading38InitGuardShape
open SolidCore.Solidity.Source
namespace Trading38.Reinit
def cleanVar (name : String) : SolidCore.Solidity.Source.Expr := .castOp .uintCleanup 256 (.var name)
def body (rest : List SolidCore.Solidity.Source.Stmt) : SolidCore.Solidity.Source.Stmt := .block (Initializer.initializedGuard.value::rest)
def deadlineBody (rest : List SolidCore.Solidity.Source.Stmt) : SolidCore.Solidity.Source.Stmt :=
  .block [.requireStmt deadlineTerm (some "Deadline expired"),.captureReturn ["liquidity"] (body rest)]
def deadlinePrep (rest : List SolidCore.Solidity.Source.Stmt) : SolidCore.Solidity.Source.Stmt :=
  .block [.varDecl .uint256 "_sol_mod_arg0" (some (cleanVar "deadline")),
    .varDecl .uint256 "_sol_mod_param0" (some (cleanVar "_sol_mod_arg0")),deadlineBody rest]
def protectedBody (rest : List SolidCore.Solidity.Source.Stmt) : SolidCore.Solidity.Source.Stmt :=
  .block [entryGuard,.assign (.storage "entered") (.word 1),
    .captureReturn ["liquidity"] (deadlinePrep rest),.assign (.storage "entered") (.word 0)]
def mainBody (rest : List SolidCore.Solidity.Source.Stmt) : SolidCore.Solidity.Source.Stmt := .block [protectedBody rest]
def program (rest : List SolidCore.Solidity.Source.Stmt) : SolidCore.Solidity.Source.Stmt :=
  .block [.assign (.var "yesAmount") (cleanVar "yesAmount"),
    .assign (.var "noAmount") (cleanVar "noAmount"),
    .assign (.var "minLiquidity") (cleanVar "minLiquidity"),.skip,
    .assign (.var "deadline") (cleanVar "deadline"),.skip,mainBody rest]

/-- The factorization preserves the complete certified prefix and untouched suffix. -/
theorem programExact (rest : List SolidCore.Solidity.Source.Stmt) : Initializer.fullProgram rest=program rest := by
  rfl
end Trading38.Reinit
