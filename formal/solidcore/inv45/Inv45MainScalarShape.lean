import Inv45ScalarTextShapes
import Inv45MainPrefix
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MainScalar
open Scalar Bytes
abbrev key := MainNumeric.key
abbrev fn := MainNumeric.fn
abbrev present := MainNumeric.present
def tagRemainder := MulDiv.twice (Expr_binary BinaryOp_mod (wvar "remainderProduct") (wvar "numTicks"))
def tagCond := Inv08.Authority.both (Expr_binary BinaryOp_lt (wvar "diffU") (wvar "numTicks")) (neZero tagRemainder)
def textSteps := [Format.blank Format.temp0,formatValue,Bytes.aliasBytes "label" Format.temp0,withUnit,
  Stmt_ifElse tagCond (block tagSteps) Stmt_skip,ret (varP "label")]
def body := block [param "payout",localize "unit",param "numTicks",assign "minValue" (sVar "minValue"),
  assign "maxValue" (sVar "maxValue"),Decimal.initRet,block (MainNumeric.prefixSteps++textSteps)]
theorem source : fn.body=body.value := body.sound _ (by native_decide)
end Inv45.MainScalar
