import Inv45FormatterExpressions
import Inv45MainTrimBindings

open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv45.MainFormat
open Bytes Format

def padHoist := block [aliasBytes "_ic_arg_0" temp0,Add.fromVar "_ic_arg_1" (wvar "width"),blank padSlot,
  callBytes padSlot Pad.key ["_ic_arg_0","_ic_arg_1"],assign temp1 (varP padSlot)]
def textBytes (name : String) (bytes : List Nat) := Decimal.mem name (Option_some (Decimal.bytesLiteral bytes))
def fraction := [Add.fromVar "width" (wvar "decimals"),MainTrim.loopPattern,
  aliasBytes "_sol_hoist_3" "integerString",textBytes "_sol_hoist_2" [46],blank temp0,
  decimalHoist "fractionalPart",blank temp1,padHoist,
  Decimal.mem "result" (Option_some (pack [varP "_sol_hoist_3",varP "_sol_hoist_2",varP temp1])),sign "result"]
def body := block [assign "value" (Shapes.signedCast (varP "value")),param "decimals",Decimal.initRet,
  block (integerSteps++fraction)]
def fn? := model.core.table.lookup? Format.key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)
private def sig : List BindingDecl→List BindingDecl→Bool
  | [⟨"value",.int256,false⟩,⟨"decimals",.uint256,false⟩],[⟨"_ret0",.bytesCalldata,false⟩] => true
  | _,_ => false
theorem signature : fn.params=[⟨"value",.int256,false⟩,⟨"decimals",.uint256,false⟩] ∧
    fn.returns=[⟨"_ret0",.bytesCalldata,false⟩] := by
  have h : sig fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold sig at h;split at h <;> simp_all
end Inv45.MainFormat
