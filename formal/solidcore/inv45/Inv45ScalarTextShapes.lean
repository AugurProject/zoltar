import Inv45FormatterExpressions
import Inv45Interpolation
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.Scalar
open Bytes
abbrev formatSlot := "_ret___library_ScalarOutcomes_intToDecimalString_0"
def sVar (name : String) := Shapes.signedCast (varP name)
def uVar (name : String) := clean (Add.uintConvert (varP name))
def sint (name : String) (e : Pattern (Option Source.Expr)) := Stmt_varDecl Add.intTy (lit name) e
def precision := Expr_ternary (num 1) (num 18) (num 18)
def formatValue := block [sint "_ic_arg_0" (Option_some (sVar "scalarValue")),Add.fromVar "_ic_arg_1" precision,
  Format.blank formatSlot,Format.callBytes formatSlot Format.key ["_ic_arg_0","_ic_arg_1"],Inv03.Bodies.assign Format.temp0 (varP formatSlot)]
def neZero (e : Pattern Source.Expr) := Expr_binary (⟨.ne,(fun | .ne=>true | _=>false),by intro v h;cases v <;> simp_all⟩) e (num 0)
def addUnit := Inv03.Bodies.assign "label" (pack [varP "label",Decimal.bytesLiteral [32],varP "unit"])
def withUnit := Stmt_ifElse (neZero (size "unit")) addUnit Stmt_skip
def tickOf := block [Add.fromVar "_ic_arg_0" (wvar "numTicks"),Format.blank Format.decimalSlot,
  Format.callBytes Format.decimalSlot Decimal.key ["_ic_arg_0"],Inv03.Bodies.assign Format.temp1 (varP Format.decimalSlot)]
def textBytes (name : String) (s : List Nat) := Decimal.mem name (Option_some (Decimal.bytesLiteral s))
def suffixDst := pack [varP "_sol_hoist_4",varP "_sol_hoist_3",varP Format.temp0,varP "_sol_hoist_2",varP Format.temp1,Decimal.bytesLiteral [41]]
def tagSteps := [aliasBytes "_sol_hoist_4" "label",textBytes "_sol_hoist_3" [32,40,116,105,99,107,32],Format.blank Format.temp0,
  Format.decimalHoist "payout",textBytes "_sol_hoist_2" [32,111,102,32],Format.blank Format.temp1,tickOf,Inv03.Bodies.assign "label" suffixDst]
end Inv45.Scalar
