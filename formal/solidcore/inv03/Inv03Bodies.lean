import Inv03SettlementMath
import Inv32CeilHoist

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes
namespace Inv03.Bodies

/-- Function-table key of the lowered `SecurityPoolSettlementMath.feeBudget` library function. -/
def feeKey := "__internal___library_SecurityPoolSettlementMath_feeBudget(uint256,uint256,uint256,uint256,uint256)#[SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.uint 256]"

/-- Function-table key of the lowered `SecurityPoolSettlementMath.rawValue` library function. -/
def rawKey := "__internal___library_SecurityPoolSettlementMath_rawValue(uint256,uint256,uint256,uint8)#[SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.enum { segments := [\"Math\", \"Rounding\"] } 3]"

/-- Compiler local that receives the return value of a hoisted `rawValue` call. -/
abbrev rawRet := "_ret___library_SecurityPoolSettlementMath_rawValue_0"

/-- Compiler local that receives the return value of a hoisted `feeBudget` call. -/
abbrev feeRet := "_ret___library_SecurityPoolSettlementMath_feeBudget_0"

/-- Compiler temporary that holds the result of each hoisted internal call. -/
abbrev tmp := Inv32CeilFlags.h0

/-- Compiler local that keeps the raw value while `feeBudget` compares it with the reserved cash. -/
abbrev viewName := "#view3931"

/-- Pattern for a read of the local named `n`. -/
def varP (n : String) := Expr_var (lit n)

/-- Pattern for the uint256 literal `n`. -/
def num (n : Nat) := Expr_word (lit n)

/-- Pattern for the compiler-emitted uint256 cleanup cast around an expression. -/
def clean := Expr_castOp CastKind_uintCleanup (lit 256)

/-- Pattern for a cleaned uint256 read of the local named `n`. -/
def wvar (n : String) := clean (varP n)

/-- Pattern for the cleaned uint256 copy of the hoisted call result held in `tmp`. -/
def copied := clean (Expr_castOp CastKind_uintCast (lit 256) (varP tmp))

/-- Pattern for a uint256 local declaration named `n`. -/
def decl (n : String) := Stmt_varDecl Ty_uint256 (lit n)

/-- Pattern for an assignment to the local named `n`. -/
def assign (n : String) := Stmt_assign (LValue_var (lit n))

/-- Pattern for a block containing exactly the statements `ss`. -/
def block (ss : List (Pattern Source.Stmt)) := Stmt_block (seq ss)

/-- Pattern for a statement returning the single value `e`. -/
def ret (e : Pattern Source.Expr) := Stmt_returnValues (seq [e])

/-- Pattern for the entry statement that replaces parameter `n` with its cleaned word. -/
def param (n : String) := assign n (wvar n)

/-- Pattern for the `Math.Rounding` enum value converted from the literal `n`. -/
def enumWord (n : Nat) := Expr_enumFromUInt (lit 3) (clean (num n))

/-- Pattern for the guard `a == 0 || b == 0` over cleaned locals. -/
def zeros (a b : String) := Expr_binary BinaryOp_boolOr
  (Expr_binary BinaryOp_eq (wvar a) (num 0)) (Expr_binary BinaryOp_eq (wvar b) (num 0))

/-- Pattern for local `n` multiplied by the 10^9 unit scale, with both cleanup casts. -/
def scaledUnits (n : String) := clean (clean (Expr_binary BinaryOp_mul (wvar n)
  (Expr_ternary (num 1) (num (10^9)) (num (10^9)))))

/-- Pattern for a hoisted internal call: declare each argument local, declare the return slot,
call `key` into `slot` and copy the result into `tmp`. -/
def hoist (key slot : String) (params : List (String × Pattern Source.Expr)) :=
  let target := seq [lit slot]
  block (params.map (fun (n,e) => decl n (Option_some e)) ++
    [decl slot Option_none,
     Stmt_captureReturn target (Stmt_internalCall target (lit key) (seq (params.map (fun (n,_) => varP n)))),
     assign tmp (varP slot)])

/-- Pattern for a hoisted four-argument call to `key`, using the shared argument locals. -/
def call4 (key slot : String) (a b d m : Pattern Source.Expr) := hoist key slot
  [(Inv32FloorHoist.a0,a),(Inv32FloorHoist.a1,b),(Inv32FloorHoist.a2,d),(Inv32CeilHoist.a3,m)]

/-- Pattern for a hoisted `Math.mulDiv(x, y, denominator, rounding)` call. -/
def mulDiv := call4 Inv32Bodies.Ceil.key Inv32CeilHoist.dest

/-- Lowered body pattern of `rawValue`: zero weight or units return zero, otherwise
`mulDiv(weight, net, units * 10^9, rounding)`. -/
def rawBody := block [param "weight",param "net",param "units",Stmt_skip,Stmt_skip,block [
  Stmt_ifElse (zeros "weight" "units") (ret (num 0)) (block [decl tmp Option_none,
    mulDiv (wvar "weight") (wvar "net") (scaledUnits "units") (varP "rounding"),ret copied])]]

/-- Pattern for the `feeBudget` step that computes the rounded-down raw value and returns zero
when the reserved cash exceeds it. -/
def rawCheck := block [decl tmp Option_none,
  call4 rawKey rawRet (wvar "questionUnits") (wvar "net") (wvar "totalUnits") (enumWord 0),
  decl viewName (Option_some (wvar tmp)),
  Stmt_ifElse (Expr_binary BinaryOp_gt (wvar "reservedCash") (wvar viewName)) (ret (num 0)) Stmt_skip]

/-- Pattern for the cleaned difference `questionUnits - reservedUnits`. -/
def difference := clean (clean (Expr_binary BinaryOp_sub (wvar "questionUnits") (wvar "reservedUnits")))

/-- Lowered body pattern of `feeBudget`: reserve cash at the minimum rate, return zero when the
question cannot cover it and otherwise return the units above the reserve. -/
def feeBody := block [param "questionUnits",param "supply",param "minimumRate",param "net",param "totalUnits",
  Stmt_skip,block [Stmt_ifElse (zeros "net" "totalUnits") (ret (num 0)) Stmt_skip,
    decl tmp Option_none,mulDiv (wvar "supply") (wvar "minimumRate") (num (10^18)) (enumWord 1),
    decl "reservedCash" (Option_some copied),rawCheck,
    decl tmp Option_none,mulDiv (wvar "reservedCash") (scaledUnits "totalUnits") (wvar "net") (enumWord 1),
    decl "reservedUnits" (Option_some copied),
    Stmt_ifElse (Expr_binary BinaryOp_gt (wvar "questionUnits") (wvar "reservedUnits"))
      (ret difference) (ret (num 0))]]

theorem rawSignature : Inv32Library.LinkAt model.core.table rawKey
    [.word "weight",.word "net",.word "units",.word "rounding"] [.word "_ret0"] rawBody.value :=
  Inv32Library.linkAt _ _ _ _ _ (by native_decide) ((Option_some rawBody).sound _ (by native_decide))

theorem feeSignature : Inv32Library.LinkAt model.core.table feeKey
    [.word "questionUnits",.word "supply",.word "minimumRate",.word "net",.word "totalUnits"]
    [.word "_ret0"] feeBody.value :=
  Inv32Library.linkAt _ _ _ _ _ (by native_decide) ((Option_some feeBody).sound _ (by native_decide))

end Inv03.Bodies
