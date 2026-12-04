import Inv39AuthNonce
import Inv39CleanParameters
import Inv39CancelTerms
import Inv39DirectApprove
open SolidCore.Solidity.Source
namespace Inv39.Auth
/-- Watched locals of the permit signature checks: `owner`, `spender` and `value`. -/
def permitWatch : Watch := fun k=>k=="owner" || k=="spender" || k=="value"
/-- Parameters of `permit`: `owner`, `spender`, `value`, `deadline`, `v`, `r` and `s`. -/
def permitParams : List BindingDecl := [⟨"owner",.address,false⟩,⟨"spender",.address,false⟩,⟨"value",.uint256,false⟩,⟨"deadline",.uint256,false⟩,⟨"v",.uint256,false⟩,⟨"r",.fixedBytes 32,false⟩,⟨"s",.fixedBytes 32,false⟩]
/-- Parameter cleanup statements at the start of `permit`. -/
def permitPrologue : List Stmt := [.skip,.skip,clean 256 "value",clean 256 "deadline",clean 8 "v",.skip,.skip]
/-- Pattern for the three-argument `_approve(owner, spender, value)` call. -/
def grant := Allowance.prep "owner" "spender" Allowance.approve3Key
/-- Lowered `permit` body with deadline check `deadline`, digest statement `hash` and signature check `sig`. -/
def permitBody (deadline : Expr) (hash sig : Stmt) := Stmt.block (permitPrologue ++ [.block (.requireStmt deadline (some "ERC2612 permit expired")::(binds++[bumpStmt,hash,sig,grant.value]))])
end Inv39.Auth
