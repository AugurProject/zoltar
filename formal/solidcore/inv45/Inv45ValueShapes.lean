import Inv45MulExpressions
import Inv45AbsoluteCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.Add
abbrev magSlot := "_ret___library_ScalarOutcomes_absoluteInt256_0"
abbrev temp := "_sol_hoist_0"
def intTy : Pattern Source.Ty where
  value:=.int256
  test | .int256=>true | _=>false
  sound v h:= by split at h <;> simp_all
def intConvert (e : Pattern Source.Expr) :=
  Expr_castOp (⟨.intCast,(fun | .intCast=>true | _=>false),by intro v h;cases v <;> simp_all⟩) (lit 256) e
def uintConvert := Expr_castOp CastKind_uintCast (lit 256)
def fromVar (n : String) (e : Pattern Source.Expr) := decl n (Option_some e)
abbrev max := clean (uintConvert (Shapes.signedLiteral (Signed.H-1)))
def limited (lhs rhs : Pattern Source.Expr) (msg : String) := MulDiv.guard (Expr_binary BinaryOp_le lhs rhs) msg
def extra (l r : Pattern Source.Expr) := MulDiv.twice (Expr_binary BinaryOp_add l r)
def hoist := block [Stmt_varDecl intTy (lit "_ic_arg_0") (Option_some (Shapes.signedCast (varP "value"))),
  decl magSlot Option_none, Stmt_captureReturn (seq [lit magSlot]) (Stmt_internalCall (seq [lit magSlot]) (lit Shapes.absoluteKey)
    (seq [varP "_ic_arg_0"])),assign temp (varP magSlot)]
def temporary (r : Runtime) (w : Nat) := r.withFrame [(temp,.word w)]
def magState (r : Runtime) (mag : Nat) := (temporary r mag).declareLocal "absoluteValue" (.word mag)
def tempArgs (r : Runtime) (v : Int) (result : Nat) :=
  r.withFrame [(magSlot,.word result),("_ic_arg_0",.int (Signed.word v))]
macro "store_add" : tactic => `(tactic|
  simp [temporary,tempArgs,magState,temp,magSlot,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.assignLocalRaw?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.declareLocal,
    LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
end Inv45.Add
