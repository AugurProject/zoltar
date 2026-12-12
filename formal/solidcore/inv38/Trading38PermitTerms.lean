import Trading38NonceBump
import Trading38CleanParameters
import Trading38SigDomain
import Trading38PublicApprove
open SolidCore.Solidity.Source
namespace Trading38.Auth
open Inv39
def sigTerms (w : Watch) := accepted (extraCalls guardNames w) false w
def permitWatch : Watch := fun k=>k=="owner" || k=="spender" || k=="value"
def permitParams : List BindingDecl := [⟨"owner",.address,false⟩,⟨"spender",.address,false⟩,⟨"value",.uint256,false⟩,⟨"deadline",.uint256,false⟩,⟨"v",.uint256,false⟩,⟨"r",.fixedBytes 32,false⟩,⟨"s",.fixedBytes 32,false⟩]
def permitPrologue : List Stmt := [.skip,.skip,clean 256 "value",clean 256 "deadline",clean 8 "v",.skip,.skip]
def grant := Trading38.Allowance.prep "owner" "spender" Trading38.Allowance.approve3Key
def permitBody (deadline : Expr) (hash sig : Stmt) := Stmt.block (permitPrologue ++ [.block (.requireStmt deadline (some "ERC2612 permit expired")::[bumpStmt,hash,sig,grant.value])])
end Trading38.Auth
