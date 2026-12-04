import Inv48RequestPrologueShape
import Inv48RequestProloguePrefix
open SolidCore.Solidity.Source Inv32Shapes
namespace Inv48.RequestPrologue
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000

/-- Pattern for a memory declaration of local `name` with the five-word quote tuple type. -/
def memoryDeclP (name : String) : Pattern Stmt where
  value := .memoryVarDecl Inv48.WholeQuote.quoteTy name none
  test | .memoryVarDecl (.tuple [.uint256,.uint256,.uint256,.uint256,.uint256]) n none => n == name | _ => false
  sound v h := by split at h <;> simp_all [Inv48.WholeQuote.quoteTy]
/-- Pattern for declaring `name` as the cleaned value of `source`. -/
def tempP (name source : String) := Stmt_varDecl Ty_uint256 (lit name)
  (Option_some (Expr_castOp CastKind_uintCleanup (lit 256) (Expr_var (lit source))))
/-- Pattern for the three hoisted quote arguments and the quote result declaration. -/
def quotePrefixP := seq [tempP "_ic_arg_0" "proposedRepPerEthPrice",
  tempP "_ic_arg_1" "requestedInitialAttoWeth",tempP "_ic_arg_2" "bountyAttoEth",
  memoryDeclP Inv48.QuoteTransport.ret]
/-- Pattern for the quote block: hoisted arguments, result declaration, quote capture and alias. -/
def quoteBlockP := Stmt_block (seq [tempP "_ic_arg_0" "proposedRepPerEthPrice",
  tempP "_ic_arg_1" "requestedInitialAttoWeth",tempP "_ic_arg_2" "bountyAttoEth",
  memoryDeclP Inv48.QuoteTransport.ret,Inv48.RequestQuote.quoteCaptureP,Inv48.QuoteTransport.aliasP])
/-- The model's public `requestSecurityPoolPrice` function. -/
def publicRequest := Inv48.Source.model.core.findFunctionByName? "requestSecurityPoolPrice"
/-- Pattern for the single `reportId` return binding. -/
def publicReturnP := seq [Inv48.EscrowTrace.bindingPattern (lit "reportId") Ty_uint256 (lit false)]
/-- Pattern for the in-place cleanup of local `name` to `bits` bits. -/
def cleanupP (bits : Nat) (name : String) := Stmt_assign (LValue_var (lit name))
  (Expr_castOp CastKind_uintCleanup (lit bits) (Expr_var (lit name)))
/-- Pattern for the public request prologue cleaning the three numeric parameters. -/
def publicPrologueP := seq [cleanupP 256 "proposedRepPerEthPrice",
  cleanupP 256 "requestedInitialAttoWeth",cleanupP 256 "bountyAttoEth",Stmt_skip]
/-- Statements of `stmt` when it is a block, otherwise none. -/
def outer (stmt : Stmt) : List Stmt := match stmt with | .block ss => ss | _ => []
/-- The request body has the hoist declaration and quote block at positions 5 and 6, and the public request has the expected parameters, return, payability and prologue. -/
def sourceCheck : Bool :=
  ((Inv48.RequestQuote.actual[5]?).map (memoryDeclP Inv48.QuoteTransport.hoist).test == some true) &&
  ((Inv48.RequestQuote.actual[6]?).map quoteBlockP.test == some true) &&
  ((publicRequest.map fun fn => quoteParamP.test fn.params && publicReturnP.test fn.returns && fn.payable && publicPrologueP.test ((outer fn.body).take 4)) == some true)

theorem checkedSource : sourceCheck = true := by native_decide

end Inv48.RequestPrologue
