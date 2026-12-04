import Inv39UnusedAuth
open SolidCore.Solidity.Source
namespace Inv39.Auth
/-- Watched locals of signature checks: the owner, `nonce`, the storage alias, `to` and `value`. -/
def watchFlag (owner : String) : Watch := fun k=>k==owner || k=="nonce" || k==target || k=="to" || k=="value"
/-- Whether a statement is accepted as a guard that preserves the watched locals. -/
def sigTerms (w : Watch) := accepted (extraCalls guardNames w) false w
/-- Statement `authorizationStorage.authorizationStates[who][nonce] = true`. -/
def declFlag (who : String) := Stmt.assign (flagPlace who) (.word 1)
/-- Statement emitting `event(who, nonce)`. -/
def logFlag (who event : String) := Stmt.emitEvent event [.var who,.var "nonce"]
/-- Parameter cleanup statements at the start of `cancelAuthorization`. -/
def cancelPrologue : List Stmt := [.skip,.skip,.assign (.var "v") (.castOp .uintCleanup 8 (.var "v")),.skip,.skip]
/-- Lowered `cancelAuthorization` body with digest statement `hash` and signature check `sig`. -/
def cancelBody (hash sig : Stmt) := Stmt.block (cancelPrologue ++ [.block (binds++[unusedFlag "authorizer",hash,sig,declFlag "authorizer",logFlag "authorizer" "AuthorizationCanceled"])])
/-- Parameters of `cancelAuthorization`: `authorizer`, `nonce`, `v`, `r` and `s`. -/
def cancelParams : List BindingDecl := [⟨"authorizer",.address,false⟩,⟨"nonce",.fixedBytes 32,false⟩,⟨"v",.uint256,false⟩,⟨"r",.fixedBytes 32,false⟩,⟨"s",.fixedBytes 32,false⟩]
end Inv39.Auth
