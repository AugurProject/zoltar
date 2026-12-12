import Inv08MainPublicReleaseProved
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainCheckpoint
open MainExpiry MainPreview

abbrev a0 := "_ic_arg_0"
abbrev castRet := "_ret___library_CheckedCast_toUint48_0"
abbrev releaseRet := "_ret_release_0"
abbrev hoist := "_sol_hoist_0"
abbrev viewed := "#view722"
abbrev castKey := "__internal___library_CheckedCast_toUint48(uint256)#[SolidCore.Solidity.Ty.uint 256]"
def castBody := block [assign "value" (wvar "value"),Stmt_skip,block [
  Stmt_requireStmt (Expr_binary BinaryOp_le (wvar "value") (clean (num (2^48-1))))
    (Option_some (lit "Timestamp exceeds uint48")),ret (Expiry.uint48 (wvar "value"))]]
def castSetup := block [decl a0 (Option_some (clean MainPublicRelease.blockTime)),decl castRet Option_none,
  callCaptured castKey [castRet] [a0],assign hoist (varP castRet)]
def releaseSteps := [Expiry.typed a0 (Expiry.w48 viewed),decl releaseRet Option_none,
  callCaptured MainPublicRelease.key [releaseRet] [a0],assign hoist (varP releaseRet)]
def releaseCall := block releaseSteps
def advanceSteps := [decl hoist Option_none,castSetup,
  decl viewed (Option_some (Expiry.uint48 (Expiry.uint48 (Expiry.w48 hoist)))),
  decl hoist Option_none,releaseCall,ret (wvar hoist)]
def advanceBody := block advanceSteps
def advanced := Expr_binary BinaryOp_gt (clean MainPublicRelease.blockTime) (clean (refField "releasedThrough"))
def branch := Stmt_ifElse advanced advanceBody Stmt_skip
def captured := Stmt_captureReturn (seq [lit "ethAmount"]) (block [branch])
def modifiers := block [MainCloneAuthority.callerGuard,captured]
def body := block [Stmt_skip,block [modifiers]]
abbrev key := "__internal_checkpoint()#[]"
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)

def selectedCast := model.core.table.lookup? castKey
theorem castPresent : selectedCast.isSome := by native_decide
def castFn := selectedCast.get castPresent
theorem castSource : castFn.body=castBody.value := castBody.sound _ (by native_decide)

end Inv08.MainCheckpoint
